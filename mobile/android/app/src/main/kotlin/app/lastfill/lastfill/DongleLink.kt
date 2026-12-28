package app.lastfill.lastfill

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import java.util.UUID

/**
 * Encrypted Bluetooth link with the dongle (docs/protocol.md). Everything runs on the main thread.
 * Never log here: the data written contains credentials.
 */
@SuppressLint("MissingPermission") // MainActivity asks for the permission before calling
class DongleLink(
    private val context: Context,
    private val onState: (String) -> Unit,
    private val onStatus: (ByteArray) -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private val adapter: BluetoothAdapter? = context.getSystemService(BluetoothManager::class.java)?.adapter

    private var wanted: String? = null
    private var gatt: BluetoothGatt? = null
    private var command: BluetoothGattCharacteristic? = null
    private var mtu = 23
    private var refreshed = false
    private var state = "off"

    private var outgoing = ArrayDeque<ByteArray>()
    private var writeDone: ((Boolean) -> Unit)? = null

    private var scan: ScanCallback? = null
    private var pairing: BluetoothDevice? = null
    private var pairDone: ((String, BluetoothDevice?) -> Unit)? = null

    val maxWrite get() = minOf(mtu - 3, 512)
    val enabled get() = adapter?.isEnabled == true

    private fun setState(new: String) {
        if (state == new) return
        state = new
        onState(new)
    }

    fun reportState() = onState(state)

    // --- Connection: kept open while the app is in use ---

    fun start(address: String) {
        if (wanted == address && gatt != null) return
        wanted = address
        connect()
    }

    fun stop() {
        wanted = null
        handler.removeCallbacksAndMessages(RETRY)
        close()
        setState("off")
    }

    private fun connect() {
        val address = wanted ?: return
        if (gatt != null || pairDone != null) return
        if (!enabled) {
            setState("bluetoothOff")
            retry(2000)
            return
        }
        setState("searching")
        refreshed = false
        gatt = adapter!!.getRemoteDevice(address)
            .connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK, handler)
        if (gatt == null) retry(2000)
    }

    private fun retry(delay: Long) {
        handler.removeCallbacksAndMessages(RETRY)
        handler.postDelayed({ connect() }, RETRY, delay)
    }

    private fun close() {
        gatt?.disconnect()
        gatt?.close()
        gatt = null
        command = null
        mtu = 23
        finishWrite(false)
    }

    private fun lost(delay: Long = 1500) {
        close()
        if (wanted != null) {
            setState(if (enabled) "searching" else "bluetoothOff")
            retry(delay)
        }
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (g !== gatt) return
            if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                if (!g.requestMtu(517)) g.discoverServices()
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                lost()
            }
        }

        override fun onMtuChanged(g: BluetoothGatt, size: Int, status: Int) {
            if (g !== gatt) return
            if (status == BluetoothGatt.GATT_SUCCESS) mtu = size
            if (command == null) g.discoverServices()
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            if (g !== gatt) return
            val service = g.getService(SERVICE)
            val statusChar = service?.getCharacteristic(STATUS)
            if (statusChar == null) {
                // Android may remember the services of an older firmware
                if (!refreshed && hidden(g, "refresh")) {
                    refreshed = true
                    handler.postDelayed({ if (g === gatt) g.discoverServices() }, 600)
                } else {
                    lost(5000)
                }
                return
            }
            command = service.getCharacteristic(COMMAND)
            // Reading a protected value makes Android turn encryption on with the saved key
            if (!g.readCharacteristic(statusChar)) lost()
        }

        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
            if (g !== gatt) return
            if (status != BluetoothGatt.GATT_SUCCESS) {
                lost(4000)
                return
            }
            g.setCharacteristicNotification(c, true)
            val descriptor = c.getDescriptor(CCCD)
            if (descriptor == null ||
                g.writeDescriptor(descriptor, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE) != BluetoothStatusCodes.SUCCESS
            ) lost()
        }

        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            if (g !== gatt) return
            if (status == BluetoothGatt.GATT_SUCCESS) setState("ready") else lost()
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            if (g === gatt && c.uuid == STATUS) onStatus(value)
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            if (g !== gatt) return
            if (status == BluetoothGatt.GATT_SUCCESS) {
                outgoing.removeFirstOrNull()?.fill(0)
                writeNext()
            } else {
                finishWrite(false)
            }
        }
    }

    /** Writes the commands in order, each one confirmed by the dongle, and wipes them. */
    fun send(commands: List<ByteArray>, done: (Boolean) -> Unit) {
        if (state != "ready" || command == null) {
            commands.forEach { it.fill(0) }
            done(false)
            return
        }
        val queued = writeDone != null
        val previous = writeDone
        writeDone = { ok ->
            previous?.invoke(ok)
            done(ok)
        }
        outgoing.addAll(commands)
        if (!queued) writeNext()
    }

    /** Stop goes before anything still waiting to be written. */
    fun abort(done: (Boolean) -> Unit) {
        if (writeDone != null) {
            val current = outgoing.removeFirstOrNull()
            outgoing.forEach { it.fill(0) }
            outgoing.clear()
            if (current != null) outgoing.add(current)
        }
        send(listOf(byteArrayOf(3)), done)
    }

    private fun writeNext() {
        val g = gatt
        val c = command
        val next = outgoing.firstOrNull()
        if (next == null) {
            finishWrite(true)
        } else if (g == null || c == null ||
            g.writeCharacteristic(c, next, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) != BluetoothStatusCodes.SUCCESS
        ) {
            finishWrite(false)
        }
    }

    private fun finishWrite(ok: Boolean) {
        outgoing.forEach { it.fill(0) }
        outgoing.clear()
        val done = writeDone
        writeDone = null
        done?.invoke(ok)
    }

    // --- Pairing ---

    private val bondReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            val device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
            if (device == null || device.address != pairing?.address) return
            val now = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR)
            val before = intent.getIntExtra(BluetoothDevice.EXTRA_PREVIOUS_BOND_STATE, BluetoothDevice.ERROR)
            when {
                now == BluetoothDevice.BOND_BONDED -> endPairing("ok", device)
                now == BluetoothDevice.BOND_NONE && before == BluetoothDevice.BOND_BONDING -> endPairing("failed")
                // The old, useless bond is gone: now pair for real
                now == BluetoothDevice.BOND_NONE -> if (!device.createBond()) endPairing("failed")
            }
        }
    }

    init {
        context.registerReceiver(bondReceiver, IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED), Context.RECEIVER_EXPORTED)
    }

    /** Ends with ok, notFound, closed (needs the 5 s button press), failed or bluetoothOff. */
    fun pair(done: (String, BluetoothDevice?) -> Unit) {
        if (pairDone != null) {
            done("failed", null)
            return
        }
        val scanner = adapter?.bluetoothLeScanner
        if (!enabled || scanner == null) {
            done("bluetoothOff", null)
            return
        }
        stop()
        pairDone = done
        var closedSeen = false
        val found = object : ScanCallback() {
            override fun onScanResult(type: Int, result: ScanResult) {
                if (pairing != null) return
                val open = result.scanRecord?.getManufacturerSpecificData(0xFFFF)?.firstOrNull() == 1.toByte()
                if (open) bond(result.device) else closedSeen = true
            }

            override fun onScanFailed(code: Int) = endPairing("failed")
        }
        scan = found
        scanner.startScan(
            listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE)).build()),
            ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),
            found,
        )
        handler.postDelayed({ if (closedSeen && pairing == null) endPairing("closed") }, PAIR, 3000)
        handler.postDelayed({ if (pairing == null) endPairing(if (closedSeen) "closed" else "notFound") }, PAIR, 10000)
        handler.postDelayed({ endPairing("failed") }, PAIR, 75000)
    }

    private fun stopScan() {
        scan?.let { if (enabled) adapter?.bluetoothLeScanner?.stopScan(it) }
        scan = null
    }

    private fun bond(device: BluetoothDevice) {
        pairing = device
        stopScan()
        val started = if (device.bondState == BluetoothDevice.BOND_BONDED) {
            hidden(device, "removeBond") // the dongle has forgotten us; the receiver continues
        } else {
            device.createBond()
        }
        if (!started) endPairing("failed")
    }

    private fun endPairing(result: String, device: BluetoothDevice? = null) {
        val done = pairDone ?: return
        handler.removeCallbacksAndMessages(PAIR)
        stopScan()
        pairing = null
        pairDone = null
        done(result, device)
    }

    fun forget(address: String) {
        stop()
        if (enabled) adapter?.getRemoteDevice(address)?.let {
            if (it.bondState == BluetoothDevice.BOND_BONDED) hidden(it, "removeBond")
        }
    }

    fun destroy() {
        stop()
        endPairing("failed")
        context.unregisterReceiver(bondReceiver)
    }

    /** Android has no public way to do these two things. */
    private fun hidden(target: Any, method: String) = try {
        target.javaClass.getMethod(method).invoke(target) as? Boolean ?: false
    } catch (_: ReflectiveOperationException) {
        false
    }

    private companion object {
        val SERVICE: UUID = UUID.fromString("0a16b35b-a04d-4e0a-a3ea-7ae6abc6a4f2")
        val COMMAND: UUID = UUID.fromString("06d459b9-b3cc-4b82-ad83-51a1f1f38d4e")
        val STATUS: UUID = UUID.fromString("37a8f491-9ea5-444f-b806-ec489e4cedc7")
        val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        val RETRY = Any()
        val PAIR = Any()
    }
}
