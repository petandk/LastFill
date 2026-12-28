"""Builds the key tables from official keyboard data (never edit the outputs by hand).

Sources, in tools/keyboards/:
  win_*.xml, mac_*.xml  Unicode CLDR 42 keyboard data
  xkb_*                 xkeyboard-config 2.41 (Linux)
Outputs:
  firmware/src/keymaps_data.inc          what the dongle presses for each character
  mobile/lib/core/typeable.g.dart        which characters the app may accept

Usage: python gen_keymaps.py
"""
import html
import re
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent
DATA = HERE / 'keyboards'
FIRMWARE = HERE.parent
APP = FIRMWARE.parent / 'mobile'

SHIFT, ALTGR = 1, 2
SPACE = 0x2C

# Physical key (ISO 9995 position) -> USB HID usage
HID = {'E00': 0x35, 'E10': 0x27, 'E11': 0x2D, 'E12': 0x2E, 'D11': 0x2F, 'D12': 0x30, 'D13': 0x31,
       'C10': 0x33, 'C11': 0x34, 'C12': 0x31, 'B00': 0x64, 'B08': 0x36, 'B09': 0x37, 'B10': 0x38, 'A03': SPACE}
HID.update({f'E{n:02}': 0x1D + n for n in range(1, 10)})
for row, letters in (('D', 'QWERTYUIOP'), ('C', 'ASDFGHJKL'), ('B', 'ZXCVBNM')):
    HID.update({f'{row}{i:02}': 0x04 + ord(c) - 65 for i, c in enumerate(letters, 1)})

XKB_POS = {'TLDE': 'E00', 'BKSL': 'C12', 'LSGT': 'B00', 'SPCE': 'A03'}
for prefix, row in (('AE', 'E'), ('AD', 'D'), ('AC', 'C'), ('AB', 'B')):
    XKB_POS.update({f'{prefix}{n:02}': f'{row}{n:02}' for n in range(1, 13)})

KEYSYMS = {
    'space': ' ', 'exclam': '!', 'quotedbl': '"', 'numbersign': '#', 'dollar': '$', 'percent': '%', 'ampersand': '&',
    'apostrophe': "'", 'quoteright': "'", 'parenleft': '(', 'parenright': ')', 'asterisk': '*', 'plus': '+',
    'comma': ',', 'minus': '-', 'period': '.', 'slash': '/', 'colon': ':', 'semicolon': ';', 'less': '<',
    'equal': '=', 'greater': '>', 'question': '?', 'at': '@', 'bracketleft': '[', 'backslash': '\\',
    'bracketright': ']', 'asciicircum': '^', 'underscore': '_', 'grave': '`', 'quoteleft': '`', 'braceleft': '{',
    'bar': '|', 'braceright': '}', 'asciitilde': '~', 'exclamdown': '¡', 'cent': '¢', 'sterling': '£',
    'section': '§', 'copyright': '©', 'ordfeminine': 'ª', 'guillemotleft': '«', 'guillemotright': '»',
    'guillemetleft': '«', 'guillemetright': '»', 'notsign': '¬', 'registered': '®', 'degree': '°',
    'plusminus': '±', 'periodcentered': '·', 'masculine': 'º', 'questiondown': '¿', 'EuroSign': '€',
    'ntilde': 'ñ', 'Ntilde': 'Ñ', 'ccedilla': 'ç', 'Ccedilla': 'Ç', 'ssharp': 'ß', 'mu': 'µ', 'ae': 'æ', 'AE': 'Æ',
    'aacute': 'á', 'Aacute': 'Á', 'eacute': 'é', 'Eacute': 'É', 'iacute': 'í', 'Iacute': 'Í', 'oacute': 'ó',
    'Oacute': 'Ó', 'uacute': 'ú', 'Uacute': 'Ú',
}
# What each Linux dead key gives with a letter (and with space)
ACCENTS = {
    'dead_acute': dict(zip('aeiouyAEIOUY', 'áéíóúýÁÉÍÓÚÝ')),
    'dead_grave': {**dict(zip('aeiouAEIOU', 'àèìòùÀÈÌÒÙ')), ' ': '`'},
    'dead_circumflex': {**dict(zip('aeiouAEIOU', 'âêîôûÂÊÎÔÛ')), ' ': '^'},
    'dead_diaeresis': dict(zip('aeiouyAEIOU', 'äëïöüÿÄËÏÖÜ')),
    'dead_tilde': {**dict(zip('anoANO', 'ãñõÃÑÕ')), ' ': '~'},
}


def usable(ch):
    return len(ch) == 1 and ord(ch) >= 0x20 and ord(ch) not in (0x7F, 0xA0) and not 0x300 <= ord(ch) < 0x370


class Table:
    """character -> list of (hid key, modifiers); fewer presses and simpler modifiers win."""

    def __init__(self):
        self.keys = {}

    def add(self, ch, strokes):
        if usable(ch) and self.cost(strokes) < self.cost(self.keys.get(ch)):
            self.keys[ch] = strokes

    @staticmethod
    def cost(strokes):
        return (99,) if strokes is None else (len(strokes), sum(m for _, m in strokes), strokes[0][0])


def unescape(s):
    s = html.unescape(s)
    return re.sub(r'\\u\{([0-9A-Fa-f]+)\}', lambda m: chr(int(m[1], 16)), s)


def level(modifiers):
    """CLDR modifier text -> our modifier bits, or None if we can't use that level."""
    if not modifiers:
        return 0
    for alternative in modifiers.split():
        required = {p for p in alternative.split('+') if not p.endswith('?')}
        if required == {'shift'}:
            return SHIFT
        if required in ({'opt'}, {'altR'}, {'optR'}):
            return ALTGR
        if required in ({'opt', 'shift'}, {'altR', 'shift'}):
            return ALTGR | SHIFT
    return None


def cldr(name, swap_iso_keys=False):
    root = ET.parse(DATA / name).getroot()
    direct, table = {}, Table()
    dead_starts = {}
    for transforms in root.iter('transforms'):
        if transforms.get('type') == 'simple':
            for t in transforms.iter('transform'):
                source, target = unescape(t.get('from')), unescape(t.get('to'))
                if len(source) == 2:
                    dead_starts.setdefault(source[0], {})[source[1]] = target
    for key_map in root.iter('keyMap'):
        mods = level(key_map.get('modifiers'))
        if mods is None:
            continue
        for m in key_map.iter('map'):
            position, ch = m.get('iso'), unescape(m.get('to'))
            if position not in HID or len(ch) != 1:
                continue
            # macOS swaps these two keys depending on the keyboard type it assumes
            if swap_iso_keys:
                position = {'E00': 'B00', 'B00': 'E00'}.get(position, position)
            is_dead = ch in dead_starts and m.get('transform') != 'no'
            direct.setdefault((ch, is_dead), []).append((HID[position], mods))
    for (ch, is_dead), strokes in direct.items():
        if not is_dead:
            for s in strokes:
                table.add(ch, [s])
    for (ch, is_dead), strokes in direct.items():
        if is_dead:
            for second, result in dead_starts[ch].items():
                for s in strokes:
                    for s2 in direct.get((second, False), []):
                        table.add(result, [s, s2])
    return table


def xkb_symbols(file, variant, seen=None):
    """Follows includes; later definitions win, as in xkb."""
    text = re.sub(r'//[^\n]*', '', (DATA / f'xkb_{file}').read_text(encoding='utf-8'))
    match = re.search(r'((?:\w+\s+)*)xkb_symbols\s+"%s"\s*\{' % re.escape(variant), text)
    assert match, (file, variant)
    depth, end = 1, match.end()
    while depth:
        depth += {'{': 1, '}': -1}.get(text[end], 0)
        end += 1
    body, keys = text[match.end():end - 1], {}
    for part in re.finditer(r'include\s+"([^"]+)"|key\s*<(\w+)>\s*\{(.*?)\}\s*;', body, re.S):
        if part[1]:
            for item in part[1].split('+'):
                m = re.match(r'(\w+)(?:\((\w+)\))?', item)
                if (DATA / f'xkb_{m[1]}').exists():
                    keys.update(xkb_symbols(m[1], m[2] or 'basic'))
        elif part[2] in XKB_POS:
            symbols = re.search(r'\[([^\]]*)\]', part[3])
            if symbols:
                new = [s.strip() for s in symbols[1].split(',')]
                old = keys.get(part[2], [])
                merged = [n if n != 'NoSymbol' else (old[i] if i < len(old) else n) for i, n in enumerate(new)]
                keys[part[2]] = merged + old[len(new):]
    return keys


def keysym(name):
    if len(name) == 1:
        return name
    if re.fullmatch(r'U[0-9A-Fa-f]{4,6}', name):
        return chr(int(name[1:], 16))
    return KEYSYMS.get(name)


def linux(file, variant, has_altgr):
    keys, table, direct, dead = xkb_symbols(file, variant), Table(), {}, {}
    keys.setdefault('SPCE', ['space', 'space'])
    keys.setdefault('LSGT', ['less', 'greater'])  # comes from xkb's "pc" file, included by every layout
    for position, symbols in keys.items():
        for mods, name in zip((0, SHIFT, ALTGR, ALTGR | SHIFT), symbols):
            if mods & ALTGR and not has_altgr:
                break
            stroke = (HID[XKB_POS[position]], mods)
            if name in ACCENTS:
                dead.setdefault(name, stroke)
            elif keysym(name):
                table.add(keysym(name), [stroke])
                direct.setdefault(keysym(name), stroke)
    for name, stroke in dead.items():
        for letter, result in ACCENTS[name].items():
            if letter in table.keys and len(table.keys[letter]) == 1:
                table.add(result, [stroke, table.keys[letter][0]])
    return table


# Protocol ids (docs/protocol.md)
WIN, LINUX, MAC, MAC_SWAPPED = range(4)
TABLES = {}
for layout_id, name, xkb in ((0, 'us', ('us', 'basic', False)), (1, 'es', ('es', 'basic', True)),
                             (2, 'dvorak', ('us', 'dvorak', False)), (3, 'uk', ('gb', 'basic', True))):
    TABLES[layout_id, WIN] = cldr(f'win_{name}.xml')
    TABLES[layout_id, LINUX] = linux(*xkb)
    mac = 'mac_es_iso.xml' if name == 'es' else f'mac_{name}.xml'
    # The Mac files name the two keys as an unidentified (ANSI) keyboard sees them.
    TABLES[layout_id, MAC] = cldr(mac, swap_iso_keys=True)
    TABLES[layout_id, MAC_SWAPPED] = cldr(mac)
TABLES[14, MAC] = cldr('mac_es.xml', swap_iso_keys=True)
TABLES[14, MAC_SWAPPED] = cldr('mac_es.xml')

ASCII = [chr(c) for c in range(0x20, 0x7F)]
SPANISH = 'áéíóúüñÁÉÍÓÚÜÑ¿¡ºª€çÇ·'


# The keys the dongle presses in the layout check (LAYOUT_TEST in docs/protocol.md)
TEST_LINE = [(k, 0) for k in (0x14, 0x1A, 0x08, 0x15, 0x17, 0x1C, SPACE)] + \
            [(k, SHIFT) for k in range(0x1E, 0x28)] + [(0x35, 0)]


def test_line(table):
    shown = {strokes[0]: ch for ch, strokes in table.keys.items() if len(strokes) == 1}
    return ''.join(shown[k] for k in TEST_LINE)


def main():
    inc, dart, checks = [], [], []
    for (layout, os), table in sorted(TABLES.items()):
        missing = [c for c in ASCII if c not in table.keys]
        assert not missing, (layout, os, missing)
        if layout in (1, 14):
            missing = [c for c in SPANISH if c not in table.keys]
            print(f'layout {layout} os {os}: Spanish characters missing: {"".join(missing) or "none"}')
        rows = sorted(table.keys.items())
        inc.append(f'static constexpr KeyEntry kMap_{layout}_{os}[] = {{')
        for ch, strokes in rows:
            (k1, m1), (k2, m2) = (strokes + [(0, 0)])[:2]
            inc.append(f'  {{0x{ord(ch):04X}, 0x{k1:02X}, {m1}, 0x{k2:02X}, {m2}}},')
        inc.append('};')
        extra = ''.join(c for c, _ in rows if ord(c) > 0x7E)
        dart.append(f"  ({layout}, {os}): '{extra}',")
        line = test_line(table).replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$')
        checks.append(f"  ({layout}, {os}): '{line}',")
    inc.append('static constexpr KeyTable kTables[] = {')
    inc += [f'  {{{l}, {o}, kMap_{l}_{o}, sizeof(kMap_{l}_{o}) / sizeof(KeyEntry)}},' for l, o in sorted(TABLES)]
    inc.append('};')
    header = '// Generated by firmware/tools/gen_keymaps.py from official keyboard data. Do not edit.\n'
    (FIRMWARE / 'src' / 'keymaps_data.inc').write_text(header + '\n'.join(inc) + '\n', encoding='utf-8', newline='\n')
    (APP / 'lib' / 'core' / 'typeable.g.dart').write_text(
        header + '\n/// Characters beyond plain ASCII that each (layout id, os id) can type.\n'
        'const typeableExtra = <(int, int), String>{\n' + '\n'.join(dart) + '\n};\n'
        '\n/// What the layout check types with each (layout id, os id).\n'
        'const layoutCheckLines = <(int, int), String>{\n' + '\n'.join(checks) + '\n};\n', encoding='utf-8', newline='\n')
    print(f'{len(TABLES)} tables, {sum(len(t.keys) for t in TABLES.values())} entries')


if __name__ == '__main__':
    main()
