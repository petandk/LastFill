import 'package:material_ui/material_ui.dart';

import '../app/app_model.dart';
import '../app/settings.dart';
import '../core/models.dart';
import 'login_fields.dart';
import 'palette.dart';
import 'widgets.dart';

class HomeView extends StatefulWidget {
  const HomeView(this.model, this.p, {super.key});
  final AppModel model;
  final Palette p;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  bool _delayOpen = false;
  bool _naming = false;
  final _name = TextEditingController();

  AppModel get m => widget.model;
  Palette get p => widget.p;
  Settings get s => m.settings;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textMode = s.mode == SendMode.text;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _modes(),
                _flow(),
                if (s.mode == SendMode.twoStep && _delayOpen) _delaySlider(),
                // Kept alive in Text mode: the native fields hold the credentials
                Offstage(
                  offstage: textMode,
                  child: AppCard(
                    p,
                    children: [
                      CardLabel(p, m.t('creds')),
                      IgnorePointer(
                        ignoring: m.sending,
                        child: LoginFields(m, p),
                      ),
                    ],
                  ),
                ),
                if (textMode) _textCard(),
                _computers(),
                _quickRow(),
                _privacy(),
              ],
            ),
          ),
        ),
        _toast(),
        _actions(),
      ],
    );
  }

  Widget _segments<T>(
    List<(T, String)> items,
    T selected,
    void Function(T)? onTap, {
    T? marked,
  }) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: p.surface,
      border: Border.all(color: p.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      spacing: 3,
      children: [
        for (final (value, label) in items)
          Expanded(
            child: Semantics(
              button: true,
              selected: value == selected,
              child: Material(
                color: value == selected ? p.elevated : Colors.transparent,
                shape: RoundedRectangleBorder(
                  side: value == selected
                      ? BorderSide(color: p.borderStrong)
                      : BorderSide.none,
                  borderRadius: BorderRadius.circular(10),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap == null ? null : () => onTap(value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text.rich(
                      TextSpan(
                        text: label,
                        children: [
                          if (value == marked)
                            TextSpan(
                              text: ' auto',
                              style: TextStyle(fontSize: 10, color: p.accent),
                            ),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: value == selected ? p.text : p.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _modes() => _segments<SendMode>(
    [
      (SendMode.classic, m.t('classic')),
      (SendMode.twoStep, m.t('twostep')),
      (SendMode.custom, m.t('custom')),
      (SendMode.text, m.t('text')),
    ],
    s.mode,
    m.sending || m.dictating
        ? null
        : (mode) {
            _delayOpen = false;
            m.change((s) => s.mode = mode);
          },
  );

  String _seconds() {
    final text = (s.stepDelayMs / 1000).toStringAsFixed(2);
    return '${text.endsWith('0') ? text.substring(0, text.length - 1) : text} s';
  }

  Widget _flow() {
    final login = m.t('flowLogin'), pass = m.t('flowPass');
    final enter = m.t('flowEnter'), tab = m.t('flowTab');
    void toggle(void Function(Settings) f) => m.sending ? null : m.change(f);
    final (steps, hint) = switch (s.mode) {
      SendMode.classic => (
        [_step(login), _plain(tab), _step(pass), _step(enter)],
        null,
      ),
      SendMode.twoStep => (
        [
          _step(login),
          _step(enter),
          _step(
            _seconds(),
            switchable: true,
            onTap: () => setState(() => _delayOpen = !_delayOpen),
          ),
          _step(pass),
          _step(enter),
        ],
        _delayOpen ? null : 'hintDelay',
      ),
      SendMode.custom => (
        [
          _step(
            login,
            on: s.useLogin,
            onTap: () => toggle((s) => s.useLogin = !s.useLogin),
          ),
          if (s.useLogin && s.usePassword)
            _step(
              s.enterSeparator ? enter : tab,
              switchable: true,
              onTap: () => toggle((s) => s.enterSeparator = !s.enterSeparator),
            ),
          _step(
            pass,
            on: s.usePassword,
            onTap: () => toggle((s) => s.usePassword = !s.usePassword),
          ),
          _step(
            enter,
            on: s.customEnter,
            onTap: () => toggle((s) => s.customEnter = !s.customEnter),
          ),
        ],
        'hintCustom',
      ),
      SendMode.text => (
        [
          _step(m.t('flowText')),
          _step(
            enter,
            on: s.textEnter,
            onTap: () => toggle((s) => s.textEnter = !s.textEnter),
          ),
        ],
        'hintToggle',
      ),
    };
    return Column(
      spacing: 4,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            spacing: 5,
            children: [
              for (final (i, step) in steps.indexed) ...[
                if (i > 0)
                  Text('→', style: TextStyle(fontSize: 12, color: p.textDim)),
                step,
              ],
            ],
          ),
        ),
        if (hint != null)
          Text(
            m.t(hint),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: p.textDim),
          ),
      ],
    );
  }

  Widget _plain(String label) => Text(
    label,
    style: TextStyle(fontSize: 12, fontFamily: mono, color: p.textMuted),
  );

  Widget _step(
    String label, {
    bool on = true,
    bool switchable = false,
    VoidCallback? onTap,
  }) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: !on || switchable ? p.surface : p.accentSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: switchable
              ? p.borderStrong
              : onTap == null
              ? Colors.transparent
              : on
              ? p.accent.withValues(alpha: 0.35)
              : p.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontFamily: mono,
          fontWeight: FontWeight.w600,
          color: !on
              ? p.textDim
              : switchable
              ? p.text
              : p.accent,
          decoration: on ? null : TextDecoration.lineThrough,
        ),
      ),
    );
    if (onTap == null) return chip;
    return Semantics(
      button: true,
      toggled: switchable ? null : on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: chip,
        ),
      ),
    );
  }

  Widget _delaySlider() => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
    decoration: BoxDecoration(
      color: p.surface,
      border: Border.all(color: p.accent),
      borderRadius: BorderRadius.circular(12),
    ),
    child: LabeledSlider(
      p,
      label: m.t('twostepDelay'),
      shown: _seconds(),
      value: s.stepDelayMs,
      min: 150,
      max: 3000,
      step: 50,
      onChanged: (v) => m.change((s) => s.stepDelayMs = v),
    ),
  );

  Widget _textCard() {
    final problem = m.textProblem(m.text.text);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: problem != null ? p.danger : p.border,
        width: problem != null ? 2 : 1,
      ),
    );
    return AppCard(
      p,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            CardLabel(p, m.t('sendText')),
            Wrap(
              spacing: 6,
              children: [
                SmallButton(
                  p,
                  m.t(m.listening ? 'stop' : 'voice'),
                  icon: m.listening ? Icons.stop : Icons.mic_none,
                  color: m.listening ? p.danger : null,
                  onTap: m.listening
                      ? m.dictate
                      : m.voice == Voice.no || m.sending || m.dictating
                      ? null
                      : m.dictate,
                ),
                SmallButton(
                  p,
                  m.t('save'),
                  color: p.text,
                  onTap: () {
                    if (m.text.text.trim().isEmpty) {
                      m.say(m.t('tSaveEmpty'));
                    } else {
                      setState(() => _naming = true);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
        TextField(
          key: const Key('text'),
          controller: m.text,
          readOnly: m.sending,
          minLines: 3,
          maxLines: 8,
          style: TextStyle(fontSize: 13.5, fontFamily: mono, color: p.text),
          decoration: InputDecoration(
            hintText: m.t('textPh'),
            hintStyle: TextStyle(color: p.textDim),
            filled: true,
            fillColor: problem != null
                ? Color.lerp(p.elevated, p.danger, 0.22)
                : p.elevated,
            enabledBorder: border,
            focusedBorder: problem != null
                ? border
                : border.copyWith(borderSide: BorderSide(color: p.accent)),
            contentPadding: const EdgeInsets.all(12),
          ),
        ),
        if (problem != null)
          Text(
            problem,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.danger,
            ),
          ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: CheckChip(
                p,
                m.t('voiceToText'),
                on: s.voiceToText,
                onTap: () => m.change((s) => s.voiceToText = !s.voiceToText),
              ),
            ),
            Expanded(
              child: CheckChip(
                p,
                m.t('voiceDirect'),
                on: s.voiceToSend,
                onTap: () => m.change((s) => s.voiceToSend = !s.voiceToSend),
              ),
            ),
          ],
        ),
        if (m.text.text.contains('\n'))
          CheckChip(
            p,
            m.t('shiftEnter'),
            on: s.shiftEnter,
            onTap: () => m.change((s) => s.shiftEnter = !s.shiftEnter),
          ),
        Text(
          '${m.text.text.characters.length} ${m.t('chars')}',
          style: TextStyle(fontSize: 11.5, color: p.textDim),
        ),
        if (_naming) _namePrompt(),
        Divider(height: 1, color: p.border),
        Row(
          children: [
            Expanded(child: CardLabel(p, m.t('savedTitle'))),
            Text(
              m.t('noPass'),
              style: TextStyle(fontSize: 11, color: p.warning),
            ),
          ],
        ),
        if (s.snippets.isEmpty)
          Text(
            m.t('noSnips'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: p.textDim),
          ),
        for (final item in s.snippets) _snippet(item),
      ],
    );
  }

  void _saveName() {
    final name = _name.text.trim();
    if (name.isEmpty || m.text.text.trim().isEmpty) return;
    m.saveSnippet(name);
    _closeName();
  }

  void _closeName() {
    _name.clear();
    setState(() => _naming = false);
  }

  Widget _namePrompt() => Row(
    spacing: 4,
    children: [
      Expanded(
        child: TextField(
          key: const Key('snippetName'),
          controller: _name,
          autofocus: true,
          maxLength: 32,
          onSubmitted: (_) => _saveName(),
          style: TextStyle(fontSize: 13, color: p.text),
          decoration: InputDecoration(
            isDense: true,
            counterText: '',
            hintText: m.t('snipPh'),
            hintStyle: TextStyle(color: p.textDim),
          ),
        ),
      ),
      SmallButton(p, m.t('save'), onTap: _saveName),
      IconButton(
        onPressed: _closeName,
        icon: Icon(Icons.close, size: 18, color: p.textDim),
      ),
    ],
  );

  Widget _snippet(Snippet item) => Pressable(
    p: p,
    color: p.bg,
    onTap: m.sending ? null : () => m.text.text = item.text,
    padding: const EdgeInsets.only(left: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              Text(
                item.text.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: mono,
                  color: p.textDim,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => m.change((s) => s.snippets.remove(item)),
          icon: Icon(Icons.close, size: 17, color: p.textDim),
        ),
      ],
    ),
  );

  Widget _computers() => _segments<HostOs>(
    [for (final os in HostOs.values) (os, os.label)],
    s.os,
    m.sending ? null : m.setOs,
    marked: m.detectedOs,
  );

  Widget _quick(String title, String value, String tag, VoidCallback onTap) =>
      Expanded(
        child: Pressable(
          p: p,
          color: p.surface,
          radius: 13,
          onTap: m.sending ? null : onTap,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: p.textDim,
                      ),
                    ),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tag,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: mono,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _quickRow() => Row(
    spacing: 10,
    children: [
      _quick(
        m.t('layout'),
        m.layoutName(s.layout),
        s.layout.tag,
        m.cycleLayout,
      ),
      _quick(
        m.t('speed'),
        s.customSpeedMs != null
            ? m.t('speedCustom')
            : m.t('speedNames${s.speed}'),
        '${s.keyDelayMs}ms',
        () => m.change((s) {
          if (s.customSpeedMs == null) s.speed = (s.speed + 1) % speeds.length;
          s.customSpeedMs = null;
        }),
      ),
    ],
  );

  Widget _privacy() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 6,
    children: [
      Icon(Icons.verified_user_outlined, size: 14, color: p.success),
      Flexible(
        child: Text(
          m.t('privacy'),
          style: TextStyle(fontSize: 11.5, color: p.textDim),
        ),
      ),
    ],
  );

  Widget _toast() {
    final color = switch (m.toastKind) {
      ToastKind.ok => p.success,
      ToastKind.busy => p.accent,
      ToastKind.error => p.danger,
    };
    return AnimatedSize(
      duration: const Duration(milliseconds: 160),
      child: m.toast == null
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Color.alphaBlend(color.withValues(alpha: 0.13), p.bg),
                border: Border.all(color: color.withValues(alpha: 0.4)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  m.toast!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _actions() => Container(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: p.border)),
    ),
    child: Row(
      spacing: 10,
      children: [
        Expanded(
          flex: 100,
          child: Opacity(
            opacity: m.sending ? 0.45 : 1,
            child: Pressable(
              p: p,
              color: p.dangerSoft,
              borderColor: p.danger.withValues(alpha: 0.35),
              radius: 14,
              onTap: m.sending ? null : m.clear,
              padding: EdgeInsets.zero,
              child: SizedBox(
                height: 50,
                child: Center(
                  child: Text(
                    m.t('clear'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.danger,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          flex: 165,
          child: MainButton(
            p,
            m.t(m.sending ? 'stop' : 'send'),
            key: const Key('send'),
            icon: m.sending ? Icons.stop : Icons.send,
            stop: m.sending,
            onTap: m.sending
                ? m.stop
                : m.canSend && !m.pairing && !m.dictating
                ? m.send
                : null,
          ),
        ),
      ],
    ),
  );
}
