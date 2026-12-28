import 'package:material_ui/material_ui.dart';

import 'palette.dart';

const mono = 'monospace';

class AppCard extends StatelessWidget {
  const AppCard(this.p, {required this.children, super.key});
  final Palette p;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: p.surface,
      border: Border.all(color: p.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: children,
    ),
  );
}

class CardLabel extends StatelessWidget {
  const CardLabel(this.p, this.text, {super.key});
  final Palette p;
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      color: p.textDim,
    ),
  );
}

/// Anything tappable with a rounded border.
class Pressable extends StatelessWidget {
  const Pressable({
    required this.p,
    required this.child,
    required this.onTap,
    this.selected = false,
    this.color,
    this.borderColor,
    this.radius = 11,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    super.key,
  });
  final Palette p;
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? p.accentSoft : color ?? p.elevated,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: selected ? p.accent : borderColor ?? p.border),
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class SmallButton extends StatelessWidget {
  const SmallButton(
    this.p,
    this.label, {
    required this.onTap,
    this.icon,
    this.color,
    super.key,
  });
  final Palette p;
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.4 : 1,
    child: Pressable(
      p: p,
      onTap: onTap,
      radius: 9,
      borderColor: p.borderStrong,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (icon != null) Icon(icon, size: 15, color: color ?? p.accent),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color ?? p.accent,
            ),
          ),
        ],
      ),
    ),
  );
}

class CheckChip extends StatelessWidget {
  const CheckChip(
    this.p,
    this.label, {
    required this.on,
    required this.onTap,
    super.key,
  });
  final Palette p;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    p: p,
    selected: on,
    color: p.surface,
    onTap: onTap,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 7,
      children: [
        Icon(
          on ? Icons.check_box : Icons.check_box_outline_blank,
          size: 17,
          color: on ? p.accent : p.borderStrong,
        ),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: on ? p.text : p.textMuted,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The gradient Send button, red while it means Stop.
class MainButton extends StatelessWidget {
  const MainButton(
    this.p,
    this.label, {
    required this.onTap,
    this.icon,
    this.stop = false,
    super.key,
  });
  final Palette p;
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool stop;

  @override
  Widget build(BuildContext context) {
    final color = stop ? Colors.white : p.onAccent;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        color: Colors.transparent,
        child: Ink(
          height: 52,
          decoration: BoxDecoration(
            color: stop ? p.danger : null,
            gradient: stop
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [p.accent, p.accent2],
                  ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                if (icon != null) Icon(icon, size: 18, color: color),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LabeledSlider extends StatelessWidget {
  const LabeledSlider(
    this.p, {
    required this.label,
    required this.shown,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    super.key,
  });
  final Palette p;
  final String label;
  final String shown;
  final int value, min, max, step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: p.textMuted),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            shown,
            style: TextStyle(
              fontSize: 13,
              fontFamily: mono,
              fontWeight: FontWeight.w600,
              color: p.accent,
            ),
          ),
        ],
      ),
      SliderTheme(
        data: SliderThemeData(
          activeTrackColor: p.accent,
          inactiveTrackColor: p.borderStrong,
          thumbColor: p.accent,
          overlayColor: p.accentSoft,
          activeTickMarkColor: Colors.transparent,
          inactiveTickMarkColor: Colors.transparent,
        ),
        child: Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: (max - min) ~/ step,
          semanticFormatterCallback: (_) => shown,
          onChanged: (v) => onChanged(v.round()),
        ),
      ),
    ],
  );
}
