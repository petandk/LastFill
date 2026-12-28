import 'typeable.g.dart';

// Numbers here are part of the BLE protocol (docs/protocol.md). Do not reorder.

enum SendMode { classic, twoStep, custom, text }

enum HostOs {
  windows('Windows'),
  linux('Linux'),
  mac('Mac');

  const HostOs(this.label);
  final String label;
}

/// Layouts included in the first version.
enum KeyLayout {
  us(0, 'US', 'US'),
  es(1, 'ES', 'ES'),
  dvorak(2, 'DVORAK', 'DVK'),
  uk(3, 'UK', 'UK');

  const KeyLayout(this.id, this.code, this.tag);
  final int id;
  final String code;
  final String tag;
}

/// The exact key table the dongle uses: a layout on a system.
/// A Mac has two versions of each, because it swaps two keys (the one left of
/// the 1 and the one next to the left Shift) depending on the keyboard type it
/// assumes, and an older Spanish layout besides "Spanish - ISO".
class Keymap {
  const Keymap(
    this.layout,
    this.os, {
    this.macSwapped = false,
    this.macOldSpanish = false,
  });

  final KeyLayout layout;
  final HostOs os;
  final bool macSwapped;
  final bool macOldSpanish;

  int get osId => os == HostOs.mac && macSwapped ? 3 : os.index;
  int get layoutId =>
      os == HostOs.mac && layout == KeyLayout.es && macOldSpanish
      ? 14
      : layout.id;

  /// Characters it can type beyond plain ASCII.
  String get extra => typeableExtra[(layoutId, osId)]!;
}

class SendOptions {
  const SendOptions({
    this.mode = SendMode.classic,
    this.keymap = const Keymap(KeyLayout.es, HostOs.windows),
    this.useLogin = true,
    this.usePassword = true,
    this.pressEnter = true,
    this.shiftEnterNewlines = false,
    this.enterAsSeparator = false,
    this.keyDelayMs = 12,
    this.tabDelayMs = 100,
    this.stepDelayMs = 1800,
  });

  final SendMode mode;
  final Keymap keymap;

  /// Custom mode only. The other login modes always send both.
  final bool useLogin;
  final bool usePassword;

  /// Custom and Text modes: final Enter.
  final bool pressEnter;
  final bool shiftEnterNewlines;
  final bool enterAsSeparator;
  final int keyDelayMs;
  final int tabDelayMs;
  final int stepDelayMs;

  bool get sendsLogin =>
      mode != SendMode.text && (mode != SendMode.custom || useLogin);
  bool get sendsPassword =>
      mode != SendMode.text && (mode != SendMode.custom || usePassword);
}
