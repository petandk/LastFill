import 'dart:convert';

import '../core/models.dart';

class Snippet {
  const Snippet(this.name, this.text);
  final String name;
  final String text;
}

const speeds = [5, 12, 30]; // ms between keys: fast, normal, safe
const autoClearChoices = [30, 60, 0]; // seconds, 0 = never

/// Everything the app remembers. NEVER the login, the password or unsaved text.
class Settings {
  String lang = 'es';
  String theme = 'aqua';
  SendMode mode = SendMode.classic;
  int stepDelayMs = 1800;
  int tabDelayMs = 100;
  bool enterSeparator = false;
  bool useLogin = true;
  bool usePassword = true;
  bool customEnter = true;
  bool textEnter = false;
  bool shiftEnter = false;
  bool voiceToText = true;
  bool voiceToSend = false;
  int speed = 1;
  int? customSpeedMs;
  int autoClear = 60;
  HostOs os = HostOs.windows;
  Map<HostOs, KeyLayout> layouts = {
    HostOs.windows: KeyLayout.es,
    HostOs.linux: KeyLayout.us,
    HostOs.mac: KeyLayout.es,
  };
  bool macSwapped = true;
  bool macOldSpanish = false;
  List<KeyLayout> pinned = [...KeyLayout.values];
  List<Snippet> snippets = [];
  String? dongleAddress;
  String dongleName = '';

  int get keyDelayMs => customSpeedMs ?? speeds[speed];
  KeyLayout get layout => layouts[os]!;
  Keymap get keymap =>
      Keymap(layout, os, macSwapped: macSwapped, macOldSpanish: macOldSpanish);

  SendOptions get options => SendOptions(
    mode: mode,
    keymap: keymap,
    useLogin: useLogin,
    usePassword: usePassword,
    pressEnter: mode == SendMode.text ? textEnter : customEnter,
    shiftEnterNewlines: shiftEnter,
    enterAsSeparator: enterSeparator,
    keyDelayMs: keyDelayMs,
    tabDelayMs: tabDelayMs,
    stepDelayMs: stepDelayMs,
  );

  String encode() => jsonEncode({
    'lang': lang,
    'theme': theme,
    'mode': mode.name,
    'stepDelayMs': stepDelayMs,
    'tabDelayMs': tabDelayMs,
    'enterSeparator': enterSeparator,
    'useLogin': useLogin,
    'usePassword': usePassword,
    'customEnter': customEnter,
    'textEnter': textEnter,
    'shiftEnter': shiftEnter,
    'voiceToText': voiceToText,
    'voiceToSend': voiceToSend,
    'speed': speed,
    'customSpeedMs': customSpeedMs,
    'autoClear': autoClear,
    'os': os.name,
    'layouts': {for (final e in layouts.entries) e.key.name: e.value.name},
    'macSwapped': macSwapped,
    'macOldSpanish': macOldSpanish,
    'pinned': [for (final l in pinned) l.name],
    'snippets': [
      for (final s in snippets) [s.name, s.text],
    ],
    'dongleAddress': dongleAddress,
    'dongleName': dongleName,
  });

  /// Missing or damaged values keep their default.
  static Settings decode(String? source) {
    final s = Settings();
    if (source == null) return s;
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return s;
    }
    if (decoded is! Map<String, dynamic>) return s;
    final m = decoded;
    T get<T>(String key, T fallback) => m[key] is T ? m[key] as T : fallback;
    int number(String key, int fallback, int min, int max) =>
        get<int>(key, fallback).clamp(min, max);
    T choice<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);

    s.lang = const ['es', 'en', 'ru'].contains(m['lang'])
        ? m['lang'] as String
        : s.lang;
    s.theme = get('theme', s.theme);
    s.mode = choice(SendMode.values, m['mode'], s.mode);
    s.stepDelayMs = number('stepDelayMs', s.stepDelayMs, 150, 3000);
    s.tabDelayMs = number('tabDelayMs', s.tabDelayMs, 20, 1000);
    s.enterSeparator = get('enterSeparator', s.enterSeparator);
    s.useLogin = get('useLogin', s.useLogin);
    s.usePassword = get('usePassword', s.usePassword);
    s.customEnter = get('customEnter', s.customEnter);
    s.textEnter = get('textEnter', s.textEnter);
    s.shiftEnter = get('shiftEnter', s.shiftEnter);
    s.voiceToText = get('voiceToText', s.voiceToText);
    s.voiceToSend = get('voiceToSend', s.voiceToSend);
    s.speed = number('speed', s.speed, 0, speeds.length - 1);
    s.customSpeedMs = get<int?>('customSpeedMs', null)?.clamp(1, 100);
    s.autoClear = autoClearChoices.contains(m['autoClear'])
        ? m['autoClear'] as int
        : s.autoClear;
    s.os = choice(HostOs.values, m['os'], s.os);
    final layouts = get<Map<String, dynamic>>('layouts', const {});
    for (final os in HostOs.values) {
      s.layouts[os] = choice(
        KeyLayout.values,
        layouts[os.name],
        s.layouts[os]!,
      );
    }
    s.macSwapped = get('macSwapped', s.macSwapped);
    s.macOldSpanish = get('macOldSpanish', s.macOldSpanish);
    final pinned = get<List<dynamic>>('pinned', const []);
    final kept = [
      for (final l in KeyLayout.values)
        if (pinned.contains(l.name)) l,
    ];
    if (kept.isNotEmpty) s.pinned = kept;
    s.snippets = [
      for (final e in get<List<dynamic>>('snippets', const []))
        if (e case [final String name, final String text]) Snippet(name, text),
    ];
    s.dongleAddress = get<String?>('dongleAddress', null);
    s.dongleName = get('dongleName', s.dongleName);
    return s;
  }
}
