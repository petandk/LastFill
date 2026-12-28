import 'models.dart';

/// Tidies text from dictation or pasting. Only for Text mode: a login or
/// password must never be changed, not even a quote.
String tidyText(String s) => s
    .replaceAll(RegExp('[\u2018\u2019]'), "'")
    .replaceAll(RegExp('[\u201C\u201D]'), '"')
    .replaceAll(RegExp('[\u2013\u2014]'), '-')
    .replaceAll('\u2026', '...')
    .replaceAll('\u00A0', ' ')
    .replaceAll('\r', '');

final _emoji = RegExp(r'\p{Extended_Pictographic}', unicode: true);
bool hasEmoji(String s) => _emoji.hasMatch(s);

/// The first character [map] can't type, or null if all of them are fine.
/// Uses the same tables as the dongle, which checks again before typing.
String? firstUntypeable(String s, Keymap map, {bool allowLineBreaks = false}) {
  final extra = map.extra;
  for (final rune in s.runes) {
    final ascii = rune >= 0x20 && rune <= 0x7E;
    final whitespace = allowLineBreaks && (rune == 0x09 || rune == 0x0A);
    if (!ascii && !whitespace && !extra.runes.contains(rune)) {
      return String.fromCharCode(rune);
    }
  }
  return null;
}
