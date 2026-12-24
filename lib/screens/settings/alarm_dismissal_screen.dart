import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../services/app_state.dart';
import '../../services/test_alarm.dart';
import '../../services/time_format.dart';
import '../ring_screen.dart';
import 'test_alarm_screen.dart';

/// Settings → Alarm & dismissal.
class AlarmDismissalScreen extends StatelessWidget {
  const AlarmDismissalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final st = state.settings;
    return Scaffold(
      body: CollapsingPage(title: 'Alarm & dismissal', slivers: [
        SliverList(
          delegate: SliverChildListDelegate([
            RowGroup(children: [
              StepperRow(
                title: 'Default pushups',
                subtitle: 'Alarms can override this',
                value: st.pushupTarget,
                min: 1,
                max: 100,
                onChanged: (v) => state.updateSettings(st.copyWith(pushupTarget: v)),
              ),
              ListenableBuilder(
                listenable: TestAlarm.instance,
                builder: (context, _) => NavRow(
                  title: 'Test my alarm',
                  subtitle: switch (TestAlarm.instance.result) {
                    final r? => '${r.summary} on ${formatShortDate(r.at)}',
                    null => 'Rings for real in one minute',
                  },
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const TestAlarmScreen())),
                ),
              ),
              NavRow(
                title: 'Practice pushups',
                subtitle: 'Try the camera counter without an alarm',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) =>
                        const RingScreen(alarmId: -1, practice: true))),
              ),
              CommitSliderRow(
                title: 'Alarm volume',
                value: st.alarmVolume.clamp(0.1, 1.0),
                min: 0.1,
                max: 1.0,
                divisions: 9,
                format: (v) => '${(v * 100).round()}%',
                minLabel: '10%',
                maxLabel: '100%',
                onCommit: (v) => state.updateSettings(st.copyWith(alarmVolume: v)),
              ),
              SwitchRow(
                title: 'Vibrate',
                value: st.vibrate,
                onChanged: (v) => state.updateSettings(st.copyWith(vibrate: v)),
              ),
            ]),
            const SectionHeader('Backup dismiss'),
            RowGroup(children: [
              SwitchRow(
                title: 'Enable backup dismiss',
                subtitle:
                    "Solve math problems to stop the alarm if the camera can't see you.",
                value: st.fallbackEnabled,
                onChanged: (v) =>
                    state.updateSettings(st.copyWith(fallbackEnabled: v)),
              ),
              CommitSliderRow(
                title: 'Available after',
                subtitle: 'Seconds after the alarm starts',
                value: st.fallbackDelaySec.clamp(30, 300).toDouble(),
                min: 30,
                max: 300,
                divisions: 27,
                enabled: st.fallbackEnabled,
                format: (v) => '${v.round()} s',
                minLabel: '30 s',
                maxLabel: '300 s',
                onCommit: (v) =>
                    state.updateSettings(st.copyWith(fallbackDelaySec: v.round())),
              ),
              Opacity(
                opacity: st.fallbackEnabled ? 1 : 0.4,
                child: IgnorePointer(
                  ignoring: !st.fallbackEnabled,
                  child: StepperRow(
                    title: 'Math problems',
                    value: st.mathProblems.clamp(1, 10),
                    min: 1,
                    max: 10,
                    onChanged: (v) =>
                        state.updateSettings(st.copyWith(mathProblems: v)),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// [SliderRow] that follows the finger locally and saves once the drag
/// pauses (settings changes re-schedule alarms, so not on every frame).
class CommitSliderRow extends StatefulWidget {
  const CommitSliderRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.format,
    required this.minLabel,
    required this.maxLabel,
    required this.onCommit,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final double value, min, max;
  final int? divisions;
  final String Function(double) format;
  final String minLabel, maxLabel;
  final ValueChanged<double> onCommit;
  final bool enabled;

  @override
  State<CommitSliderRow> createState() => _CommitSliderRowState();
}

class _CommitSliderRowState extends State<CommitSliderRow> {
  double? _drag;
  Timer? _timer;

  void _commit() {
    _timer?.cancel();
    final v = _drag;
    if (v == null) return;
    widget.onCommit(v);
    _drag = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    final v = _drag;
    if (v != null) widget.onCommit(v);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _drag ?? widget.value;
    return SliderRow(
      title: widget.title,
      subtitle: widget.subtitle,
      value: v,
      min: widget.min,
      max: widget.max,
      divisions: widget.divisions,
      label: widget.format(v),
      minLabel: widget.minLabel,
      maxLabel: widget.maxLabel,
      enabled: widget.enabled,
      onChanged: (x) {
        setState(() => _drag = x);
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 400), () {
          if (mounted) setState(_commit);
        });
      },
    );
  }
}
