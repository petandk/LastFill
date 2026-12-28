#pragma once
// Turns text into key presses. Plain C++ with no Arduino, so it can be tested on a PC.
#include "protocol.h"

enum KeyMod : uint8_t { MOD_SHIFT = 1, MOD_ALTGR = 2 };

struct Stroke {
  uint8_t key;   // USB HID usage
  uint8_t mods;
};

constexpr uint8_t KEY_USAGE_ENTER = 0x28, KEY_USAGE_TAB = 0x2B, KEY_USAGE_SPACE = 0x2C;

bool layoutExists(uint8_t layout, uint8_t os);

/// Walks a UTF-8 text one character at a time.
class StrokeReader {
 public:
  StrokeReader(TextSpan text, uint8_t layout, uint8_t os, bool lineBreaks, bool shiftEnter);
  enum class Result : uint8_t { End, Ok, NotTypeable };
  /// Gives 1 or 2 strokes (2 when the character needs a dead key).
  Result next(Stroke out[2], uint8_t &count);

 private:
  const uint8_t *at_, *end_;
  const struct KeyTable *table_;
  bool lineBreaks_, shiftEnter_;
};

/// Counts the strokes, or returns -1 if any character can't be typed.
int countStrokes(TextSpan text, uint8_t layout, uint8_t os, bool lineBreaks);
