#include "keyboard.h"

#include <Arduino.h>
#include <USB.h>
#include <USBHIDKeyboard.h>
#include <tusb.h>

#include "config.h"
#include "keymaps.h"

constexpr uint8_t USAGE_SHIFT = 0xE1, USAGE_ALTGR = 0xE6, USAGE_CAPS = 0x39;

static USBHIDKeyboard keyboard;
static volatile Caps caps = Caps::Unknown;

static void onLeds(void *, esp_event_base_t, int32_t, void *data) {
  const auto *event = static_cast<arduino_usb_hid_keyboard_event_data_t *>(data);
  caps = (event->leds & LED_CAPSLOCK) ? Caps::On : Caps::Off;
}

void keyboardBegin() {
  keyboard.onEvent(ARDUINO_USB_HID_KEYBOARD_LED_EVENT, onLeds);
  keyboard.begin();
  USB.productName("LastFill");
  USB.manufacturerName("LastFill");
  USB.begin();
}

Caps keyboardCaps() { return caps; }

static bool usbReady() { return tud_mounted() && !tud_suspended(); }

static bool capsBecomes(Caps wanted) {
  for (uint32_t start = millis(); millis() - start < CAPS_CONFIRM_MS; delay(5)) {
    if (caps == wanted || (wanted == Caps::Unknown && caps != Caps::Unknown)) return true;
  }
  return false;
}

static void tapCaps() {
  keyboard.pressRaw(USAGE_CAPS);
  delay(CAPS_HOLD_MS);
  keyboard.releaseRaw(USAGE_CAPS);
  delay(20);
}

class Typist {
 public:
  Typist(KeepGoing keepGoing, uint16_t keyDelay, int total)
      : keepGoing_(keepGoing), gap_(constrain(keyDelay, 1, 1000)), hold_(constrain(keyDelay, 2, 12)), total_(total) {}

  /// Waits in small steps so Stop always reacts quickly.
  bool wait(uint32_t ms) {
    const uint32_t start = millis();
    do {
      if (!usbReady()) lost_ = true;
      if (lost_ || !keepGoing_(total_ > 0 ? min(100, done_ * 100 / total_) : 0)) return false;
      const uint32_t passed = millis() - start;
      if (passed >= ms) break;
      delay(min<uint32_t>(ms - passed, 10));
    } while (true);
    return true;
  }

  bool stroke(Stroke s) {
    if (s.mods & MOD_ALTGR) keyboard.pressRaw(USAGE_ALTGR);
    if (s.mods & MOD_SHIFT) keyboard.pressRaw(USAGE_SHIFT);
    if (s.mods) delay(2);
    keyboard.pressRaw(s.key);
    delay(hold_);
    keyboard.releaseRaw(s.key);
    if (s.mods) delay(2);
    if (s.mods & MOD_SHIFT) keyboard.releaseRaw(USAGE_SHIFT);
    if (s.mods & MOD_ALTGR) keyboard.releaseRaw(USAGE_ALTGR);
    done_++;
    return wait(gap_);
  }

  bool text(TextSpan span, const Payload &p, bool lineBreaks) {
    StrokeReader reader(span, p.layout, p.os, lineBreaks, p.flags & F_SHIFT_ENTER);
    Stroke strokes[2] = {};
    uint8_t count = 0;
    bool ok = true;
    while (ok && reader.next(strokes, count) == StrokeReader::Result::Ok) {
      for (uint8_t i = 0; ok && i < count; i++) ok = stroke(strokes[i]);
    }
    wipe(strokes, sizeof(strokes));
    return ok;
  }

  bool lost() const { return lost_; }

 private:
  KeepGoing keepGoing_;
  uint32_t gap_, hold_;
  int total_, done_ = 0;
  bool lost_ = false;
};

/// Caps Lock off, type, keys up, Caps Lock back.
template <typename Body>
static TypeResult withCapsOff(Typist &typist, Body body) {
  if (!usbReady()) return {Status::Error, Error::UsbNotReady};
  if (caps == Caps::Unknown) {
    // The computer hasn't said yet. A press makes it answer; without an answer, press again to undo it.
    tapCaps();
    if (!capsBecomes(Caps::Unknown)) {
      tapCaps();
    } else if (caps == Caps::On) {
      tapCaps();
      if (!capsBecomes(Caps::Off)) return {Status::Error, Error::CapsLock};
    }
  }
  const bool restore = caps == Caps::On;
  if (restore) {
    tapCaps();
    if (!capsBecomes(Caps::Off)) return {Status::Error, Error::CapsLock};
  }
  const bool finished = typist.wait(0) && body();
  keyboard.releaseAll();
  if (restore && !typist.lost()) {
    tapCaps();
    capsBecomes(Caps::On);
  }
  if (typist.lost()) return {Status::Error, Error::UsbNotReady};
  return {finished ? Status::Done : Status::Stopped, Error::None};
}

TypeResult typePayload(const Payload &p, KeepGoing keepGoing) {
  if (!layoutExists(p.layout, p.os)) return {Status::Error, Error::NoLayout};
  const bool custom = p.mode == Mode::Custom, text = p.mode == Mode::Text;
  const bool login = !text && (!custom || (p.flags & F_LOGIN));
  const bool password = !text && (!custom || (p.flags & F_PASSWORD));
  const bool enter = !(custom || text) || (p.flags & F_ENTER);
  const bool enterSeparator = p.mode == Mode::TwoStep || (custom && (p.flags & F_ENTER_SEPARATOR));

  // Everything must be typeable before the first key is pressed
  int total = enter ? 1 : 0;
  if (login && password) total++;
  for (const auto &[used, span] : {std::pair{login, p.login}, {password, p.password}, {text, p.text}}) {
    if (!used) continue;
    const int strokes = countStrokes(span, p.layout, p.os, text);
    if (strokes < 0) return {Status::Error, Error::NotTypeable};
    total += strokes;
  }

  Typist typist(keepGoing, p.keyDelay, total);
  return withCapsOff(typist, [&] {
    if (login && !typist.text(p.login, p, false)) return false;
    if (login && password) {
      if (!typist.stroke({enterSeparator ? KEY_USAGE_ENTER : KEY_USAGE_TAB, 0})) return false;
      if (!typist.wait(p.mode == Mode::TwoStep ? p.stepDelay : p.tabDelay)) return false;
    }
    if (password && !typist.text(p.password, p, false)) return false;
    if (text && !typist.text(p.text, p, true)) return false;
    return !enter || typist.stroke({KEY_USAGE_ENTER, 0});
  });
}

TypeResult typeLayoutTest(KeepGoing keepGoing) {
  static const uint8_t topRow[] = {0x14, 0x1A, 0x08, 0x15, 0x17, 0x1C, KEY_USAGE_SPACE};
  Typist typist(keepGoing, 12, 18);
  return withCapsOff(typist, [&] {
    for (uint8_t key : topRow) {
      if (!typist.stroke({key, 0})) return false;
    }
    for (uint8_t key = 0x1E; key <= 0x27; key++) {
      if (!typist.stroke({key, MOD_SHIFT})) return false;
    }
    return typist.stroke({0x35, 0});
  });
}
