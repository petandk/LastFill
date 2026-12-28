// LastFill: receives encrypted text from the paired phone and types it as a USB keyboard.
// Credentials live only in RAM, are never logged, and are wiped after every use.
#include <Arduino.h>
#include <Preferences.h>

#include "ble_link.h"
#include "config.h"
#include "keyboard.h"
#include "screen.h"
#include "usb_probe.h"

static Preferences settings;  // only the screen language
static uint8_t language = 0;
static ScreenState typingScreen;

static View resultView = View::Waiting;
static Error resultError = Error::None;
static uint32_t resultUntil = 0, lastActivity = 0;

static void wake() { lastActivity = millis(); }

static uint8_t systemId() {
  const char *name = guessSystem(usbProbe());
  return name[0] == 'W' ? 0 : name[0] == 'L' ? 1 : name[0] == 'M' ? 2 : 255;
}

static void fillCommon(ScreenState &s) {
  s.language = language;
  s.caps = keyboardCaps() == Caps::On;
  strlcpy(s.computer, guessSystem(usbProbe()), sizeof(s.computer));
}

static void showResult(View view, Error error = Error::None) {
  resultView = view;
  resultError = error;
  resultUntil = millis() + (view == View::Error ? 2 : 1) * RESULT_SHOW_MS;
  wake();
}

static bool buttonDown() { return digitalRead(PIN_BUTTON) == LOW; }

/// Runs between keys. Stop: from the phone, by losing the phone, or with the button.
static bool keepTyping(uint8_t percent) {
  static uint32_t lastReport = 0;
  if (millis() - lastReport >= 100) {
    lastReport = millis();
    linkSend(Status::Typing, percent);
    typingScreen.percent = percent;
    screenShow(typingScreen);
  }
  screenLight(View::Typing, false);
  linkPump();
  return !linkAborted() && !buttonDown();
}

static void handleRequest(Request request) {
  typingScreen = ScreenState{};
  fillCommon(typingScreen);
  typingScreen.view = View::Typing;
  typingScreen.keyDelay = 12;
  screenDim(false);

  TypeResult result{Status::Error, Error::BadMessage};
  if (request == Request::LayoutTest) {
    result = typeLayoutTest(keepTyping);
  } else {
    Payload payload;
    if (parsePayload(linkPayload(), linkPayloadSize(), payload)) {
      typingScreen.keyDelay = payload.keyDelay;
      result = typePayload(payload, keepTyping);
    }
    wipe(&payload, sizeof(payload));
  }
  linkRelease();
  if (result.status == Status::Error) {
    linkSend(Status::Error, static_cast<uint8_t>(result.error));
    showResult(View::Error, result.error);
  } else {
    linkSend(result.status);
    showResult(result.status == Status::Done ? View::Done : View::Stopped);
  }
}

/// Short press while idle: USB details for 8 s. Holding 5 s: forget the phone and pair again.
static void handleButton(ScreenState &s) {
  static uint32_t since = 0;
  static bool handled = false;
  if (!buttonDown()) {
    if (since && !handled && millis() - since > 30 && millis() - since < 600) {
      resultView = View::Info;
      resultUntil = millis() + 8000;
    }
    since = 0;
    handled = false;
    return;
  }
  wake();
  if (!since) since = millis();
  const uint32_t held = millis() - since;
  if (handled || held < 600) return;
  if (held >= FORGET_HOLD_MS) {
    handled = true;
    resultUntil = 0;
    linkForgetAndPair();
    return;
  }
  s.view = View::Holding;
  s.percent = held * 100 / FORGET_HOLD_MS;
}

void setup() {
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  settings.begin("lastfill");
  language = settings.getUChar("lang", 0) % 3;
  screenBegin();
  keyboardBegin();
  linkBegin();
  wake();
}

void loop() {
  linkPump();

  const int newLanguage = linkNewLanguage();
  if (newLanguage >= 0 && newLanguage != language) {
    language = newLanguage;
    settings.putUChar("lang", language);
  }

  static uint8_t lastOs = 254, lastCaps = 254;
  const uint8_t os = systemId(), capsNow = static_cast<uint8_t>(keyboardCaps());
  if (os != lastOs || capsNow != lastCaps) {
    lastOs = os;
    lastCaps = capsNow;
    linkHostInfo(os, capsNow);
  }

  const Request request = linkTake();
  if (request != Request::None) {
    handleRequest(request);
    // The button may have been used to stop: don't count it as a new press
    while (buttonDown()) {
      linkPump();
      delay(5);
    }
  }

  const Error error = linkNewError();
  if (error != Error::None) showResult(View::Error, error);

  ScreenState s;
  fillCommon(s);
  static LinkState lastLink = LinkState::Waiting;
  const LinkState link = linkState();
  if (link != lastLink) wake();
  lastLink = link;
  switch (link) {
    case LinkState::NoPhone: s.view = View::NoPhone; break;
    case LinkState::Waiting: s.view = View::Waiting; break;
    case LinkState::Connected: s.view = View::Connected; break;
    case LinkState::Pairing:
      s.view = View::Pin;
      s.pin = linkPin();
      wake();  // never dim while showing the PIN
      break;
  }
  if (static_cast<int32_t>(resultUntil - millis()) > 0) {
    s.view = resultView;
    s.error = resultError;
  }
  handleButton(s);

  const bool dim = millis() - lastActivity > DIM_AFTER_MS;
  static bool wasDim = false;
  if (dim != wasDim) screenDim(dim);
  wasDim = dim;
  screenShow(s);
  screenLight(s.view, dim);
  delay(5);
}
