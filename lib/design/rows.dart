import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Settings/list rows with one consistent affordance per kind:
///   NavRow    → opens a screen: trailing value + chevron
///   ActionRow → does something now: leading action icon
///   ValueRow  → edits a value in place (picker/dialog): trailing value
///   SwitchRow → on/off, can be disabled with a reason
///   StepperRow → small exact counts (−  20  +)
///   SliderRow → continuous values, with min/max labels
/// Rows are plain (no plates); group them with [RowGroup].

/// Text so large that two things no longer fit in one row.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(indent: Space.gutter, endIndent: Space.gutter),
          children[i],
        ],
      ],
    );
  }
}

/// A row's icon on a square in the colour of its [Topic].
class IconTile extends StatelessWidget {
  const IconTile(this.icon, this.tint, {super.key});

  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => Container(
        width: Space.s32,
        height: Space.s32,
        color: tint.withValues(alpha: 0.16),
        child: Icon(icon, size: 20, color: tint),
      );
}

class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.title,
    this.subtitle,
    this.value,
    this.icon,
    this.tint,
    this.badge,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final IconData? icon;

  /// A [Topic]: puts the icon on a tile.
  final Color? tint;

  /// Optional status widget before the chevron (e.g. a Tag "1 missing").
  final Widget? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Beside large text the value would squeeze the title to a few letters.
    final below = value != null && isLargeText(context);
    final lines = [?subtitle, if (below) value!].join('\n');
    return ListTile(
      leading: icon == null
          ? null
          : tint == null
              ? Icon(icon, size: 24)
              : IconTile(icon!, tint!),
      title: Text(title),
      subtitle: lines.isEmpty ? null : Text(lines),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        ?badge,
        if (value != null && !below)
          Padding(
            padding: const EdgeInsets.only(left: Space.s8),
            child: _TrailingValue(value!),
          ),
        const SizedBox(width: Space.s4),
        const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
      ]),
      onTap: onTap,
    );
  }
}

class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.play_arrow_sharp,
    this.tint,
    this.trailing,
    this.destructive = false,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData icon;

  /// A [Topic]: puts the icon on a tile.
  final Color? tint;
  final Widget? trailing;
  final bool destructive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? Palette.negative : Palette.text;
    return ListTile(
      leading: tint == null
          ? Icon(icon, color: color, size: 24)
          : IconTile(icon, tint!),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class ValueRow extends StatelessWidget {
  const ValueRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: _TrailingValue(value),
      onTap: onTap,
    );
  }
}

/// A row's right-hand value: at most 40% of the screen width, one line,
/// ellipsised, so large text sizes never push the title off the row.
class _TrailingValue extends StatelessWidget {
  const _TrailingValue(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
      child: Text(value,
          style: TypeScale.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end),
    );
  }
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.indent = 0,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// When false the whole row, label AND toggle, renders disabled.
  final bool enabled;

  /// Extra left indent for a dependent setting nested under its parent.
  final double indent;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.only(left: Space.gutter + indent, right: Space.s12),
      secondary: leading,
      title: Text(title,
          style: TextStyle(color: enabled ? Palette.text : Palette.textMuted)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: value,
      onChanged: enabled ? onChanged : null,
    );
  }
}

/// − value + for small exact counts (pushups, math problems).
class StepperRow extends StatelessWidget {
  const StepperRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    this.step = 1,
    this.unit,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final int value;
  final int min;
  final int max;
  final int step;
  final String? unit;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final rangeNote = 'Range $min–$max';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.s8, Space.s8, Space.s8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 2),
            Text(subtitle == null ? rangeNote : '$subtitle · $rangeNote',
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
        IconButton(
          tooltip: 'Decrease',
          icon: const Icon(Icons.remove_sharp),
          onPressed: value - step >= min ? () => onChanged(value - step) : null,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44),
          child: Text(
            unit == null ? '$value' : '$value$unit',
            textAlign: TextAlign.center,
            style: TypeScale.number.copyWith(fontSize: 28),
          ),
        ),
        IconButton(
          tooltip: 'Increase',
          icon: const Icon(Icons.add_sharp),
          onPressed: value + step <= max ? () => onChanged(value + step) : null,
        ),
      ]),
    );
  }
}

/// A slider aligned to the text edge, with its current value on the right
/// and the range's ends under the track. Tick marks only for ≤ 10 steps.
class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.label,
    required this.minLabel,
    required this.maxLabel,
    required this.onChanged,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final double value;
  final double min;
  final double max;
  final int? divisions;

  /// Formatted current value, e.g. "80%" or "30 s".
  final String label;
  final String minLabel;
  final String maxLabel;
  final ValueChanged<double> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final ticks = divisions != null && divisions! <= 10;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.s12, Space.gutter, Space.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(title,
                style: t.bodyLarge?.copyWith(
                    color: enabled ? Palette.text : Palette.textMuted)),
          ),
          Text(label, style: TypeScale.value),
        ]),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: t.bodySmall),
        ],
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            tickMarkShape: ticks ? null : SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            padding: const EdgeInsets.symmetric(vertical: Space.s12),
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: enabled ? onChanged : null,
          ),
        ),
        Row(children: [
          Text(minLabel, style: t.bodySmall),
          const Spacer(),
          Text(maxLabel, style: t.bodySmall),
        ]),
      ]),
    );
  }
}

/// A destructive text action: red, never the accent.
class DangerButton extends StatelessWidget {
  const DangerButton({
    super.key,
    required this.label,
    this.icon = Icons.delete_sharp,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: Palette.negative),
      icon: Icon(icon),
      label: Text(label),
      onPressed: onPressed,
    );
  }
}
