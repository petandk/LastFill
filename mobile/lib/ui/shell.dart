import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_model.dart';
import 'home_view.dart';
import 'palette.dart';
import 'settings_view.dart';
import 'widgets.dart';

class LastFillApp extends StatelessWidget {
  const LastFillApp(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final p = Palette.byId(model.settings.theme);
      return MaterialApp(
        title: 'LastFill',
        debugShowCheckedModeBanner: false,
        // Copy / paste menus in the app's language
        locale: Locale(model.settings.lang),
        supportedLocales: const [Locale('es'), Locale('en'), Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          brightness: p.light ? Brightness.light : Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: p.accent,
            brightness: p.light ? Brightness.light : Brightness.dark,
            surface: p.surface,
          ),
          textSelectionTheme: TextSelectionThemeData(
            cursorColor: p.accent,
            selectionHandleColor: p.accent,
            selectionColor: p.accentSoft,
          ),
        ),
        home: Shell(model, p),
      );
    },
  );
}

class Shell extends StatefulWidget {
  const Shell(this.model, this.p, {super.key});
  final AppModel model;
  final Palette p;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  bool _settings = false;

  void _go(bool settings) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _settings = settings);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model, p = widget.p;
    return AnnotatedRegion(
      value: (p.light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
          .copyWith(statusBarColor: Colors.transparent),
      child: PopScope(
        canPop: !_settings,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _go(false);
        },
        child: Listener(
          onPointerDown: (_) => m.touched(),
          child: Scaffold(
            backgroundColor: p.bg,
            body: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.5, -0.65),
                  radius: 1.1,
                  colors: [p.ambient1, p.ambient1.withValues(alpha: 0)],
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.55, 0.65),
                    radius: 1.1,
                    colors: [p.ambient2, p.ambient2.withValues(alpha: 0)],
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    children: [
                      _Header(
                        m,
                        p,
                        onSettings: () => _go(!_settings),
                        onPair: () {
                          _go(false); // messages appear on Home
                          m.pair();
                        },
                      ),
                      // Home stays alive so the login fields keep their text
                      Expanded(
                        child: IndexedStack(
                          index: _settings ? 1 : 0,
                          sizing: StackFit.expand,
                          children: [
                            HomeView(m, p),
                            if (_settings)
                              SettingsView(m, p, onDone: () => _go(false))
                            else
                              const SizedBox.shrink(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _languages = {
  'es': ('🇪🇸', 'Español'),
  'en': ('🇬🇧', 'English'),
  'ru': ('🇷🇺', 'Русский'),
};

class _Header extends StatelessWidget {
  const _Header(
    this.m,
    this.p, {
    required this.onSettings,
    required this.onPair,
  });
  final AppModel m;
  final Palette p;
  final VoidCallback onSettings;
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (m.link) {
      _ when m.showError => ('bleError', p.danger),
      _ when m.pairing => ('blePairing', p.warning),
      _ when !m.paired => ('bleUnpaired', p.warning),
      Link.ready => ('bleLinked', p.success),
      Link.bluetoothOff => ('bleOff', p.danger),
      _ => ('bleSearching', p.warning),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.accent, p.accent2],
              ),
              boxShadow: [
                BoxShadow(
                  color: p.accentGlow,
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(Icons.lock_outline, size: 20, color: p.onAccent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LastFill',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      for (final MapEntry(key: lang, value: (flag, name))
                          in _languages.entries)
                        _flag(lang, flag, name),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Pressable(
            p: p,
            color: p.surface,
            radius: 99,
            borderColor: m.paired ? null : p.warning,
            onTap: m.paired || m.pairing ? null : onPair,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              spacing: 6,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                Text(
                  m.t(label),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Pressable(
            p: p,
            color: p.surface,
            onTap: onSettings,
            padding: const EdgeInsets.all(9),
            child: Icon(
              Icons.settings_outlined,
              key: const Key('settings'),
              size: 20,
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _flag(String lang, String flag, String name) {
    final selected = lang == m.settings.lang;
    return Semantics(
      label: name,
      button: true,
      selected: selected,
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('language-$lang'),
        behavior: HitTestBehavior.opaque,
        onTap: selected || m.sending ? null : () => m.setLanguage(lang),
        child: Padding(
          padding: const EdgeInsets.only(top: 4, right: 4, bottom: 4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: selected ? p.surface : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? p.accent : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Opacity(
              opacity: selected ? 1 : 0.45,
              child: Text(flag, style: const TextStyle(fontSize: 15)),
            ),
          ),
        ),
      ),
    );
  }
}
