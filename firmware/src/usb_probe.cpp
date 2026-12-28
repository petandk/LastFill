#include "usb_probe.h"

#include <Arduino.h>

#include "device/dcd.h"

static volatile UsbProbe seen;

static void IRAM_ATTR count(volatile UsbProbe::Requests &r, uint16_t size) {
  if (r.total == 255) return;
  if (r.total < UsbProbe::kFirst) r.first[r.total] = size;
  if (size == 2) r.ofTwoBytes = r.ofTwoBytes + 1;
  r.total = r.total + 1;
}

// Every request from the computer enters TinyUSB here. The linker routes the calls
// through this function (--wrap in platformio.ini). Runs in an interrupt: count only.
extern "C" void __real_dcd_event_handler(dcd_event_t const *event, bool in_isr);

extern "C" void IRAM_ATTR __wrap_dcd_event_handler(dcd_event_t const *event, bool in_isr) {
  if (event->event_id == DCD_EVENT_SETUP_RECEIVED) {
    const tusb_control_request_t &r = event->setup_received;
    if (r.bmRequestType == 0x80 && r.bRequest == TUSB_REQ_GET_DESCRIPTOR) {
      const uint8_t kind = r.wValue >> 8;
      if (kind == TUSB_DESC_DEVICE) count(seen.device, r.wLength);
      if (kind == TUSB_DESC_CONFIGURATION) count(seen.config, r.wLength);
      if (kind == TUSB_DESC_STRING) count(seen.text, r.wLength);
    }
  }
  __real_dcd_event_handler(event, in_isr);
}

static UsbProbe::Requests copy(const volatile UsbProbe::Requests &r) {
  UsbProbe::Requests c{r.total, r.ofTwoBytes, {}};
  for (int i = 0; i < UsbProbe::kFirst; i++) c.first[i] = r.first[i];
  return c;
}

UsbProbe usbProbe() { return {copy(seen.device), copy(seen.config), copy(seen.text)}; }

const char *guessSystem(const UsbProbe &p) {
  if (p.config.total == 0) return "?";
  if (p.config.first[0] == 255) return "Windows";  // asks for everything at once
  if (p.text.ofTwoBytes >= 2) return "Mac";        // asks for each text's length first
  if (p.text.total > 0) return "Linux";
  return "?";
}
