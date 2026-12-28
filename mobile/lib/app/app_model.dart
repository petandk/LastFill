import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/dictation.dart';
import '../core/characters.dart';
import '../core/models.dart';
import '../core/protocol.dart';
import '../ui/strings.dart';
import 'settings.dart';

enum Link { off, searching, ready, bluetoothOff, noPermission }

enum ToastKind { ok, busy, error }

enum Voice { yes, download, no }

/// State and actions of the whole app. Never prints or stores credentials.
class AppModel extends ChangeNotifier with WidgetsBindingObserver {
  AppModel(this._prefs) : settings = Settings.decode(_prefs.getString(_key)) {
    WidgetsBinding.instance.addObserver(this);
    _native.setMethodCallHandler(_onNative);
    _fields.setMethodCallHandler(_onFields);
    text.addListener(_onText);
    _idleTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _autoClear(),
    );
    if (paired) _native.invokeMethod('connect', settings.dongleAddress);
    _native.invokeMethod('language', settings.lang);
    checkVoice();
  }

  static const _key = 'settings';
  static const _native = MethodChannel('lastfill/native');
  static const _fields = MethodChannel('lastfill/login_fields');

  final SharedPreferences _prefs;
  final Settings settings;
  final text = TextEditingController();

  Link link = Link.off;
  int _maxWrite = 20;
  HostOs? detectedOs;
  Voice voice = Voice.no;
  bool listening = false;
  bool _typingPhrases = false;
  bool _heardSomething = false, _stopTapped = false;
  int _pauseMs = 0;
  String _spoken = ''; // last phrase, to punctuate the next one
  final _phrases = <String>[];

  /// Listening, or still typing what was said.
  bool get dictating => listening || _typingPhrases;
  bool sending = false;
  bool pairing = false;
  bool showError = false; // red "Error" in the status pill for a moment
  String? toast;
  ToastKind toastKind = ToastKind.busy;

  int _loginLength = 0, _passwordLength = 0;
  bool _loginBad = false, _passwordBad = false;
  bool get loginBad => _loginBad;
  bool get passwordBad => _passwordBad;

  DateTime _sendStart = DateTime(0);
  DateTime _lastActivity = DateTime.now();
  Timer? _toastTimer, _watchdog, _pillTimer;
  late final Timer _idleTimer;
  Completer<DongleStatus?>? _finished;
  Completer<bool>? _waitingForLink;
  int _messageId = Random().nextInt(256);

  bool get paired => settings.dongleAddress != null;

  String t(String key, [String a = '', String b = '']) =>
      translate(settings.lang, key, a, b);
  String layoutName(KeyLayout l) => t('layout.${l.code}');

  // --- Settings ---

  /// Applies a change, saves it and redraws.
  void change(void Function(Settings s) edit) {
    edit(settings);
    _save();
    notifyListeners();
  }

  void _save() => _prefs.setString(_key, settings.encode());

  void setLanguage(String lang) {
    change((s) => s.lang = lang);
    _native.invokeMethod('language', lang);
    _sendLanguage();
    checkVoice();
  }

  void setOs(HostOs os) {
    if (!sending) change((s) => s.os = os);
  }

  void setLayout(KeyLayout layout) => change((s) => s.layouts[s.os] = layout);

  void cycleLayout() {
    final list = settings.pinned;
    setLayout(list[(list.indexOf(settings.layout) + 1) % list.length]);
  }

  void unpin(KeyLayout layout) => change((s) {
    if (s.pinned.length < 2) return;
    s.pinned.remove(layout);
    for (final os in HostOs.values) {
      if (s.layouts[os] == layout) s.layouts[os] = s.pinned.first;
    }
  });

  void pin(KeyLayout layout) => change((s) {
    s.pinned = [
      for (final l in KeyLayout.values)
        if (l == layout || s.pinned.contains(l)) l,
    ];
  });

  void useKeymap(Keymap map) {
    pin(map.layout);
    change((s) {
      s.os = map.os;
      s.layouts[map.os] = map.layout;
      if (map.os == HostOs.mac) {
        s.macSwapped = map.macSwapped;
        s.macOldSpanish = map.macOldSpanish;
      }
    });
    say(
      t('tKbSet', '${layoutName(map.layout)} · ${map.os.label}'),
      ToastKind.ok,
    );
  }

  // --- Messages on screen ---

  void say(String message, [ToastKind kind = ToastKind.busy, int? seconds]) {
    _toastTimer?.cancel();
    toast = message;
    toastKind = kind;
    final show = seconds ?? (kind == ToastKind.error ? 5 : 3);
    if (show > 0) {
      _toastTimer = Timer(Duration(seconds: show), () {
        toast = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void _fail(String key) {
    showError = true;
    _pillTimer?.cancel();
    _pillTimer = Timer(const Duration(seconds: 4), () {
      showError = false;
      notifyListeners();
    });
    say(t(key), ToastKind.error);
  }

  // --- Fields ---

  Future<void> _onFields(MethodCall call) async {
    if (call.method != 'changed') return;
    final [
      login as int,
      password as int,
      loginBad as bool,
      passwordBad as bool,
    ] = call.arguments as List;
    if (login != _loginLength || password != _passwordLength) touched();
    _loginLength = login;
    _passwordLength = password;
    _loginBad = loginBad;
    _passwordBad = passwordBad;
    notifyListeners();
  }

  void _onText() {
    touched();
    notifyListeners();
  }

  /// What is wrong with a text, ready to show, or null.
  String? textProblem(String value) {
    final bad = firstUntypeable(
      tidyText(value),
      settings.keymap,
      allowLineBreaks: true,
    );
    if (bad == null) return null;
    return hasEmoji(bad)
        ? t('emojiErr')
        : t('charErr', bad, layoutName(settings.layout));
  }

  bool get canSend {
    final o = settings.options;
    if (o.mode == SendMode.text) {
      return text.text.isNotEmpty && textProblem(text.text) == null;
    }
    return (o.sendsLogin || o.sendsPassword || o.pressEnter) &&
        (!o.sendsLogin || (_loginLength > 0 && !_loginBad)) &&
        (!o.sendsPassword || (_passwordLength > 0 && !_passwordBad));
  }

  void clear() {
    if (sending || dictating) return;
    settings.mode == SendMode.text ? text.clear() : _clearCredentials();
    toast = null;
    notifyListeners();
  }

  void _clearCredentials() {
    _loginLength = _passwordLength = 0;
    _loginBad = _passwordBad = false;
    _fields.invokeMethod('clear');
  }

  void touched() => _lastActivity = DateTime.now();

  @visibleForTesting
  void pretendIdle(Duration time) =>
      _lastActivity = DateTime.now().subtract(time);

  void _autoClear() {
    final limit = settings.autoClear;
    if (limit == 0 || sending || (_loginLength == 0 && _passwordLength == 0)) {
      return;
    }
    if (DateTime.now().difference(_lastActivity).inSeconds < limit) return;
    _clearCredentials();
    say(t('tAutoCleared'));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _autoClear();
  }

  // --- Dongle ---

  Future<void> _onNative(MethodCall call) async {
    if (call.method == 'state') {
      final [name as String, maxWrite as int] = call.arguments as List;
      _maxWrite = maxWrite;
      link = Link.values.asNameMap()[name] ?? Link.off;
      if (link == Link.ready) {
        _sendLanguage();
        _waitingForLink?.complete(true);
        _waitingForLink = null;
      } else {
        // The computer may be another one next time
        if (!sending) detectedOs = null;
        _finish(null);
      }
      notifyListeners();
    } else if (call.method == 'status') {
      _onStatus(DongleStatus.parse(call.arguments as Uint8List));
    } else if (call.method == 'voice') {
      final [kind as String, heard as String] = call.arguments as List;
      _onVoice(kind, heard);
    }
  }

  void _onStatus(DongleStatus? status) {
    switch (status) {
      case HostInfo(:final os):
        if (os != null && os != detectedOs) {
          detectedOs = os;
          setOs(os);
          notifyListeners();
        }
      case Typing(:final percent):
        if (_finished == null) return;
        _feedWatchdog();
        say(t('tTyping', '$percent'), ToastKind.busy, 0);
      case Done() || Stopped() || Failed():
        _finish(status);
      case Ready() || null:
        break;
    }
  }

  void _finish(DongleStatus? result) {
    _watchdog?.cancel();
    final waiting = _finished;
    _finished = null;
    waiting?.complete(result);
  }

  /// The dongle reports while typing; silence means something broke.
  void _feedWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 12), () {
      _native.invokeMethod('abort');
      _finish(const Failed(0));
    });
  }

  void _sendLanguage() {
    if (link != Link.ready) return;
    _native.invokeMethod('send', [
      setLanguageCommand(const ['es', 'en', 'ru'].indexOf(settings.lang)),
    ]);
  }

  Future<bool> _waitForLink() async {
    if (link == Link.ready) return true;
    if (link == Link.off || link == Link.noPermission) {
      await _native.invokeMethod('connect', settings.dongleAddress);
    }
    if (link == Link.bluetoothOff || link == Link.noPermission) return false;
    final waiting = _waitingForLink = Completer<bool>();
    return waiting.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _waitingForLink = null;
        return false;
      },
    );
  }

  /// Runs [build]'s commands on the dongle and waits until it has finished.
  Future<bool> _run(Future<List<Uint8List>> Function() build) async {
    sending = true;
    _sendStart = DateTime.now();
    notifyListeners();
    unawaited(_native.invokeMethod('busy', true));
    try {
      if (link != Link.ready) {
        say(t('tConnecting', settings.dongleName), ToastKind.busy, 0);
      }
      if (!await _waitForLink()) {
        if (!sending) return false; // stopped meanwhile
        _fail(switch (link) {
          Link.bluetoothOff => 'tBtOff',
          Link.noPermission => 'tNoPermission',
          _ => 'tNotFound',
        });
        return false;
      }
      if (!sending) return false;
      say(t('tTyping', '0'), ToastKind.busy, 0);
      final commands = await build();
      final finished = _finished = Completer<DongleStatus?>();
      _feedWatchdog();
      final written = await _native.invokeMethod<bool>('send', commands);
      for (final c in commands) {
        c.fillRange(0, c.length, 0);
      }
      if (written != true) {
        // An error from the dongle explains more than the failed write
        await finished.future.timeout(
          const Duration(milliseconds: 400),
          onTimeout: () {
            _finish(null);
            return null;
          },
        );
      }
      switch (await finished.future) {
        case Done():
          return true;
        case Failed(code: 0):
          _fail('tNoAnswer');
        case Failed(:final code):
          _fail(code <= 8 ? 'err$code' : 'err1');
        case Stopped():
          say(t('tStopped'));
        default:
          _fail('tLost');
      }
      return false;
    } on PayloadTooLong {
      _fail('tTooLong');
      return false;
    } finally {
      _watchdog?.cancel();
      _finished = null;
      sending = false;
      touched();
      unawaited(_native.invokeMethod('busy', listening));
      notifyListeners();
    }
  }

  /// [spoken] goes straight to the computer without passing through the box.
  Future<bool> send({String? spoken}) async {
    if (sending || pairing) return false;
    if (spoken == null && (dictating || !canSend)) return false;
    if (!paired) return await pair() && await send(spoken: spoken);
    final o = settings.options;
    final ok = await _run(() async {
      var login = '', password = '';
      if (o.mode != SendMode.text) {
        final read = await _fields.invokeListMethod<String>('read');
        login = read?.elementAtOrNull(0) ?? '';
        password = read?.elementAtOrNull(1) ?? '';
      }
      final payload = buildPayload(
        o,
        login: login,
        password: password,
        text: tidyText(spoken ?? text.text),
      );
      final commands = buildCommands(payload, _messageId++, _maxWrite);
      payload.fillRange(0, payload.length, 0);
      return commands;
    });
    if (!ok) return false;
    if (o.mode != SendMode.text) {
      _clearCredentials();
    } else if (spoken == null) {
      text.clear();
    }
    if (listening) {
      say(t('tListening'), ToastKind.busy, 0);
    } else {
      say(t('tSent'), ToastKind.ok);
    }
    return true;
  }

  void stop() {
    // A double tap on Send must not stop it at once
    if (!sending ||
        DateTime.now().difference(_sendStart).inMilliseconds < 600) {
      return;
    }
    final waiting = _waitingForLink;
    if (waiting != null) {
      _waitingForLink = null;
      sending = false;
      waiting.complete(false);
      toast = null;
      notifyListeners();
      return;
    }
    _native.invokeMethod('abort');
  }

  /// Types the fixed line of the layout check.
  Future<bool> typeLayoutTest() async =>
      !sending &&
      await _run(() async => [Uint8List.fromList(layoutTestCommand)]);

  Future<bool> pair() async {
    if (pairing) return false;
    pairing = true;
    say(t('pairText'), ToastKind.busy, 0);
    final result = await _native.invokeListMethod<String>('pair');
    pairing = false;
    switch (result) {
      case ['ok', final address, final name]:
        change((s) {
          s.dongleAddress = address;
          s.dongleName = name;
        });
        await _native.invokeMethod('connect', address);
        say(t('tPaired'), ToastKind.ok);
        return true;
      case ['closed']:
        say(t('tHold'), ToastKind.busy, 6);
      case ['notFound']:
        _fail('tNotFound');
      case ['bluetoothOff']:
        _fail('tBtOff');
      case ['noPermission']:
        _fail('tNoPermission');
      default:
        _fail('tPairFailed');
    }
    return false;
  }

  void forget() {
    if (sending) return;
    _native.invokeMethod('forget', settings.dongleAddress);
    detectedOs = null;
    change((s) => s.dongleAddress = null);
  }

  // --- Voice, always processed on the phone ---

  String get _voiceLanguage => switch (settings.lang) {
    'en' => 'en-US',
    'ru' => 'ru-RU',
    _ => 'es-ES',
  };

  Future<void> checkVoice() async {
    final answer = await _native.invokeMethod<String>(
      'voiceCheck',
      _voiceLanguage,
    );
    voice = Voice.values.asNameMap()[answer] ?? Voice.no;
    notifyListeners();
  }

  /// Starts or stops listening.
  Future<void> dictate() async {
    if (listening) {
      _stopTapped = true;
      stopDictation();
      return;
    }
    if (dictating || sending || pairing || voice == Voice.no) return;
    if (voice == Voice.download) {
      unawaited(_native.invokeMethod('voiceDownload', _voiceLanguage));
      say(t('tVoiceDownload'), ToastKind.busy, 5);
      Timer(const Duration(seconds: 30), checkVoice);
      return;
    }
    if (!settings.voiceToText && !settings.voiceToSend) {
      say(t('tVoiceNeed'));
      return;
    }
    if (settings.voiceToSend && !paired && !await pair()) return;
    listening = true;
    _heardSomething = _stopTapped = false;
    _spoken = '';
    _phrases.clear();
    say(t('tListening'), ToastKind.busy, 0);
    unawaited(_native.invokeMethod('busy', true));
    if (await _native.invokeMethod<bool>('listen', _voiceLanguage) != true) {
      _endDictation();
      _fail('tNoMic');
    }
  }

  /// Ends after the phrase being spoken. [discard] drops it and all that waits.
  void stopDictation({bool discard = false}) {
    if (discard) {
      _phrases.clear();
      _endDictation();
    }
    _native.invokeMethod('stopListening');
  }

  void _endDictation() {
    listening = false;
    if (!sending) _native.invokeMethod('busy', false);
    notifyListeners();
  }

  void _onVoice(String kind, String heard) {
    if (!listening) return;
    switch (kind) {
      case 'partial':
        final shown = heard.characters.takeLast(60);
        if (!sending) say('🎤 $shown', ToastKind.busy, 0);
      case 'pause':
        _pauseMs = int.tryParse(heard) ?? 0;
      case 'phrase':
        _heardSomething = true;
        _onPhrase(heard);
      case 'end':
        _endDictation();
        // Not after a long silence: the cursor may be somewhere else by then
        if (_stopTapped && heard != 'error') _closeSentence();
        if (heard == 'error' || !_heardSomething) {
          say(t('tNoVoice'));
        } else if (!_typingPhrases) {
          say(t(settings.voiceToSend ? 'tSent' : 'tTranscribed'), ToastKind.ok);
        }
    }
  }

  /// With Enter on, phrases are commands or chat lines: left as spoken.
  bool get _punctuate => !settings.textEnter;

  void _closeSentence() {
    if (!_punctuate) return;
    final stop = closingStop(_spoken);
    if (stop.isEmpty) return;
    if (settings.voiceToText) text.text += stop;
    if (settings.voiceToSend) {
      _phrases.add(stop);
      _typePhrases();
    }
  }

  void _onPhrase(String heard) {
    final pause = _spoken.isEmpty ? null : _pauseMs;
    if (settings.voiceToText) {
      text.text += joinSpoken(
        text.text,
        heard,
        pauseMs: pause,
        punctuate: _punctuate,
      );
    }
    final before = _spoken;
    _spoken = heard;
    if (!settings.voiceToSend) {
      say(t('tListening'), ToastKind.busy, 0);
      return;
    }
    final problem = textProblem(heard);
    if (problem != null) {
      stopDictation(discard: true);
      say(problem, ToastKind.error);
      return;
    }
    // With Enter on, every phrase is a line of its own
    _phrases.add(
      joinSpoken(
        settings.textEnter ? '' : before,
        heard,
        pauseMs: pause,
        punctuate: _punctuate,
      ),
    );
    _typePhrases();
  }

  /// Types the phrases in order while the phone keeps listening.
  Future<void> _typePhrases() async {
    if (_typingPhrases) return;
    _typingPhrases = true;
    while (_phrases.isNotEmpty) {
      final next = _phrases.removeAt(0);
      if (!await send(spoken: next)) {
        if (dictating) stopDictation(discard: true);
        break;
      }
    }
    _typingPhrases = false;
    notifyListeners();
  }
  // --- Snippets ---

  void saveSnippet(String name) {
    change((s) => s.snippets.insert(0, Snippet(name, text.text.trim())));
    say(t('tSaved', name), ToastKind.ok);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _native.setMethodCallHandler(null);
    _fields.setMethodCallHandler(null);
    for (final timer in [_toastTimer, _watchdog, _pillTimer, _idleTimer]) {
      timer?.cancel();
    }
    text.dispose();
    super.dispose();
  }
}
