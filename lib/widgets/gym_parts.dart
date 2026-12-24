import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/gym.dart';
import '../services/app_state.dart';
import '../services/gym_log.dart';
import '../services/time_format.dart';

/// "today", "yesterday", "Monday", or "Mon 30 Nov" once that is ambiguous.
String gymDayText(String day, String today) {
  final date = DateTime.parse(day);
  final ago = daysBetween(day, today);
  return ago > 1 && ago < 7
      ? longDateText(date).split(' ').first
      : nearDayText(date, DateTime.parse(today));
}

/// "today", "yesterday", "9 days ago", "never"
String agoText(String? day, String today) {
  if (day == null) return 'never';
  final ago = daysBetween(day, today);
  return ago < 1 ? 'today' : ago == 1 ? 'yesterday' : '$ago days ago';
}

/// A result against the one before it: ▲ +2.5 kg, ▼ −1 rep or – same. With
/// [animate] it slides in from the way it went.
class ChangeMark extends StatelessWidget {
  const ChangeMark(this.now, this.before, {super.key, this.animate = false});

  final GymEntry now;
  final GymEntry before;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final (:change, :text) = compareEntries(now, before,
        pounds: context.select((AppState a) => a.gym.pounds));
    final (color, word, from) = switch (change) {
      Change.up => (Palette.positive, 'Up', 1.0),
      Change.down => (Palette.negative, 'Down', -1.0),
      Change.same => (Palette.textMuted, '', 0.0),
    };
    final mark = Semantics(
      label: '$word $text'.trim(),
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (change == Change.same)
          Container(width: 10, height: 2, color: color)
        else
          CustomPaint(
              size: const Size(10, 8),
              painter: _Triangle(color, up: change == Change.up)),
        const SizedBox(width: Space.s4),
        Flexible(
          child: Text(text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontFeatures: TypeScale.tabular)),
        ),
      ]),
    );
    if (!animate || MediaQuery.disableAnimationsOf(context)) return mark;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.enter,
      curve: Motion.curve,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
            offset: Offset(0, from * (1 - t) * 12), child: child),
      ),
      child: mark,
    );
  }
}

class _Triangle extends CustomPainter {
  const _Triangle(this.color, {required this.up});
  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final base = up ? size.height : 0.0;
    canvas.drawPath(
        Path()
          ..moveTo(0, base)
          ..lineTo(size.width, base)
          ..lineTo(size.width / 2, size.height - base)
          ..close(),
        Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Triangle old) => old.color != color || old.up != up;
}

/// The last results as a small line. Each point's height is its rank, so the
/// line rises exactly when the mark says "up".
class ProgressLine extends StatelessWidget {
  const ProgressLine(this.entries, {super.key});
  final List<GymEntry> entries;

  @override
  Widget build(BuildContext context) {
    final last = entries.sublist(max(0, entries.length - 10));
    final ranks = [
      for (final e in last)
        last.where((o) => compareEntries(e, o).change == Change.up).length
            .toDouble(),
    ];
    return ExcludeSemantics(
      child: CustomPaint(size: const Size(48, 20), painter: _Line(ranks)),
    );
  }
}

class _Line extends CustomPainter {
  _Line(this.values, {this.picked, this.dots = false});
  final List<double> values;
  final int? picked;
  final bool dots;

  static const inset = 5.0;

  static double x(int i, int count, double width) => count < 2
      ? width / 2
      : inset + i * (width - 2 * inset) / (count - 1);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final low = values.reduce(min), high = values.reduce(max);
    Offset at(int i) => Offset(
        x(i, values.length, size.width),
        high == low
            ? size.height / 2
            : inset + (size.height - 2 * inset) * (high - values[i]) / (high - low));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = Palette.textSecondary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);
    if (dots && values.length <= 20) {
      for (var i = 0; i < values.length; i++) {
        canvas.drawCircle(at(i), 3, Paint()..color = Palette.textSecondary);
      }
    }
    if (picked case final i?) {
      canvas
        ..drawCircle(at(i), 7, Paint()..color = Palette.page)
        ..drawCircle(at(i), 5, Paint()..color = Palette.text);
    }
  }

  @override
  bool shouldRepaint(_Line old) => true;
}

/// Weight and reps over time, each on its own scale. Touch it to read a day.
class GymChart extends StatefulWidget {
  const GymChart(this.entries, {super.key});

  /// Oldest first.
  final List<GymEntry> entries;

  @override
  State<GymChart> createState() => _GymChartState();
}

class _GymChartState extends State<GymChart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final all = widget.entries;
    final picked = min(_picked ?? all.length - 1, all.length - 1);
    final e = all[picked];
    final tt = Theme.of(context).textTheme;
    final pounds = context.select((AppState a) => a.gym.pounds);

    Widget line(String title, List<double> values, String Function(double) text) {
      final low = values.reduce(min), high = values.reduce(max);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, children: [
          Text(title, style: tt.bodyMedium),
          Text(low == high ? text(high) : '${text(low)} to ${text(high)}',
              style: tt.bodySmall?.copyWith(
                  color: Palette.textSecondary,
                  fontFeatures: TypeScale.tabular)),
        ]),
        LayoutBuilder(builder: (context, box) {
          void pick(Offset at) {
            var nearest = 0;
            double off(int i) =>
                (_Line.x(i, all.length, box.maxWidth) - at.dx).abs();
            for (var i = 1; i < all.length; i++) {
              if (off(i) < off(nearest)) nearest = i;
            }
            if (nearest != picked) setState(() => _picked = nearest);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            child: Container(
              decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Palette.hairline))),
              child: CustomPaint(
                  size: Size(box.maxWidth, 96),
                  painter: _Line(values, picked: picked, dots: true)),
            ),
          );
        }),
        const SizedBox(height: Space.s16),
      ]);
    }

    // Every value is in the list below, so a screen reader needs no chart.
    return ExcludeSemantics(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (all.any((e) => e.weight != null))
          line(
              'Weight',
              [for (final e in all) inUnit(e.weight ?? 0, pounds: pounds)],
              (v) => '${numberText(v)} ${unitText(pounds: pounds)}'),
        line('Reps', [for (final e in all) e.reps.toDouble()],
            (v) => '${v.toInt()}'),
        Text('${formatShortDate(DateTime.parse(e.day))}: ${resultText(e, pounds: pounds)}',
            textAlign: TextAlign.center,
            style: tt.bodyMedium?.copyWith(fontFeatures: TypeScale.tabular)),
      ]),
    );
  }
}

typedef GymResult = ({double? weight, int reps, bool delete});

/// Asks for the best set. [from] fills it in; [entry] is one being corrected,
/// which can also be deleted.
Future<GymResult?> askResult(BuildContext context, Exercise exercise,
        {GymEntry? from, GymEntry? entry}) =>
    showModalBottomSheet<GymResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _ResultSheet(exercise: exercise, from: entry ?? from, entry: entry),
    );

class _ResultSheet extends StatefulWidget {
  const _ResultSheet({required this.exercise, this.from, this.entry});
  final Exercise exercise;
  final GymEntry? from;
  final GymEntry? entry;

  @override
  State<_ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends State<_ResultSheet> {
  late final _pounds = context.read<AppState>().gym.pounds;
  late final _before = switch (widget.from?.weight) {
    null => '',
    final kg => numberText(inUnit(kg, pounds: _pounds)),
  };
  late final _weight = TextEditingController(text: _before);
  late final _reps =
      TextEditingController(text: '${widget.from?.reps ?? 8}');
  String? _weightError, _repsError;

  static const maxWeight = 999.0, maxReps = 999;

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    super.dispose();
  }

  /// A comma works too: many keyboards have nothing else.
  double? get _typed => double.tryParse(_weight.text.trim().replaceAll(',', '.'));

  void _addWeight(double by) {
    final next = ((_typed ?? 0) + by).clamp(0, maxWeight).toDouble();
    setState(() {
      _weight.text = next == 0 ? '' : numberText(next);
      _weightError = null;
    });
  }

  void _addReps(int by) {
    final next = ((int.tryParse(_reps.text) ?? 0) + by).clamp(1, maxReps);
    setState(() {
      _reps.text = '$next';
      _repsError = null;
    });
  }

  void _save() {
    final reps = int.tryParse(_reps.text);
    final typed = _typed;
    // Not converted again, or it would change a little each time.
    final same = _weight.text == _before;
    setState(() {
      _weightError = !same &&
              _weight.text.trim().isNotEmpty &&
              (typed == null || typed < 0 || typed > maxWeight)
          ? 'Enter a number up to 999'
          : null;
      _repsError =
          reps == null || reps < 1 ? 'Enter at least 1' : null;
    });
    if (_weightError != null || _repsError != null) return;
    // Two decimals are kept, so what is shown is what is compared.
    Navigator.pop(context, (
      weight: same
          ? widget.from?.weight
          : typed == null || typed == 0
              ? null
              : toKg(typed, pounds: _pounds),
      reps: reps!,
      delete: false,
    ));
  }

  Widget _field(String label, TextEditingController text, String? error,
      List<TextInputFormatter> format, void Function(int) step,
      {String? hint, bool decimal = false}) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      IconButton(
        tooltip: 'Less ${label.toLowerCase()}',
        onPressed: () => step(-1),
        icon: const Icon(Icons.remove_sharp),
      ),
      Expanded(
        child: TextField(
          controller: text,
          textAlign: TextAlign.center,
          style: TypeScale.number.copyWith(fontSize: 32),
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          inputFormatters: format,
          // A tap means typing another number, not adding digits to this one.
          onTap: () => text.selection =
              TextSelection(baseOffset: 0, extentOffset: text.text.length),
          decoration: InputDecoration(
              labelText: label, hintText: hint, errorText: error),
        ),
      ),
      IconButton(
        tooltip: 'More ${label.toLowerCase()}',
        onPressed: () => step(1),
        icon: const Icon(Icons.add_sharp),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final today = context.read<AppState>().today;
    final from = widget.from;
    final entry = widget.entry;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter,
            Space.s16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.exercise.name, style: TypeScale.title),
          const SizedBox(height: Space.s4),
          Text(
              entry != null
                  ? gymDayText(entry.day, today)
                  : from == null
                      ? 'Your best set today'
                      : 'Your best set today. Last: ${resultText(from, pounds: _pounds)}, ${gymDayText(from.day, today)}',
              style: const TextStyle(color: Palette.textSecondary)),
          const SizedBox(height: Space.s20),
          _field('Weight in ${unitText(pounds: _pounds)}', _weight, _weightError, [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ], (n) => _addWeight(n * (_pounds ? 5 : 2.5)), hint: 'None', decimal: true),
          const SizedBox(height: Space.s16),
          _field('Reps', _reps, _repsError, [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ], _addReps),
          const SizedBox(height: Space.s24),
          FilledButton(onPressed: _save, child: const Text('Save')),
          if (entry != null)
            TextButton.icon(
              icon: const Icon(Icons.delete_sharp),
              label: const Text('Delete'),
              style: TextButton.styleFrom(foregroundColor: Palette.negative),
              onPressed: () => Navigator.pop(
                  context, (weight: null, reps: 0, delete: true)),
            ),
        ]),
      ),
    );
  }
}

/// Removes [entry], with a way back.
void removeEntry(BuildContext context, GymEntry entry) {
  final app = context.read<AppState>();
  app.changeGym((g) => g.remove(entry));
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text('Removed ${resultText(entry, pounds: app.gym.pounds)}'),
      persist: false,
      action: SnackBarAction(
          label: 'Undo', onPressed: () => app.changeGym((g) => g.put(entry))),
    ));
}
