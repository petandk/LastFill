import 'models.dart';
import 'typeable.g.dart';

/// The lines the layout check can produce on [os], with the keymap each means.
/// USB can't tell which layout a computer uses, so the user picks the line that
/// appeared. The lines come from the same tables the dongle uses.
List<(String, Keymap)> layoutCheckOptions(HostOs os) {
  const order = [KeyLayout.es, KeyLayout.us, KeyLayout.uk, KeyLayout.dvorak];
  final mac = os == HostOs.mac;
  final maps = [
    for (final layout in order)
      for (final swapped in mac ? [true, false] : [false])
        Keymap(layout, os, macSwapped: swapped),
    if (mac)
      for (final swapped in [true, false])
        Keymap(KeyLayout.es, os, macSwapped: swapped, macOldSpanish: true),
  ];
  return [for (final m in maps) (layoutCheckLines[(m.layoutId, m.osId)]!, m)];
}
