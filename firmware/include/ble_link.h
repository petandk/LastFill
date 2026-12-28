#pragma once
#include <stdint.h>

#include "protocol.h"

// The encrypted link with the phone. One phone only; pairing opens only with the button.
enum class LinkState : uint8_t { NoPhone, Waiting, Pairing, Connected };

enum class Request : uint8_t { None, Payload, LayoutTest };

void linkBegin();
/// Call often from the main task: sends pending statuses, applies timeouts and new PINs.
void linkPump();
LinkState linkState();
uint32_t linkPin();
/// Forgets the phone and starts pairing with a new PIN.
void linkForgetAndPair();

/// Something to type, if any. While it is being handled new data is refused; finish with linkRelease().
Request linkTake();
const uint8_t *linkPayload();
size_t linkPayloadSize();
void linkRelease();  // wipes the payload

/// True if the phone asked to stop or went away since linkTake().
bool linkAborted();
void linkSend(Status status);
void linkSend(Status status, uint8_t value);
/// Tells the phone which system and Caps Lock state the dongle sees.
void linkHostInfo(uint8_t os, uint8_t caps);
/// Language chosen in the app, or -1 if nothing new.
int linkNewLanguage();
/// An error that happened while receiving, for the screen.
Error linkNewError();
