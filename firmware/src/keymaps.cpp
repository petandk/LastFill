#include "keymaps.h"

struct KeyEntry {
  uint16_t ch;
  uint8_t key1, mods1, key2, mods2;
};
struct KeyTable {
  uint8_t layout, os;
  const KeyEntry *entries;  // sorted by character
  uint16_t count;
};

#include "keymaps_data.inc"

static const KeyTable *findTable(uint8_t layout, uint8_t os) {
  for (const KeyTable &t : kTables) {
    if (t.layout == layout && t.os == os) return &t;
  }
  return nullptr;
}

bool layoutExists(uint8_t layout, uint8_t os) { return findTable(layout, os) != nullptr; }

static const KeyEntry *findEntry(const KeyTable &table, uint32_t ch) {
  int low = 0, high = table.count - 1;
  while (low <= high) {
    const int middle = (low + high) / 2;
    const uint16_t value = table.entries[middle].ch;
    if (value == ch) return &table.entries[middle];
    if (value < ch) low = middle + 1;
    else high = middle - 1;
  }
  return nullptr;
}

StrokeReader::StrokeReader(TextSpan text, uint8_t layout, uint8_t os, bool lineBreaks, bool shiftEnter)
    : at_(text.data), end_(text.data + text.length), table_(findTable(layout, os)), lineBreaks_(lineBreaks),
      shiftEnter_(shiftEnter) {}

/// Returns 0xFFFFFFFF for damaged UTF-8.
static uint32_t nextCharacter(const uint8_t *&at, const uint8_t *end) {
  const uint8_t first = *at++;
  if (first < 0x80) return first;
  const int extra = (first >> 5) == 6 ? 1 : (first >> 4) == 14 ? 2 : (first >> 3) == 30 ? 3 : 0;
  if (extra == 0 || end - at < extra) return 0xFFFFFFFF;
  uint32_t ch = first & (0x3F >> extra);
  for (int i = 0; i < extra; i++) {
    if ((*at & 0xC0) != 0x80) return 0xFFFFFFFF;
    ch = (ch << 6) | (*at++ & 0x3F);
  }
  return ch;
}

StrokeReader::Result StrokeReader::next(Stroke out[2], uint8_t &count) {
  if (at_ >= end_) return Result::End;
  const uint32_t ch = nextCharacter(at_, end_);
  count = 1;
  if (lineBreaks_ && ch == '\n') {
    out[0] = {KEY_USAGE_ENTER, static_cast<uint8_t>(shiftEnter_ ? MOD_SHIFT : 0)};
    return Result::Ok;
  }
  if (lineBreaks_ && ch == '\t') {
    out[0] = {KEY_USAGE_TAB, 0};
    return Result::Ok;
  }
  const KeyEntry *entry = table_ ? findEntry(*table_, ch) : nullptr;
  if (!entry) return Result::NotTypeable;
  out[0] = {entry->key1, entry->mods1};
  if (entry->key2) {
    out[1] = {entry->key2, entry->mods2};
    count = 2;
  }
  return Result::Ok;
}

int countStrokes(TextSpan text, uint8_t layout, uint8_t os, bool lineBreaks) {
  StrokeReader reader(text, layout, os, lineBreaks, false);
  Stroke strokes[2];
  uint8_t count;
  int total = 0;
  for (;;) {
    switch (reader.next(strokes, count)) {
      case StrokeReader::Result::End: return total;
      case StrokeReader::Result::NotTypeable: return -1;
      case StrokeReader::Result::Ok: total += count;
    }
  }
}
