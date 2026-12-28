package app.lastfill.lastfill

import android.Manifest
import android.app.LocaleManager
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.LocaleList
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private lateinit var link: DongleLink
    private lateinit var voice: VoiceInput
    private val handler = Handler(Looper.getMainLooper())
    private val permissionRequests = mutableMapOf<Int, (Boolean) -> Unit>()
    private var address: String? = null
    private var busy = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // No screenshots or previews of the credentials (test builds allow them)
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.platformViewsController.registry
            .registerViewFactory("lastfill/login_fields", LoginFieldsFactory(messenger))
        channel = MethodChannel(messenger, "lastfill/native")
        voice = VoiceInput(this)
        link = DongleLink(
            applicationContext,
            onState = { channel.invokeMethod("state", listOf(it, link.maxWrite)) },
            onStatus = { channel.invokeMethod("status", it) },
        )
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "connect" -> withPermissions(BLUETOOTH) { granted ->
                address = call.arguments as String
                if (granted) link.start(address!!) else channel.invokeMethod("state", listOf("noPermission", 20))
                result.success(null)
            }
            "pair" -> withPermissions(BLUETOOTH) { granted ->
                if (!granted) {
                    result.success(listOf("noPermission"))
                } else {
                    link.pair { outcome, device ->
                        result.success(if (device == null) listOf(outcome) else listOf(outcome, device.address, name(device)))
                    }
                }
            }
            "forget" -> {
                address = null
                if (hasPermissions(BLUETOOTH)) link.forget(call.arguments as String)
                result.success(null)
            }
            "send" -> {
                @Suppress("UNCHECKED_CAST")
                link.send(call.arguments as List<ByteArray>) { result.success(it) }
            }
            "abort" -> link.abort { result.success(it) }
            "busy" -> {
                busy = call.arguments as Boolean
                val keepOn = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (busy) window.addFlags(keepOn) else window.clearFlags(keepOn)
                result.success(null)
            }
            "language" -> {
                // Android's own menus (copy, paste) over the login fields
                val wanted = LocaleList.forLanguageTags(call.arguments as String)
                val manager = getSystemService(LocaleManager::class.java)
                if (manager.applicationLocales != wanted) manager.applicationLocales = wanted
                result.success(null)
            }
            "voiceCheck" -> voice.check(call.arguments as String) { result.success(it) }
            "voiceDownload" -> {
                voice.download(call.arguments as String)
                result.success(null)
            }
            "listen" -> withPermissions(MICROPHONE) { granted ->
                if (granted) voice.start(call.arguments as String) { kind, text -> channel.invokeMethod("voice", listOf(kind, text)) }
                result.success(granted)
            }
            "stopListening" -> {
                voice.stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("MissingPermission")
    private fun name(device: android.bluetooth.BluetoothDevice) = device.name ?: "LastFill"

    // The link closes a minute after leaving the app; LastPass may cover it for a moment.
    override fun onStart() {
        super.onStart()
        handler.removeCallbacksAndMessages(null)
        address?.let { if (hasPermissions(BLUETOOTH)) link.start(it) }
    }

    override fun onStop() {
        super.onStop()
        voice.cancel()
        disconnectLater()
    }

    private fun disconnectLater() {
        handler.postDelayed({ if (busy) disconnectLater() else link.stop() }, 60_000)
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        voice.cancel()
        link.destroy()
        super.onDestroy()
    }

    private fun hasPermissions(names: Array<String>) =
        names.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    private fun withPermissions(names: Array<String>, then: (Boolean) -> Unit) {
        if (hasPermissions(names)) {
            then(true)
            return
        }
        val code = 100 + permissionRequests.size
        permissionRequests[code] = then
        requestPermissions(names, code)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        permissionRequests.remove(requestCode)
            ?.invoke(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
    }

    private companion object {
        val BLUETOOTH = arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        val MICROPHONE = arrayOf(Manifest.permission.RECORD_AUDIO)
    }
}
