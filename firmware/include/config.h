#pragma once
#include <stdint.h>

// LilyGO T-Dongle-S3 pins
constexpr int PIN_BUTTON = 0;  // active LOW
constexpr int PIN_TFT_RST = 1, PIN_TFT_DC = 2, PIN_TFT_MOSI = 3, PIN_TFT_CS = 4, PIN_TFT_SCLK = 5;
constexpr int PIN_TFT_BACKLIGHT = 38;  // active LOW
constexpr int PIN_LED_CLOCK = 39, PIN_LED_DATA = 40;

constexpr uint32_t FORGET_HOLD_MS = 5000;
constexpr uint32_t DIM_AFTER_MS = 30000;
constexpr uint32_t RESULT_SHOW_MS = 2500;
constexpr uint32_t RX_TIMEOUT_MS = 3000;
constexpr uint32_t STRANGER_TIMEOUT_MS = 15000;  // connected but never proved to be our phone
constexpr uint32_t CAPS_HOLD_MS = 200;           // macOS ignores a very short Caps Lock press
constexpr uint32_t CAPS_CONFIRM_MS = 1000;
