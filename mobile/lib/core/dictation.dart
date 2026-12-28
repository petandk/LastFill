/// A shorter silence between two phrases is a comma, a longer one a full stop.
const commaPauseMs = 2500;

final _punctuated = RegExp(r'[.,;:?!…]$');
final _sentenceEnd = RegExp(r'[.?!…]$');

/// What to add after [before] for a spoken [phrase]: separator and phrase.
/// [pauseMs] is the silence before it, null for the first phrase.
String joinSpoken(
  String before,
  String phrase, {
  required int? pauseMs,
  required bool punctuate,
}) {
  final said = before.trimRight();
  final spaced = before.isEmpty || said.length < before.length;
  if (!punctuate) return '${spaced ? '' : ' '}$phrase';
  final newLine = said.isEmpty || before.endsWith('\n');
  if (newLine || _sentenceEnd.hasMatch(said)) {
    return '${spaced ? '' : ' '}${_capital(phrase)}';
  }
  if (spaced || pauseMs == null || _punctuated.hasMatch(said)) {
    return '${spaced ? '' : ' '}$phrase';
  }
  return pauseMs < commaPauseMs ? ', $phrase' : '. ${_capital(phrase)}';
}

/// The full stop missing at the end, if any.
String closingStop(String said) =>
    said.trim().isEmpty || _punctuated.hasMatch(said.trimRight()) ? '' : '.';

String _capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
