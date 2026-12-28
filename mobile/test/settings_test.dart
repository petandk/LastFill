import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lastfill/app/settings.dart';
import 'package:lastfill/core/models.dart';
import 'package:lastfill/ui/palette.dart';
import 'package:lastfill/ui/strings.dart';

void main() {
  test('settings survive saving and loading', () {
    final s = Settings()
      ..lang = 'ru'
      ..mode = SendMode.twoStep
      ..stepDelayMs = 500
      ..customSpeedMs = 7
      ..autoClear = 0
      ..macSwapped = false
      ..pinned = [KeyLayout.es, KeyLayout.uk]
      ..snippets = [const Snippet('🚀 Git', 'git pull')]
      ..dongleAddress = 'AA:BB'
      ..dongleName = 'LastFill-6E90';
    s.layouts[HostOs.linux] = KeyLayout.dvorak;
    final copy = Settings.decode(s.encode());
    expect(copy.encode(), s.encode());
    expect(copy.stepDelayMs, 500);
    expect(copy.snippets.single.name, '🚀 Git');
  });

  test('damaged settings fall back to the defaults', () {
    final fresh = Settings().encode();
    for (final bad in [
      null,
      '',
      '{',
      '[]',
      '{"mode":5,"stepDelayMs":"x","layouts":3,"pinned":[1],"snippets":[["a"]]}',
    ]) {
      expect(Settings.decode(bad).encode(), fresh, reason: '$bad');
    }
    expect(Settings.decode('{"stepDelayMs":99999}').stepDelayMs, 3000);
  });

  test('nothing secret has a place in the settings', () {
    final keys = (jsonDecode(Settings().encode()) as Map).keys;
    expect(keys, isNot(contains('login')));
    expect(keys, isNot(contains('password')));
    expect(keys, isNot(contains('text')));
  });

  test('every language has every text', () {
    final keys = strings['es']!.keys.toSet();
    for (final MapEntry(:key, :value) in strings.entries) {
      expect(value.keys.toSet(), keys, reason: key);
    }
    for (final p in palettes) {
      expect(keys, contains('theme.${p.id}'));
    }
    for (var code = 1; code <= 8; code++) {
      expect(keys, contains('err$code'));
    }
  });
}
