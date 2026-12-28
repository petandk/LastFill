#pragma once
#include <stdint.h>

#include "protocol.h"

enum class Caps : uint8_t { Off = 0, On = 1, Unknown = 255 };

struct TypeResult {
  Status status;  // Done, Stopped or Error
  Error error;
};

/// Called while waiting between keys. Returns false to stop typing.
using KeepGoing = bool (*)(uint8_t percent);

void keyboardBegin();
Caps keyboardCaps();
TypeResult typePayload(const Payload &payload, KeepGoing keepGoing);
/// First 6 keys of the top letter row, space, Shift+1..0 and the key left of the 1.
TypeResult typeLayoutTest(KeepGoing keepGoing);
