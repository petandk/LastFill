#pragma once
#include <stdint.h>

#include "protocol.h"

enum class View : uint8_t { NoPhone, Waiting, Pin, Connected, Typing, Done, Stopped, Error, Holding, Info };

struct ScreenState {
  View view = View::Waiting;
  uint8_t language = 0;  // 0 es, 1 en, 2 ru
  uint8_t percent = 0;   // Typing and Holding
  Error error = Error::None;
  uint32_t pin = 0;
  uint16_t keyDelay = 0;
  bool caps = false;
  char computer[16] = "";
  bool operator==(const ScreenState &) const = default;
};

void screenBegin();
/// Redraws only when something changed.
void screenShow(const ScreenState &state);
void screenDim(bool dim);
/// The light always has the colour of the main text; it breathes while waiting.
void screenLight(View view, bool off);
