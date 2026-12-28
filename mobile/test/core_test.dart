import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lastfill/core/dictation.dart';
import 'package:lastfill/core/characters.dart';
import 'package:lastfill/core/layout_check.dart';
import 'package:lastfill/core/models.dart';
import 'package:lastfill/core/protocol.dart';

bool contains(Uint8List data, String s) =>
    latin1.decode(data).contains(latin1.decode(utf8.encode(s)));

Keymap win(KeyLayout l) => Keymap(l, HostOs.windows);
final es = win(KeyLayout.es), us = win(KeyLayout.us);
final uk = win(KeyLayout.uk), dvorak = win(KeyLayout.dvorak);

void main() {
  group('characters', () {
    test('each layout accepts what it can type', () {
      expect(firstUntypeable('Año€1', es), isNull);
      expect(firstUntypeable('Año', us), 'ñ');
      expect(firstUntypeable('5£', uk), isNull);
      expect(firstUntypeable('5£', dvorak), '£');
      expect(firstUntypeable('ж', es), 'ж');
    });
    test('every ASCII character works on every layout', () {
      final ascii = String.fromCharCodes([for (var c = 32; c < 127; c++) c]);
      for (final l in KeyLayout.values) {
        expect(firstUntypeable(ascii, win(l)), isNull, reason: l.tag);
      }
    });
    test('line breaks and tabs only where allowed', () {
      expect(firstUntypeable('a\nb', es), '\n');
      expect(firstUntypeable('a\n\tb', es, allowLineBreaks: true), isNull);
    });
    test('emojis', () {
      expect(hasEmoji('hola 😀'), isTrue);
      expect(hasEmoji('hola 123 #*'), isFalse);
      expect(firstUntypeable('😀', es), '😀');
    });
    test('tidies dictated text', () {
      expect(tidyText('“a”—‘b’…\r\n'), '"a"-\'b\'...\n');
    });
  });

  group('payload', () {
    test('exact bytes', () {
      final p = buildPayload(
        const SendOptions(
          mode: SendMode.twoStep,
          keymap: Keymap(KeyLayout.es, HostOs.mac),
          stepDelayMs: 500,
        ),
        login: 'añ',
        password: 'b',
      );
      expect(p, [
        1, 1, 7, 2, 1, // version, mode, flags, os, layout
        12, 0, 100, 0, 0xF4, 1, // delays
        3, 0, 0x61, 0xC3, 0xB1, 1, 0, 0x62, 0, 0,
      ]);
    });
    test('unused secrets never leave the phone', () {
      for (final (o, login, pass, text) in [
        (const SendOptions(), true, true, false),
        (const SendOptions(mode: SendMode.twoStep), true, true, false),
        (
          const SendOptions(mode: SendMode.custom, usePassword: false),
          true,
          false,
          false,
        ),
        (
          const SendOptions(mode: SendMode.custom, useLogin: false),
          false,
          true,
          false,
        ),
        (const SendOptions(mode: SendMode.text), false, false, true),
      ]) {
        final p = buildPayload(
          o,
          login: 'LOGIN',
          password: 'SECRET',
          text: 'TEXT',
        );
        expect(contains(p, 'LOGIN'), login);
        expect(contains(p, 'SECRET'), pass);
        expect(contains(p, 'TEXT'), text);
      }
    });
    test('too long is refused', () {
      expect(
        () => buildPayload(
          const SendOptions(mode: SendMode.text),
          text: 'x' * maxPayload,
        ),
        throwsA(isA<PayloadTooLong>()),
      );
    });
    test('CRC-32 standard check value', () {
      expect(crc32(ascii.encode('123456789')), 0xCBF43926);
    });
    test('chunks rebuild the payload at any size', () {
      final p = buildPayload(
        const SendOptions(mode: SendMode.text),
        text: 'ñ' * 700,
      );
      for (final size in [20, 100, 244, 512]) {
        final c = buildCommands(p, 7, size);
        expect(c.first.sublist(0, 4), [1, 7, p.length & 0xFF, p.length >> 8]);
        final rebuilt = <int>[];
        for (final d in c.skip(1)) {
          expect(d.length, lessThanOrEqualTo(size));
          expect(d.sublist(0, 2), [2, 7]);
          expect(d[2] | d[3] << 8, rebuilt.length);
          rebuilt.addAll(d.sublist(4));
        }
        expect(rebuilt, p);
      }
    });
  });

  test('Mac keyboards use their own tables', () {
    const swapped = Keymap(KeyLayout.es, HostOs.mac, macSwapped: true);
    const old = Keymap(KeyLayout.es, HostOs.mac, macOldSpanish: true);
    expect((swapped.layoutId, swapped.osId), (1, 3));
    expect((old.layoutId, old.osId), (14, 2));
    const linux = Keymap(
      KeyLayout.es,
      HostOs.linux,
      macSwapped: true,
      macOldSpanish: true,
    );
    expect((linux.layoutId, linux.osId), (1, 1));
  });

  test('every line of the layout check is different', () {
    for (final os in HostOs.values) {
      final lines = [for (final (line, _) in layoutCheckOptions(os)) line];
      expect(lines.toSet().length, lines.length, reason: os.label);
      expect(lines.length, os == HostOs.mac ? 10 : 4);
    }
    // Seen on the user's real computer
    expect(
      layoutCheckOptions(HostOs.windows).first.$1,
      startsWith('qwerty !"·\$%&/()='),
    );
  });

  test('status messages', () {
    expect((DongleStatus.parse([2, 64])! as Typing).percent, 64);
    expect((DongleStatus.parse([5, 4])! as Failed).code, 4);
    final info = DongleStatus.parse([6, 2, 255])! as HostInfo;
    expect(info.os, HostOs.mac);
    expect(info.capsLock, isNull);
    for (final bad in [
      <int>[],
      [2],
      [2, 101],
      [9],
      [1, 0],
    ]) {
      expect(DongleStatus.parse(bad), isNull);
    }
  });

  test('pauses become commas and full stops', () {
    String join(String before, String phrase, int? ms, [bool on = true]) =>
        before + joinSpoken(before, phrase, pauseMs: ms, punctuate: on);
    expect(join('', 'ñu', null), 'Ñu');
    expect(join('Hola', 'qué tal', 1500), 'Hola, qué tal');
    expect(join('Hola', 'qué tal', 2500), 'Hola. Qué tal');
    expect(join('¿Qué tal?', 'bien', 1000), '¿Qué tal? Bien');
    expect(join('Hola,', 'bien', 9000), 'Hola, bien');
    expect(join('nota', 'uno', null), 'nota uno');
    expect(join('nota ', 'uno', 9000), 'nota uno');
    expect(join('a\n', 'uno', 100), 'a\nUno');
    expect(join('git', 'status', 9000, false), 'git status');
    expect(
      [closingStop('Fin'), closingStop('¿Fin?'), closingStop('')],
      ['.', '', ''],
    );
  });
}
