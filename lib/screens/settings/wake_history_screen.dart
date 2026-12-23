import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/time_format.dart';
import '../../services/wear_service.dart';

/// Smart watch → Wake history: one entry per recorded night, with the
/// watch's per-epoch trace drawn on a time axis. This is data, not a setting.
class WakeHistoryScreen extends StatefulWidget {
  const WakeHistoryScreen({super.key});

  @override
  State<WakeHistoryScreen> createState() => _WakeHistoryScreenState();
}

class _WakeHistoryScreenState extends State<WakeHistoryScreen> {
  List<WearNight> _nights = const [];
  bool _loaded = false;

  /// True between tapping "Clear history" and the snackbar closing: the
  /// nights are hidden but still stored, so Undo only has to show them again.
  bool _pendingClear = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    // Leaving the screen commits a clear that was not undone.
    if (_pendingClear) unawaited(WearService.instance.clearHistory());
    super.dispose();
  }

  Future<void> _load() async {
    final n = await WearService.instance.history();
    if (!mounted) return;
    setState(() {
      _nights = n;
      _loaded = true;
    });
  }

  /// Undo without a storage change: hide now, delete for real only when the
  /// snackbar closes without Undo (or the screen is left).
  void _clear() {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _pendingClear = true);
    final controller = messenger
      ..clearSnackBars();
    final bar = controller.showSnackBar(SnackBar(
      content: const Text('History cleared'),
      persist: false,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (mounted) setState(() => _pendingClear = false);
        },
      ),
    ));
    unawaited(bar.closed.then((reason) async {
      if (reason == SnackBarClosedReason.action || !_pendingClear) return;
      _pendingClear = false;
      await WearService.instance.clearHistory();
      if (mounted) {
        setState(() => _nights = const []);
      }
    }));
  }

  @override
  Widget build(BuildContext context) {
    final shown = _pendingClear ? const <WearNight>[] : _nights;
    return Scaffold(
      body: CollapsingPage(
        title: 'Wake history',
        slivers: [
          if (shown.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(Space.gutter),
                child: Text(
                    _loaded ? 'No nights recorded yet' : '',
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
            )
          else ...[
            SliverList.separated(
              itemCount: shown.length,
              separatorBuilder: (_, _) =>
                  const Divider(indent: Space.gutter, endIndent: Space.gutter),
              itemBuilder: (_, i) => _NightEntry(night: shown[i]),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: Space.s16),
                child: Center(
                  child: DangerButton(
                      label: 'Clear history', onPressed: _clear),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Monitoring starts this long before the alarm (see CLAUDE.md); the trace
/// carries no start time of its own, so epoch i is placed at
/// alarm - 60 min + i * 30 s.
const _monitorSpan = Duration(hours: 1);
const _epoch = Duration(seconds: 30);

class _NightEntry extends StatelessWidget {
  const _NightEntry({required this.night});
  final WearNight night;

  @override
  Widget build(BuildContext context) {
    final t = night.alarmTime;
    final alarm = formatClockOf(context, t);
    final woke = night.wokeTime;
    final summary = summarizeTrace(night.trace);
    final t2 = Theme.of(context).textTheme;
    final label = StringBuffer(describeNight(night))
      ..write(', alarm $alarm');
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: Space.gutter, vertical: Space.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: Space.s8,
          runSpacing: Space.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
                '${formatShortDate(t)} · alarm $alarm, '
                '${night.windowMinutes}${nbsp}min window',
                style: t2.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            if (night.dryRun) const Tag('Dry run', info: true),
          ],
        ),
        const SizedBox(height: 2),
        Text(describeNight(night), style: t2.bodyMedium),
        if (summary.isNotEmpty) Text(summary, style: t2.bodySmall),
        if (night.trace.isNotEmpty) ...[
          const SizedBox(height: Space.s12),
          Semantics(
            label: label.toString(),
            excludeSemantics: true,
            child: _TraceChart(night: night, woke: woke),
          ),
          const SizedBox(height: Space.s8),
          Wrap(spacing: Space.s16, runSpacing: Space.s4, children: [
            _legend(context, 'Movement', tall: true),
            _legend(context, 'Raised heart rate', tall: false),
          ]),
        ],
      ]),
    );
  }

  Widget _legend(BuildContext context, String text, {required bool tall}) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: tall ? 3 : 6,
            height: tall ? 12 : 6,
            color: tall ? Palette.text : Palette.textSecondary),
        const SizedBox(width: Space.s4),
        Text(text, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class _TraceChart extends StatelessWidget {
  const _TraceChart({required this.night, required this.woke});
  final WearNight night;
  final DateTime? woke;

  @override
  Widget build(BuildContext context) {
    final alarm = night.alarmTime;
    final start = alarm.subtract(_monitorSpan);
    final end = start.add(_epoch * night.trace.length);
    var rangeEnd = end.isAfter(alarm) ? end : alarm;
    if (woke != null && woke!.isAfter(rangeEnd)) rangeEnd = woke!;
    final markers = <_Marker>[
      _Marker(alarm, 'Alarm ${formatClockOf(context, alarm)}', 0),
      if (woke != null)
        _Marker(
            woke!,
            '${night.dryRun ? 'Would wake' : 'Woke'} '
            '${formatClockOf(context, woke!)}',
            1),
    ];
    final rows = markers.length;
    final height = rows * _TracePainter.labelRow +
        _TracePainter.moveHeight +
        _TracePainter.gap +
        _TracePainter.hrHeight +
        _TracePainter.axisRow;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _TracePainter(
          trace: night.trace,
          start: start,
          rangeEnd: rangeEnd,
          markers: markers,
          startLabel: formatClockOf(context, start),
          endLabel: formatClockOf(context, end),
          textDirection: Directionality.of(context),
        ),
      ),
    );
  }
}

class _Marker {
  const _Marker(this.at, this.label, this.row);
  final DateTime at;
  final String label;
  final int row;
}

class _TracePainter extends CustomPainter {
  _TracePainter({
    required this.trace,
    required this.start,
    required this.rangeEnd,
    required this.markers,
    required this.startLabel,
    required this.endLabel,
    required this.textDirection,
  });

  static const labelRow = 16.0;
  static const moveHeight = 28.0;
  static const gap = 4.0;
  static const hrHeight = 6.0;
  static const axisRow = 18.0;

  final String trace;
  final DateTime start;
  final DateTime rangeEnd;
  final List<_Marker> markers;
  final String startLabel;
  final String endLabel;
  final TextDirection textDirection;

  TextPainter _text(String s, Color c) => TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
                fontSize: 12, color: c, fontFeatures: TypeScale.tabular)),
        textDirection: textDirection,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final totalMs =
        rangeEnd.difference(start).inMilliseconds.clamp(1, 1 << 40);
    double xOf(DateTime t) =>
        (t.difference(start).inMilliseconds / totalMs).clamp(0.0, 1.0) *
        size.width;

    final top = markers.length * labelRow;
    final moveBottom = top + moveHeight;
    final hrTop = moveBottom + gap;
    final hrBottom = hrTop + hrHeight;
    final w = size.width;
    final epochW = _epoch.inMilliseconds / totalMs * w;
    final barW = (epochW * 0.7).clamp(1.0, 6.0);

    final tick = Paint()..color = Palette.hairline;
    final move = Paint()..color = Palette.text;
    final hr = Paint()..color = Palette.textSecondary;
    final hrOff = Paint()
      ..color = Palette.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (var i = 0; i < trace.length; i++) {
      final c = trace[i];
      final x = i * epochW;
      final hasMove = c == 'm' || c == 'M';
      final hasHr = c == 'h' || c == 'M';
      if (hasMove) {
        canvas.drawRect(Rect.fromLTWH(x, top, barW, moveHeight), move);
      } else {
        canvas.drawRect(
            Rect.fromLTWH(x, moveBottom - 2, barW, 2), tick);
      }
      if (hasHr) {
        canvas.drawRect(Rect.fromLTWH(x, hrTop, barW, hrHeight), hr);
      } else {
        canvas.drawLine(Offset(x, hrBottom - 0.5),
            Offset(x + barW, hrBottom - 0.5), hrOff);
      }
    }

    // Marker lines through the trace, labels in their own rows above it.
    for (final m in markers) {
      final x = xOf(m.at);
      final isWake = m.row == 1;
      final line = Paint()
        ..color = isWake ? Palette.text : Palette.textSecondary
        ..strokeWidth = 1.5;
      final labelTop = m.row * labelRow;
      canvas.drawLine(Offset(x, labelTop + labelRow - 2), Offset(x, hrBottom), line);
      final tp = _text(m.label, isWake ? Palette.text : Palette.textSecondary);
      // Right-align to the line unless that would run off the left edge.
      final dx = (x - tp.width - 4) >= 0 ? x - tp.width - 4 : x + 4;
      tp.paint(canvas, Offset(dx.clamp(0.0, (w - tp.width).clamp(0.0, w)), labelTop));
    }

    // Axis: start and end of the recorded trace.
    final axisTop = hrBottom + 4;
    canvas.drawLine(Offset(0, hrBottom + 2), Offset(w, hrBottom + 2), tick);
    final a = _text(startLabel, Palette.textMuted);
    a.paint(canvas, Offset(0, axisTop));
    final b = _text(endLabel, Palette.textMuted);
    final endX = (trace.length * epochW).clamp(b.width, w);
    b.paint(canvas, Offset(endX - b.width, axisTop));
  }

  @override
  bool shouldRepaint(_TracePainter o) =>
      o.trace != trace ||
      o.start != start ||
      o.rangeEnd != rangeEnd ||
      o.startLabel != startLabel ||
      o.endLabel != endLabel ||
      o.markers.length != markers.length;
}
