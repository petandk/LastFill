import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lastfill/app/app_model.dart';
import 'package:lastfill/app/settings.dart';
import 'package:lastfill/core/models.dart';
import 'package:lastfill/ui/shell.dart';
import 'package:lastfill/ui/strings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const native = MethodChannel('lastfill/native');
const fields = MethodChannel('lastfill/login_fields');

/// Plays the phone's native side and the dongle.
class Fake {
  Fake(this.tester);
  final WidgetTester tester;
  final calls = <String>[];
  final sent = <Uint8List>[];
  List<Object> pairAnswer = ['ok', 'AA:BB', 'LastFill-6E90'];
  String? voice = 'yes';
  bool microphone = true;
  bool writes = true;
  String login = '', password = '';
  Map<Object?, Object?> style = {};
  late AppModel model;

  Future<void> start({Settings? settings}) async {
    SharedPreferences.setMockInitialValues({
      if (settings != null) 'settings': settings.encode(),
    });
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      return switch (call.method) {
        'create' => 1,
        'resize' => {'width': 300.0, 'height': 150.0},
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(fields, (call) async {
      calls.add('fields.${call.method}');
      switch (call.method) {
        case 'style':
          style = call.arguments as Map;
        case 'read':
          return [login, password];
        case 'clear':
          login = password = '';
      }
      return null;
    });
    messenger.setMockMethodCallHandler(native, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'pair':
          return pairAnswer;
        case 'voiceCheck':
          return voice;
        case 'listen':
          return microphone;
        case 'send':
          // Copied: the app wipes its own bytes afterwards
          for (final c in (call.arguments as List).cast<Uint8List>()) {
            if (c.first != 4) sent.add(Uint8List.fromList(c));
          }
          return writes;
      }
      return null;
    });
    model = AppModel(await SharedPreferences.getInstance());
    addTearDown(model.dispose);
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LastFillApp(model));
    await tester.pump();
  }

  Future<void> event(MethodChannel channel, String method, Object args) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> link(String state) => event(native, 'state', [state, 244]);
  Future<void> status(List<int> bytes) =>
      event(native, 'status', Uint8List.fromList(bytes));

  Future<void> say(String kind, [String words = '']) =>
      event(native, 'voice', [kind, words]);

  Future<void> fill(String l, String p, {bool bad = false}) {
    login = l;
    password = p;
    return event(fields, 'changed', [l.length, p.length, false, bad]);
  }

  /// All DATA bytes sent to the dongle.
  String get typed => String.fromCharCodes([
    for (final c in sent)
      if (c.first == 2) ...c.skip(4),
  ]);

  Future<void> tap(String key) async {
    await tester.tap(find.text(translate(model.settings.lang, key)).first);
    await tester.pump();
  }
}

Settings pairedSettings() => Settings()
  ..dongleAddress = 'AA:BB'
  ..dongleName = 'LastFill-6E90';

void main() {
  testWidgets('sends, shows progress and wipes the fields', (tester) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    expect(f.calls, contains('connect'));
    await f.link('ready');
    await f.tap('send');
    expect(f.sent, isEmpty, reason: 'nothing to send yet');

    await f.fill('ana', 'S3creto');
    await f.tap('send');
    expect(f.typed, contains('ana'));
    expect(f.typed, contains('S3creto'));
    expect(find.text('Detener'), findsOneWidget);
    await f.status([2, 40]);
    expect(find.textContaining('40'), findsOneWidget);
    expect(f.calls, isNot(contains('fields.clear')));
    await f.status([3]);
    await tester.pump();
    expect(f.calls, contains('fields.clear'));
    expect(find.text(translate('es', 'tSent')), findsOneWidget);
    expect(find.text('Enviar'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('stop ignores a double tap, then keeps the fields', (
    tester,
  ) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    await f.link('ready');
    await f.fill('ana', 'x');
    await f.tap('send');
    await f.tap('stop');
    expect(f.calls, isNot(contains('abort')));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 650)),
    );
    await f.tap('stop');
    expect(f.calls, contains('abort'));
    await f.status([4]);
    await tester.pump();
    expect(find.text(translate('es', 'tStopped')), findsOneWidget);
    expect(f.calls, isNot(contains('fields.clear')));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('dongle errors, lost link and silence are explained', (
    tester,
  ) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    await f.link('ready');
    await f.fill('ana', 'x');
    await f.tap('send');
    await f.status([5, 5]);
    await tester.pump();
    expect(find.text(translate('es', 'err5')), findsOneWidget);
    await f.tap('send');
    await f.link('searching');
    await tester.pump();
    expect(find.text(translate('es', 'tLost')), findsOneWidget);
    await f.link('ready');
    await f.tap('send');
    await tester.pump(const Duration(seconds: 13));
    await tester.pump();
    expect(find.text(translate('es', 'tNoAnswer')), findsOneWidget);
    expect(f.calls, isNot(contains('fields.clear')));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('without the dongle nothing is read or sent', (tester) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    await f.link('searching');
    await f.fill('ana', 'x');
    await f.tap('send');
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.text(translate('es', 'tNotFound')), findsOneWidget);
    expect(f.sent, isEmpty);
    expect(f.calls, isNot(contains('fields.read')));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('pairs first, and says when the button must be held', (
    tester,
  ) async {
    final f = Fake(tester)..pairAnswer = ['closed'];
    await f.start();
    expect(find.text('Sin vincular'), findsOneWidget);
    await f.fill('ana', 'x');
    await f.tap('send');
    await tester.pump();
    expect(find.text(translate('es', 'tHold')), findsOneWidget);
    expect(f.model.paired, isFalse);
    f.pairAnswer = ['ok', 'AA:BB', 'LastFill-6E90'];
    await f.tap('send');
    await tester.pump();
    await f.link('ready');
    await tester.pump();
    expect(f.model.settings.dongleName, 'LastFill-6E90');
    expect(f.typed, contains('ana'));
    await f.status([3]);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('tapping "Sin vincular" starts pairing, also from Settings', (
    tester,
  ) async {
    final f = Fake(tester);
    await f.start();
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pump();
    await f.tap('bleUnpaired');
    await tester.pump();
    expect(f.calls.where((c) => c == 'pair').length, 1);
    expect(f.model.paired, isTrue);
    expect(find.byKey(const Key('send')), findsOneWidget);
    await f.link('ready');
    await f.tap('bleLinked'); // once paired it does nothing
    expect(f.calls.where((c) => c == 'pair').length, 1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('credentials disappear when unused', (tester) async {
    final f = Fake(tester);
    final s = pairedSettings()..autoClear = 30;
    await f.start(settings: s);
    await f.fill('ana', 'x');
    f.model.pretendIdle(const Duration(seconds: 25));
    await tester.pump(const Duration(seconds: 1));
    expect(f.calls, isNot(contains('fields.clear')));
    f.model.pretendIdle(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    expect(f.calls, contains('fields.clear'));
    expect(find.text(translate('es', 'tAutoCleared')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('text mode: errors, tidying and snippets', (tester) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    await f.link('ready');
    await f.tap('text');
    await tester.enterText(find.byKey(const Key('text')), 'hola 😀');
    await tester.pump();
    expect(find.text(translate('es', 'emojiErr')), findsOneWidget);
    await f.tap('send');
    expect(f.sent, isEmpty);
    await tester.enterText(find.byKey(const Key('text')), '“sí” ж');
    await tester.pump();
    expect(find.textContaining('«ж»'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('text')), '“ls”\npwd');
    await tester.pump();
    expect(find.text(translate('es', 'shiftEnter')), findsOneWidget);
    await f.tap('save');
    await tester.enterText(find.byKey(const Key('snippetName')), '🚀 Lista');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('🚀 Lista'), findsOneWidget);
    expect(f.model.settings.snippets.single.text, '“ls”\npwd');
    await f.tap('send');
    expect(f.typed, contains('"ls"\npwd'));
    await f.status([3]);
    await tester.pump();
    expect(f.model.text.text, isEmpty);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the dongle guess picks the computer; a tap overrides it', (
    tester,
  ) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    await f.link('ready');
    await f.status([6, 1, 0]);
    expect(f.model.settings.os, HostOs.linux);
    expect(find.text('US QWERTY'), findsOneWidget);
    await tester.tap(find.text('Mac'));
    await tester.pump();
    await f.status([6, 1, 1]); // only Caps Lock changed
    expect(f.model.settings.os, HostOs.mac);
    expect(f.style['allowed'], contains('ñ'));
  });

  Settings voiceSettings({bool toText = false, bool toSend = false}) =>
      pairedSettings()
        ..mode = SendMode.text
        ..voiceToText = toText
        ..voiceToSend = toSend;

  testWidgets('types each phrase while it keeps listening', (tester) async {
    final f = Fake(tester);
    await f.start(settings: voiceSettings(toSend: true));
    await f.link('ready');
    await f.tap('voice');
    await f.say('partial', 'ho');
    expect(find.textContaining('ho'), findsWidgets);
    expect(f.sent, isEmpty, reason: 'a guess is never typed');
    await f.say('phrase', 'hola');
    expect(f.typed, endsWith('Hola'));
    await f.say('pause', '1500');
    await f.say('phrase', 'mundo'); // said while the first is being typed
    expect(f.typed, isNot(contains('mundo')));
    expect(f.model.listening, isTrue);
    await f.status([3]);
    await tester.pump();
    expect(f.typed, endsWith(', mundo'));
    await f.status([3]);
    await tester.pump();
    expect(f.model.listening, isTrue);
    expect(f.model.text.text, isEmpty);

    await f.tap('stop');
    expect(f.calls, contains('stopListening'));
    await f.say('pause', '4000');
    await f.say('phrase', 'fin'); // the last words still count
    await f.say('end');
    await f.status([3]);
    await tester.pump();
    expect(f.typed, endsWith('.'));
    await f.status([3]);
    await tester.pump();
    expect(f.model.dictating, isFalse);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('dictating into the box adds phrases', (tester) async {
    final f = Fake(tester);
    await f.start(settings: voiceSettings(toText: true));
    await f.tap('voice');
    await f.say('phrase', 'hola');
    await f.say('phrase', 'mundo');
    expect(f.model.text.text, 'Hola, mundo');
    expect(f.sent, isEmpty);
    await f.say('end');
    expect(f.model.listening, isFalse);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a problem stops the dictation and drops the rest', (
    tester,
  ) async {
    final f = Fake(tester);
    await f.start(settings: voiceSettings(toSend: true));
    await f.link('ready');
    await f.tap('voice');
    await f.say('phrase', 'uno');
    await f.say('phrase', 'dos');
    await f.status([5, 7]);
    await tester.pump();
    expect(f.model.dictating, isFalse);
    expect(f.typed, isNot(contains('dos')));
    expect(find.text(translate('es', 'err7')), findsOneWidget);
    await f.say('phrase', 'tres');
    expect(f.typed, isNot(contains('tres')));
    await tester.pump(const Duration(seconds: 6));

    f.microphone = false;
    await f.tap('voice');
    await tester.pump();
    expect(find.text(translate('es', 'tNoMic')), findsOneWidget);
    expect(f.model.listening, isFalse);
    await tester.pump(const Duration(seconds: 6));
  });
  testWidgets('no on-device voice disables the button', (tester) async {
    final f = Fake(tester)..voice = 'no';
    await f.start(settings: pairedSettings()..mode = SendMode.text);
    await f.tap('voice');
    expect(f.calls, isNot(contains('listen')));
  });

  testWidgets('layout check stores the chosen layout', (tester) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings());
    await f.link('ready');
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.ensureVisible(find.text(translate('es', 'kbBtn')));
    await f.tap('kbBtn');
    await tester.pump(const Duration(milliseconds: 300));
    await f.tap('kbType');
    expect(f.sent.single, [5]);
    await f.status([3]);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining('qwerty !"£'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(f.model.settings.layout, KeyLayout.uk);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the flag and the copy menu follow the app language', (
    tester,
  ) async {
    final f = Fake(tester);
    await f.start(settings: pairedSettings()..mode = SendMode.text);
    f.model.text.text = 'hola';
    await tester.pump();
    for (final (lang, copy, flag) in [
      ('es', 'Copiar', '🇪🇸'),
      ('en', 'Copy', '🇬🇧'),
      ('ru', 'Копировать', '🇷🇺'),
    ]) {
      for (final all in ['🇪🇸', '🇬🇧', '🇷🇺']) {
        expect(find.text(all), findsOneWidget);
      }
      await tester.tap(find.byKey(Key('language-$lang')));
      await tester.pumpAndSettle();
      expect(f.model.settings.lang, lang);
      final faded = find.ancestor(
        of: find.text(flag),
        matching: find.byType(Opacity),
      );
      expect(tester.widget<Opacity>(faded.first).opacity, 1, reason: flag);
      await tester.longPressAt(
        tester.getTopLeft(find.byKey(const Key('text'))) + const Offset(30, 20),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(copy), findsOneWidget, reason: lang);
      await tester.tapAt(const Offset(200, 5));
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(f.calls, contains('language'));
  });

  testWidgets('every language and theme fits, also with large text', (
    tester,
  ) async {
    for (final lang in ['es', 'en', 'ru']) {
      for (final mode in SendMode.values) {
        for (final scale in [1.0, 1.3]) {
          final f = Fake(tester);
          await f.start(
            settings: pairedSettings()
              ..lang = lang
              ..mode = mode
              ..theme = scale == 1 ? 'psycho' : 'aqua',
          );
          tester.view.physicalSize = const Size(936, 2000); // 360 dp wide
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pump();
          await tester.tap(find.byKey(const Key('settings')));
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull, reason: '$lang $mode $scale');
          await tester.pumpWidget(const SizedBox());
        }
      }
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}
