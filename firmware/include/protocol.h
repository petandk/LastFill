#pragma once
// docs/protocol.md is the reference. Plain C++ with no Arduino, so it can be tested on a PC.
#include <stddef.h>
#include <stdint.h>

constexpr char SERVICE_UUID[] = "0a16b35b-a04d-4e0a-a3ea-7ae6abc6a4f2";
constexpr char COMMAND_UUID[] = "06d459b9-b3cc-4b82-ad83-51a1f1f38d4e";
constexpr char STATUS_UUID[] = "37a8f491-9ea5-444f-b806-ec489e4cedc7";

constexpr size_t MAX_PAYLOAD = 8192;

enum class Command : uint8_t { Begin = 1, Data = 2, Abort = 3, SetLang = 4, LayoutTest = 5 };
enum class Status : uint8_t { Ready = 1, Typing = 2, Done = 3, Stopped = 4, Error = 5, HostInfo = 6 };
enum class Error : uint8_t {
  None = 0, BadMessage = 1, Checksum = 2, Timeout = 3, NotTypeable = 4,
  CapsLock = 5, Busy = 6, UsbNotReady = 7, NoLayout = 8,
};
enum class Mode : uint8_t { Classic = 0, TwoStep = 1, Custom = 2, Text = 3 };
enum Flag : uint8_t { F_LOGIN = 1, F_PASSWORD = 2, F_ENTER = 4, F_SHIFT_ENTER = 8, F_ENTER_SEPARATOR = 16 };

struct TextSpan {
  const uint8_t *data;
  uint16_t length;
};

struct Payload {
  Mode mode;
  uint8_t flags, os, layout;
  uint16_t keyDelay, tabDelay, stepDelay;
  TextSpan login, password, text;
};

void wipe(void *data, size_t length);  // the compiler may not remove it
uint32_t crc32(const uint8_t *data, size_t length);
bool parsePayload(const uint8_t *data, size_t length, Payload &out);

/// Collects BEGIN + DATA. Nothing is usable until everything arrived and the CRC matches.
class Receiver {
 public:
  Error begin(const uint8_t *body, size_t length, uint32_t now);
  Error data(const uint8_t *body, size_t length, uint32_t now);
  bool timedOut(uint32_t now, uint32_t limit) const { return state_ == State::Receiving && now - last_ > limit; }
  bool complete() const { return state_ == State::Complete; }
  const uint8_t *bytes() const { return buffer_; }
  size_t size() const { return expected_; }
  void clear();

 private:
  enum class State : uint8_t { Idle, Receiving, Complete };
  Error fail(Error e) { clear(); return e; }
  uint8_t buffer_[MAX_PAYLOAD];
  size_t expected_ = 0, received_ = 0;
  uint32_t crc_ = 0, last_ = 0;
  uint8_t id_ = 0;
  State state_ = State::Idle;
};
