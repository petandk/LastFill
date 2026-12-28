#include "ble_link.h"

#include <Arduino.h>
#include <BLE.h>
#include <esp_mac.h>
#include <esp_random.h>
#include <host/ble_hs.h>
#include <host/ble_store.h>

#include <atomic>
#include <mutex>

#include "config.h"

constexpr uint16_t NO_CONNECTION = 0xFFFF;
constexpr uint32_t PAIRING_OPEN_MS = 180000;

struct Message {
  uint8_t bytes[3];
  uint8_t length;
};

static BLEServer server;
static BLECharacteristic commandChar, statusChar;
static QueueHandle_t outbox;

static std::mutex receiverLock;
static Receiver receiver;
static std::atomic<Request> request{Request::None};
static std::atomic<bool> busy{false}, aborted{false};

static std::atomic<uint16_t> connection{NO_CONNECTION};
static std::atomic<bool> trusted{false};     // this connection proved to be our phone
static std::atomic<bool> subscribed{false};
static std::atomic<uint32_t> connectedAt{0};
static std::atomic<bool> hasBond{false}, pairingOpen{false}, needNewPin{false}, bondChanged{false}, refuse{false};
static std::atomic<int> newLanguage{-1};
static std::atomic<uint8_t> newError{0};
static uint32_t pin = 0, pairingSince = 0;
static uint8_t hostOs = 255, hostCaps = 255;

static void post(std::initializer_list<uint8_t> bytes) {
  Message m{};
  for (uint8_t b : bytes) m.bytes[m.length++] = b;
  xQueueSend(outbox, &m, 0);
}

static void postError(Error e) {
  newError = static_cast<uint8_t>(e);
  post({static_cast<uint8_t>(Status::Error), static_cast<uint8_t>(e)});
}

// Runs in the Bluetooth task. Only link state here, never logging.
static void onCommand(BLECharacteristic &characteristic, const BLEConnInfo &conn) {
  size_t length = 0;
  const uint8_t *data = characteristic.getValue(&length);
  // The stack already demands this; checked again because credentials depend on it.
  const bool allowed = conn.isEncrypted() && conn.isAuthenticated() && conn.isBonded() && trusted;
  if (allowed && data && length > 0) {
    const uint8_t *body = data + 1;
    const size_t bodyLength = length - 1;
    const auto command = static_cast<Command>(data[0]);
    std::lock_guard<std::mutex> guard(receiverLock);
    switch (command) {
      case Command::Begin:
      case Command::Data: {
        if (busy) {
          if (command == Command::Begin) post({static_cast<uint8_t>(Status::Error), static_cast<uint8_t>(Error::Busy)});
          break;
        }
        const Error e = command == Command::Begin ? receiver.begin(body, bodyLength, millis())
                                                  : receiver.data(body, bodyLength, millis());
        if (e != Error::None) {
          postError(e);
        } else if (receiver.complete()) {
          aborted = false;
          busy = true;
          request = Request::Payload;
        }
        break;
      }
      case Command::Abort:
        aborted = true;
        if (!busy) receiver.clear();
        break;
      case Command::SetLang:
        if (bodyLength == 1 && body[0] < 3) newLanguage = body[0];
        break;
      case Command::LayoutTest:
        if (busy) {
          post({static_cast<uint8_t>(Status::Error), static_cast<uint8_t>(Error::Busy)});
        } else {
          receiver.clear();
          aborted = false;
          busy = true;
          request = Request::LayoutTest;
        }
        break;
      default: postError(Error::BadMessage);
    }
  }
  // The library keeps a copy of the last write: overwrite it in place.
  static const uint8_t zeros[BLE_ATT_ATTR_MAX_LEN] = {};
  if (length <= sizeof(zeros)) characteristic.setValue(zeros, length);
}

static void advertise() {
  BLEAdvertising adv = BLE.getAdvertising();
  adv.stop();
  BLEAdvertisementData data;
  data.setFlags(BLEAdvFlag::GeneralDisc | BLEAdvFlag::BrEdrNotSupported);
  data.addServiceUUID(BLEUUID(SERVICE_UUID));
  const uint8_t open = pairingOpen ? 1 : 0;  // lets the app say "hold the button" without connecting
  data.setManufacturerData(0xFFFF, &open, 1);
  adv.setAdvertisementData(data);
  uint8_t mac[6];
  esp_read_mac(mac, ESP_MAC_BASE);
  char name[16];
  snprintf(name, sizeof(name), "LastFill-%02X%02X", mac[4], mac[5]);
  BLEAdvertisementData response;
  response.setName(name);
  adv.setScanResponseData(response);
  if (connection == NO_CONNECTION) adv.start();
}

static void newPin() {
  pin = esp_random() % 1000000;
  BLE.getSecurity().setStaticPassKey(pin);
}

static void drop() {
  const uint16_t handle = connection;
  if (handle != NO_CONNECTION) server.disconnect(handle);
}

void linkBegin() {
  outbox = xQueueCreate(24, sizeof(Message));
  receiver.clear();

  uint8_t mac[6];
  esp_read_mac(mac, ESP_MAC_BASE);
  char name[16];
  snprintf(name, sizeof(name), "LastFill-%02X%02X", mac[4], mac[5]);
  BLE.begin(name);
  BLE.setMTU(517);

  BLESecurity security = BLE.getSecurity();
  security.setIOCapability(BLEIOCapability::DisplayOnly);
  security.setAuthenticationMode(true, true, true);
  ble_hs_cfg.sm_sc_only = 1;  // refuse the old pairing method, whose PIN can be broken by listening
  newPin();
  security.onPassKeyDisplay([](const BLEConnInfo &, uint32_t) {
    // The PIN on screen is only valid for one attempt. If pairing is closed, nobody has seen it.
    if (!pairingOpen) refuse = true;
  });
  security.onAuthenticationComplete([](const BLEConnInfo &conn, bool success) {
    if (!success) {
      if (pairingOpen) needNewPin = true;
      return;
    }
    if (!conn.isAuthenticated() || !conn.isBonded()) {
      refuse = true;
      return;
    }
    if (!hasBond && !pairingOpen) {
      refuse = true;
      return;
    }
    if (pairingOpen) bondChanged = true;
    trusted = true;
  });

  server = BLE.createServer();
  server.onConnect([](BLEServer &, const BLEConnInfo &conn) {
    trusted = false;
    subscribed = false;
    refuse = false;
    connectedAt = millis();
    connection = conn.getHandle();
  });
  server.onDisconnect([](BLEServer &, const BLEConnInfo &, uint8_t) {
    aborted = true;
    if (pairingOpen && !trusted) needNewPin = true;
    trusted = false;
    subscribed = false;
    connection = NO_CONNECTION;
    std::lock_guard<std::mutex> guard(receiverLock);
    if (!busy) receiver.clear();
  });

  BLEService service = server.createService(BLEUUID(SERVICE_UUID));
  commandChar = service.createCharacteristic(BLEUUID(COMMAND_UUID), BLEProperty::Write, BLEPermission::WriteAuthenticated);
  commandChar.onWrite(onCommand);
  statusChar = service.createCharacteristic(BLEUUID(STATUS_UUID), BLEProperty::Read | BLEProperty::Notify,
                                            BLEPermission::ReadAuthenticated);
  statusChar.onSubscribe([](BLECharacteristic &, const BLEConnInfo &, uint16_t value) { subscribed = value != 0; });
  server.start();

  hasBond = !BLE.getSecurity().getBondedDevices().empty();
  advertise();
}

void linkPump() {
  if (refuse.exchange(false)) drop();

  if (bondChanged.exchange(false)) {
    pairingOpen = false;
    hasBond = true;
    newPin();  // the used one is worthless from now on
    advertise();
  }
  if (needNewPin.exchange(false) && pairingOpen) newPin();
  if (pairingOpen && connection == NO_CONNECTION && millis() - pairingSince > PAIRING_OPEN_MS) {
    pairingOpen = false;
    newPin();
    advertise();
  }

  const uint32_t limit = pairingOpen ? 60000 : STRANGER_TIMEOUT_MS;
  if (connection != NO_CONNECTION && !trusted && millis() - connectedAt > limit) drop();

  bool timedOut = false;
  {
    std::lock_guard<std::mutex> guard(receiverLock);
    if (!busy && receiver.timedOut(millis(), RX_TIMEOUT_MS)) {
      receiver.clear();
      timedOut = true;
    }
  }
  if (timedOut) postError(Error::Timeout);

  static bool wasListening = false;
  const bool listening = trusted && subscribed;
  if (listening && !wasListening) {
    xQueueReset(outbox);
    linkHostInfo(hostOs, hostCaps);
    if (!busy) linkSend(Status::Ready);
  }
  wasListening = listening;

  Message m;
  while (xQueueReceive(outbox, &m, 0) == pdTRUE) {
    if (listening) statusChar.notify(connection.load(), m.bytes, m.length);
  }
}

LinkState linkState() {
  if (trusted) return LinkState::Connected;
  if (pairingOpen) return LinkState::Pairing;
  return hasBond ? LinkState::Waiting : LinkState::NoPhone;
}

uint32_t linkPin() { return pin; }

void linkForgetAndPair() {
  aborted = true;
  drop();
  BLE.getSecurity().deleteAllBonds();
  hasBond = false;
  trusted = false;
  newPin();
  pairingOpen = true;
  pairingSince = millis();
  advertise();
}

Request linkTake() { return request.exchange(Request::None); }
const uint8_t *linkPayload() { return receiver.bytes(); }
size_t linkPayloadSize() { return receiver.size(); }
void linkRelease() {
  std::lock_guard<std::mutex> guard(receiverLock);
  receiver.clear();
  busy = false;
}
bool linkAborted() { return aborted; }
void linkSend(Status status) { post({static_cast<uint8_t>(status)}); }
void linkSend(Status status, uint8_t value) { post({static_cast<uint8_t>(status), value}); }
void linkHostInfo(uint8_t os, uint8_t caps) {
  hostOs = os;
  hostCaps = caps;
  const uint8_t info[] = {static_cast<uint8_t>(Status::HostInfo), os, caps};
  statusChar.setValue(info, sizeof(info));
  post({info[0], info[1], info[2]});
}
int linkNewLanguage() { return newLanguage.exchange(-1); }
Error linkNewError() { return static_cast<Error>(newError.exchange(0)); }
