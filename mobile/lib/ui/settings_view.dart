import 'package:material_ui/material_ui.dart';

import '../app/app_model.dart';
import '../app/settings.dart';
import '../core/layout_check.dart';
import '../core/models.dart';
import 'palette.dart';
import 'widgets.dart';

class SettingsView extends StatefulWidget {
  const SettingsView(this.model, this.p, {required this.onDone, super.key});
  final AppModel model;
  final Palette p;
  final VoidCallback onDone;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  bool _catalog = false;

  AppModel get m => widget.model;
  Palette get p => widget.p;
  Settings get s => m.settings;

  Text _note(String key) => Text(
    m.t(key),
    style: TextStyle(fontSize: 12, height: 1.45, color: p.textDim),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _languages(),
              _themes(),
              _layouts(),
              _speed(),
              _privacy(),
              _dongle(),
            ],
          ),
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.border)),
        ),
        child: MainButton(p, m.t('done'), onTap: widget.onDone),
      ),
    ],
  );

  Widget _languages() => AppCard(
    p,
    children: [
      CardLabel(p, m.t('lang')),
      Row(
        spacing: 6,
        children: [
          for (final (id, name) in const [
            ('es', 'Español'),
            ('en', 'English'),
            ('ru', 'Русский'),
          ])
            Expanded(
              child: Pressable(
                p: p,
                selected: s.lang == id,
                onTap: () => m.setLanguage(id),
                child: _label(name, s.lang == id),
              ),
            ),
        ],
      ),
    ],
  );

  Widget _label(String text, bool selected) => Text(
    text,
    textAlign: TextAlign.center,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: selected ? p.text : p.textMuted,
    ),
  );

  Widget _themes() => AppCard(
    p,
    children: [
      CardLabel(p, m.t('theme')),
      for (var i = 0; i < palettes.length; i += 2)
        Row(
          spacing: 7,
          children: [
            for (final item in palettes.skip(i).take(2))
              Expanded(
                child: Pressable(
                  p: p,
                  selected: item.id == p.id,
                  onTap: () => m.change((s) => s.theme = item.id),
                  child: Row(
                    spacing: 8,
                    children: [
                      Container(
                        width: 17,
                        height: 17,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              item.light ? Colors.white : item.accent,
                              item.light ? item.accent : item.accent2,
                            ],
                          ),
                        ),
                      ),
                      Flexible(
                        child: _label(m.t('theme.${item.id}'), item.id == p.id),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
    ],
  );

  Widget _wide(String label, VoidCallback onTap) => Pressable(
    p: p,
    color: Colors.transparent,
    borderColor: p.borderStrong,
    onTap: onTap,
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: p.accent,
      ),
    ),
  );

  Widget _names(KeyLayout l) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(m.layoutName(l), style: TextStyle(fontSize: 14, color: p.text)),
      Text(
        m.t('layoutDesc.${l.code}'),
        style: TextStyle(fontSize: 11.5, color: p.textDim),
      ),
    ],
  );

  Widget _layouts() {
    final others = [
      for (final l in KeyLayout.values)
        if (!s.pinned.contains(l)) l,
    ];
    return AppCard(
      p,
      children: [
        CardLabel(p, '${m.t('layoutsCard')} · ${s.os.label}'),
        _note('layoutHint'),
        _wide(m.t('kbBtn'), _checkLayout),
        for (final l in s.pinned)
          Pressable(
            p: p,
            selected: l == s.layout,
            onTap: () => m.setLayout(l),
            padding: const EdgeInsets.only(left: 12, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: _names(l),
                  ),
                ),
                if (s.pinned.length > 1)
                  IconButton(
                    tooltip: m.t('unpin'),
                    onPressed: () => m.unpin(l),
                    icon: Icon(Icons.close, size: 17, color: p.textDim),
                  ),
                Icon(
                  l == s.layout
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 19,
                  color: l == s.layout ? p.accent : p.borderStrong,
                ),
              ],
            ),
          ),
        _wide(
          m.t(_catalog ? 'hideCatalog' : 'addLayout'),
          () => setState(() => _catalog = !_catalog),
        ),
        if (_catalog && others.isEmpty) _note('allLayoutsOn'),
        if (_catalog)
          for (final l in others)
            Row(
              children: [
                Expanded(child: _names(l)),
                SmallButton(p, m.t('addBtn'), onTap: () => m.pin(l)),
              ],
            ),
      ],
    );
  }

  Widget _speed() => AppCard(
    p,
    children: [
      CardLabel(p, m.t('speedCard')),
      LabeledSlider(
        p,
        label: m.t('keyDelay'),
        shown: '${s.keyDelayMs} ms',
        value: s.keyDelayMs,
        min: 1,
        max: 100,
        step: 1,
        onChanged: (v) => m.change((s) => s.customSpeedMs = v),
      ),
      LabeledSlider(
        p,
        label: m.t('tabDelay'),
        shown: '${s.tabDelayMs} ms',
        value: s.tabDelayMs,
        min: 20,
        max: 1000,
        step: 10,
        onChanged: (v) => m.change((s) => s.tabDelayMs = v),
      ),
      LabeledSlider(
        p,
        label: m.t('stepDelay'),
        shown: '${s.stepDelayMs} ms',
        value: s.stepDelayMs,
        min: 150,
        max: 3000,
        step: 50,
        onChanged: (v) => m.change((s) => s.stepDelayMs = v),
      ),
    ],
  );

  Widget _privacy() => AppCard(
    p,
    children: [
      CardLabel(p, m.t('privacyCard')),
      Row(
        children: [
          Expanded(
            child: Text(
              m.t('autoClear'),
              style: TextStyle(fontSize: 13, color: p.textMuted),
            ),
          ),
          SmallButton(
            p,
            s.autoClear == 0 ? m.t('off') : '${s.autoClear} s',
            onTap: () => m.change((s) {
              final next = autoClearChoices.indexOf(s.autoClear) + 1;
              s.autoClear = autoClearChoices[next % autoClearChoices.length];
            }),
          ),
        ],
      ),
      _note('voiceLocal'),
    ],
  );

  Widget _dongle() => AppCard(
    p,
    children: [
      CardLabel(p, m.t('pairedCard')),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.paired ? s.dongleName : m.t('noDongle'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                Text(
                  m.t(m.paired ? 'bondedMeta' : 'notPaired'),
                  style: TextStyle(
                    fontSize: 12,
                    color: m.paired ? p.success : p.warning,
                  ),
                ),
              ],
            ),
          ),
          SmallButton(
            p,
            m.t(m.paired ? 'forget' : 'pairBtn'),
            color: m.paired ? p.danger : null,
            onTap: m.sending || m.pairing
                ? null
                : m.paired
                ? m.forget
                : _pair,
          ),
        ],
      ),
      _note('repairHint'),
    ],
  );

  /// Messages appear on Home.
  void _pair() {
    widget.onDone();
    m.pair();
  }

  void _checkLayout() {
    if (!m.paired) {
      _pair();
      return;
    }
    if (m.sending) return;
    showDialog<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) =>
            _LayoutCheck(m, Palette.byId(s.theme), onChosen: widget.onDone),
      ),
    );
  }
}

class _LayoutCheck extends StatefulWidget {
  const _LayoutCheck(this.m, this.p, {required this.onChosen});
  final AppModel m;
  final Palette p;
  final VoidCallback onChosen;

  @override
  State<_LayoutCheck> createState() => _LayoutCheckState();
}

class _LayoutCheckState extends State<_LayoutCheck> {
  bool _typed = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.m, p = widget.p;
    return Dialog(
      backgroundColor: p.surface,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(
              '${m.t('kbTitle')} · ${m.settings.os.label}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
            Text(
              m.t(_typed ? 'kbAsk' : 'kbText'),
              style: TextStyle(fontSize: 13, height: 1.4, color: p.textMuted),
            ),
            MainButton(
              p,
              m.t('kbType'),
              onTap: m.sending
                  ? null
                  : () async {
                      if (await m.typeLayoutTest() && mounted) {
                        setState(() => _typed = true);
                      }
                    },
            ),
            if (m.toast != null && !_typed)
              Text(
                m.toast!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: p.accent),
              ),
            if (_typed)
              for (final (line, map) in layoutCheckOptions(m.settings.os))
                Pressable(
                  p: p,
                  onTap: () {
                    Navigator.pop(context);
                    m.useKeymap(map);
                    widget.onChosen();
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line,
                        style: TextStyle(
                          fontSize: 16,
                          fontFamily: mono,
                          color: p.text,
                        ),
                      ),
                      Text(
                        map.macOldSpanish
                            ? m.t('kbOld')
                            : m.layoutName(map.layout),
                        style: TextStyle(fontSize: 11, color: p.textDim),
                      ),
                    ],
                  ),
                ),
            if (_typed)
              Pressable(
                p: p,
                onTap: () => Navigator.pop(context),
                child: Text(
                  m.t('kbNone'),
                  style: TextStyle(fontSize: 13, color: p.textMuted),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: SmallButton(
                p,
                m.t('cancel'),
                color: p.text,
                onTap: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
