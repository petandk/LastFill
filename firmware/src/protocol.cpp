#include "protocol.h"

#include <string.h>

#include <initializer_list>

void wipe(void *data, size_t length) {
  volatile uint8_t *p = static_cast<volatile uint8_t *>(data);
  while (length--) *p++ = 0;
}

uint32_t crc32(const uint8_t *data, size_t length) {
  uint32_t crc = 0xFFFFFFFF;
  for (size_t i = 0; i < length; i++) {
    crc ^= data[i];
    for (int bit = 0; bit < 8; bit++) crc = (crc & 1) ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
  }
  return ~crc;
}

static uint16_t u16(const uint8_t *p) { return p[0] | (p[1] << 8); }

bool parsePayload(const uint8_t *data, size_t length, Payload &out) {
  constexpr size_t kHeader = 11;
  if (length < kHeader || data[0] != 1 || data[1] > 3 || data[3] > 3) return false;
  out.mode = static_cast<Mode>(data[1]);
  out.flags = data[2];
  out.os = data[3];
  out.layout = data[4];
  out.keyDelay = u16(data + 5);
  out.tabDelay = u16(data + 7);
  out.stepDelay = u16(data + 9);
  size_t at = kHeader;
  for (TextSpan *span : {&out.login, &out.password, &out.text}) {
    if (length - at < 2) return false;
    span->length = u16(data + at);
    at += 2;
    if (length - at < span->length) return false;
    span->data = data + at;
    at += span->length;
  }
  return at == length;
}

Error Receiver::begin(const uint8_t *body, size_t length, uint32_t now) {
  clear();
  if (length != 7) return Error::BadMessage;
  id_ = body[0];
  expected_ = u16(body + 1);
  crc_ = u16(body + 3) | (static_cast<uint32_t>(u16(body + 5)) << 16);
  if (expected_ == 0 || expected_ > MAX_PAYLOAD) return fail(Error::BadMessage);
  last_ = now;
  state_ = State::Receiving;
  return Error::None;
}

Error Receiver::data(const uint8_t *body, size_t length, uint32_t now) {
  if (state_ != State::Receiving || length < 4 || body[0] != id_ || u16(body + 1) != received_) {
    return fail(Error::BadMessage);
  }
  const size_t count = length - 3;
  if (count > expected_ - received_) return fail(Error::BadMessage);
  memcpy(buffer_ + received_, body + 3, count);
  received_ += count;
  last_ = now;
  if (received_ == expected_) {
    if (crc32(buffer_, expected_) != crc_) return fail(Error::Checksum);
    state_ = State::Complete;
  }
  return Error::None;
}

void Receiver::clear() {
  wipe(buffer_, sizeof(buffer_));
  expected_ = received_ = 0;
  crc_ = 0;
  state_ = State::Idle;
}
