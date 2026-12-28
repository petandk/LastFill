import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_model.dart';
import 'palette.dart';

/// Login and password as native Android fields: LastPass ignores Flutter's own.
/// The drawing is in LoginFieldsView.kt; here only its colours, texts and size.
class LoginFields extends StatefulWidget {
  const LoginFields(this.model, this.palette, {super.key});
  final AppModel model;
  final Palette palette;

  @override
  State<LoginFields> createState() => _LoginFieldsState();
}

class _LoginFieldsState extends State<LoginFields> {
  static const _channel = MethodChannel('lastfill/login_fields');
  bool _created = false;
  Map<String, Object>? _sent;

  void _style() {
    if (!_created) return;
    final m = widget.model, p = widget.palette, o = m.settings.options;
    final style = <String, Object>{
      'colors': {
        'text': p.text.toARGB32(),
        'textMuted': p.textMuted.toARGB32(),
        'textDim': p.textDim.toARGB32(),
        'elevated': p.elevated.toARGB32(),
        'border': p.border.toARGB32(),
        'accent': p.accent.toARGB32(),
        'danger': p.danger.toARGB32(),
        'errorFill': Color.lerp(p.elevated, p.danger, 0.22)!.toARGB32(),
      },
      'allowed': m.settings.keymap.extra,
      'emojiError': m.t('emojiErr'),
      'characterError': m.t('charErr', '{0}', m.layoutName(m.settings.layout)),
      'login': m.t('login'),
      'loginHint': m.t('loginPh'),
      'password': m.t('password'),
      'useLogin': o.sendsLogin,
      'usePassword': o.sendsPassword,
    };
    if (_sent != null &&
        mapEquals(_sent!['colors'] as Map, style['colors'] as Map) &&
        style.keys.every((k) => k == 'colors' || _sent![k] == style[k])) {
      return;
    }
    _sent = style;
    _channel.invokeMethod('style', style);
  }

  @override
  Widget build(BuildContext context) {
    _style();
    final errors =
        (widget.model.loginBad ? 1 : 0) + (widget.model.passwordBad ? 1 : 0);
    return SizedBox(
      height: 2 * (22 + 48) + 12 + 18.0 * errors,
      child: AndroidView(
        viewType: 'lastfill/login_fields',
        onPlatformViewCreated: (_) {
          _created = true;
          _style();
        },
      ),
    );
  }
}
