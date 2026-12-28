import 'dart:convert';
import 'dart:typed_data';

import 'models.dart';

// See docs/protocol.md.
const serviceUuid = '0a16b35b-a04d-4e0a-a3ea-7ae6abc6a4f2';
const commandUuid = '06d459b9-b3cc-4b82-ad83-51a1f1f38d4e';
const statusUuid = '37a8f491-9ea5-444f-b806-ec489e4cedc7';

const maxPayload = 8192;
const _version = 1;

int crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// Builds the payload. Fields the mode doesn't use are left out, so a password
/// that won't be typed never leaves the phone.
Uint8List buildPayload(
  SendOptions o, {
  String login = '',
  String password = '',
  String text = '',
}) {
  final out = BytesBuilder();
  void u16(int v) {
    if (v < 0 || v > 0xFFFF) throw RangeError.range(v, 0, 0xFFFF);
    out.add([v & 0xFF, v >> 8]);
  }

  void field(String s) {
    final bytes = utf8.encode(s);
    u16(bytes.length);
    out.add(bytes);
  }

  final flags =
      (o.useLogin ? 1 : 0) |
      (o.usePassword ? 2 : 0) |
      (o.pressEnter ? 4 : 0) |
      (o.shiftEnterNewlines ? 8 : 0) |
      (o.enterAsSeparator ? 16 : 0);
  out.add([_version, o.mode.index, flags, o.keymap.osId, o.keymap.layoutId]);
  u16(o.keyDelayMs);
  u16(o.tabDelayMs);
  u16(o.stepDelayMs);
  field(o.sendsLogin ? login : '');
  field(o.sendsPassword ? password : '');
  field(o.mode == SendMode.text ? text : '');
  if (out.length > maxPayload) throw const PayloadTooLong();
  return out.toBytes();
}

class PayloadTooLong implements Exception {
  const PayloadTooLong();
}

/// Splits a payload into BEGIN + DATA commands of at most [maxWrite] bytes.
List<Uint8List> buildCommands(Uint8List payload, int id, int maxWrite) {
  const beginSize = 8, dataHeader = 4;
  if (maxWrite < beginSize) throw ArgumentError.value(maxWrite, 'maxWrite');
  final begin = ByteData(beginSize)
    ..setUint8(0, 0x01)
    ..setUint8(1, id & 0xFF)
    ..setUint16(2, payload.length, Endian.little)
    ..setUint32(4, crc32(payload), Endian.little);
  final commands = [begin.buffer.asUint8List()];
  final step = maxWrite - dataHeader;
  for (var at = 0; at < payload.length; at += step) {
    final end = at + step < payload.length ? at + step : payload.length;
    commands.add(
      Uint8List.fromList([
        0x02,
        id & 0xFF,
        at & 0xFF,
        at >> 8,
        ...payload.sublist(at, end),
      ]),
    );
  }
  return commands;
}

final abortCommand = Uint8List.fromList([0x03]);
final layoutTestCommand = Uint8List.fromList([0x05]);
Uint8List setLanguageCommand(int lang) => Uint8List.fromList([0x04, lang]);

sealed class DongleStatus {
  const DongleStatus();

  /// Returns null for anything unknown or damaged.
  static DongleStatus? parse(List<int> b) => switch (b) {
    [0x01] => const Ready(),
    [0x02, final p] when p <= 100 => Typing(p),
    [0x03] => const Done(),
    [0x04] => const Stopped(),
    [0x05, final code] => Failed(code),
    [0x06, final os, final caps] => HostInfo(
      os < HostOs.values.length ? HostOs.values[os] : null,
      switch (caps) {
        0 => false,
        1 => true,
        _ => null,
      },
    ),
    _ => null,
  };
}

class Ready extends DongleStatus {
  const Ready();
}

class Typing extends DongleStatus {
  const Typing(this.percent);
  final int percent;
}

class Done extends DongleStatus {
  const Done();
}

class Stopped extends DongleStatus {
  const Stopped();
}

class Failed extends DongleStatus {
  const Failed(this.code);
  final int code;
}

class HostInfo extends DongleStatus {
  const HostInfo(this.os, this.capsLock);
  final HostOs? os;
  final bool? capsLock;
}
