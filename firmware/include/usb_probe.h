#pragma once
#include <stdint.h>

// Guesses the computer's system from how it asks for the USB descriptors.
// It is only a guess: the raw sizes are shown so we can learn from real computers.
struct UsbProbe {
  static constexpr int kFirst = 6;
  struct Requests {
    uint8_t total;            // requests seen
    uint8_t ofTwoBytes;       // ...that asked for only 2 bytes
    uint16_t first[kFirst];   // sizes asked for, in order
  };
  Requests device, config, text;
};

UsbProbe usbProbe();
const char *guessSystem(const UsbProbe &p);
