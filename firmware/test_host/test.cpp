// Runs on the PC: checks the receiver, the payload parser and the key tables.
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "../include/keymaps.h"

static int failures = 0;
#define CHECK(c) do { if (!(c)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

using Bytes = std::vector<uint8_t>;
static Bytes beginFor(const Bytes &p, uint8_t id) {
  const uint32_t c = crc32(p.data(), p.size());
  return {id, uint8_t(p.size()), uint8_t(p.size() >> 8), uint8_t(c), uint8_t(c >> 8), uint8_t(c >> 16), uint8_t(c >> 24)};
}
static Error feed(Receiver &r, const Bytes &p, uint8_t id, size_t at, size_t n) {
  Bytes d = {id, uint8_t(at), uint8_t(at >> 8)};
  d.insert(d.end(), p.begin() + at, p.begin() + at + n);
  return r.data(d.data(), d.size(), 0);
}
static TextSpan span(const char *s) { return {reinterpret_cast<const uint8_t *>(s), uint16_t(strlen(s))}; }
static bool allZero(const Receiver &r) {
  for (size_t i = 0; i < MAX_PAYLOAD; i++) if (r.bytes()[i]) return false;
  return true;
}

int main() {
  CHECK(crc32(reinterpret_cast<const uint8_t *>("123456789"), 9) == 0xCBF43926);

  // The same bytes the app's own test expects
  const Bytes p = {1, 1, 7, 2, 1, 12, 0, 100, 0, 0xF4, 1, 3, 0, 0x61, 0xC3, 0xB1, 1, 0, 0x62, 0, 0};
  Payload out;
  CHECK(parsePayload(p.data(), p.size(), out));
  CHECK(out.mode == Mode::TwoStep && out.os == 2 && out.layout == 1 && out.keyDelay == 12 && out.stepDelay == 500);
  CHECK(out.login.length == 3 && out.password.length == 1 && out.password.data[0] == 'b' && out.text.length == 0);
  for (size_t n = 0; n < p.size(); n++) CHECK(!parsePayload(p.data(), n, out));
  Bytes longer = p; longer.push_back(0);
  CHECK(!parsePayload(longer.data(), longer.size(), out));

  static Receiver r;
  r.clear();
  Bytes b = beginFor(p, 9);
  CHECK(r.begin(b.data(), b.size(), 0) == Error::None);
  CHECK(feed(r, p, 9, 0, 10) == Error::None && !r.complete());
  CHECK(feed(r, p, 9, 10, p.size() - 10) == Error::None && r.complete());
  CHECK(r.size() == p.size() && memcmp(r.bytes(), p.data(), p.size()) == 0);
  r.clear();
  CHECK(allZero(r) && !r.complete());

  r.begin(b.data(), b.size(), 0);  // wrong order
  CHECK(feed(r, p, 9, 5, 5) == Error::BadMessage && allZero(r));
  r.begin(b.data(), b.size(), 0);  // someone else's id
  CHECK(feed(r, p, 8, 0, 5) == Error::BadMessage);
  Bytes damaged = p; damaged[13] ^= 1;
  r.begin(b.data(), b.size(), 0);
  CHECK(feed(r, damaged, 9, 0, p.size()) == Error::Checksum && allZero(r) && !r.complete());
  r.begin(b.data(), b.size(), 0);  // more than announced
  CHECK(feed(r, p, 9, 0, 20) == Error::None);
  Bytes tooMuch = {9, 20, 0, 1, 2, 3};
  CHECK(r.data(tooMuch.data(), tooMuch.size(), 0) == Error::BadMessage);
  Bytes huge = {1, 0x01, 0x20, 0, 0, 0, 0};  // 8193 bytes
  CHECK(r.begin(huge.data(), huge.size(), 0) == Error::BadMessage);
  r.begin(b.data(), b.size(), 1000);
  CHECK(!r.timedOut(3999, 3000) && r.timedOut(4001, 3000));

  // Every printable ASCII character on every table
  std::string ascii;
  for (char c = 0x20; c < 0x7F; c++) ascii += c;
  int tables = 0;
  for (int layout = 0; layout < 16; layout++) for (int os = 0; os < 4; os++) {
    if (!layoutExists(layout, os)) continue;
    tables++;
    CHECK(countStrokes(span(ascii.c_str()), layout, os, false) >= 95);
  }
  CHECK(tables == 18);
  CHECK(!layoutExists(14, 0) && !layoutExists(5, 0));
  CHECK(countStrokes(span("a"), 5, 0, false) == -1);

  CHECK(countStrokes(span("ab"), 1, 0, false) == 2);
  CHECK(countStrokes(span("\xC3\xB1"), 1, 0, false) == 1);          // n tilde, ES
  CHECK(countStrokes(span("\xC3\xB1"), 0, 0, false) == -1);         // ...not on US
  CHECK(countStrokes(span("\xC3\xA1~"), 1, 0, false) == 4);         // dead key + letter, dead key + space
  CHECK(countStrokes(span("\xF0\x9F\x98\x80"), 1, 0, true) == -1);  // emoji
  CHECK(countStrokes(span("\xC3"), 1, 0, true) == -1);              // cut in half
  CHECK(countStrokes(span("a\n\tb"), 1, 0, false) == -1 && countStrokes(span("a\n\tb"), 1, 0, true) == 4);

  Stroke s[2]; uint8_t n;
  StrokeReader nl(span("\n"), 1, 0, true, true);
  CHECK(nl.next(s, n) == StrokeReader::Result::Ok && s[0].key == KEY_USAGE_ENTER && s[0].mods == MOD_SHIFT);
  StrokeReader at(span("@"), 1, 0, false, false);
  CHECK(at.next(s, n) == StrokeReader::Result::Ok && n == 1 && s[0].key == 0x1F && s[0].mods == MOD_ALTGR);

  printf(failures ? "%d FAILED\n" : "all host tests passed\n", failures);
  return failures != 0;
}
