import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../services/habit_runner.dart';

/// Whether app and website history is kept, and deleting it.
class HistorySettingsScreen extends StatefulWidget {
  const HistorySettingsScreen({super.key});

  @override
  State<HistorySettingsScreen> createState() => _HistorySettingsScreenState();
}

class _HistorySettingsScreenState extends State<HistorySettingsScreen> {
  bool? _on; // null until Android answers

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = await HabitRunner.instance.historyEnabled();
    if (mounted) setState(() => _on = on);
  }

  Future<void> _set(bool on) async {
    await HabitRunner.instance.setHistoryEnabled(on);
    await _load();
  }

  Future<void> _delete() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete history?'),
        content: const Text(
            "Removes app and website history. Today's limit counts stay."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              style: TextButton.styleFrom(foregroundColor: Palette.negative),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await HabitRunner.instance.deleteUsage();
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(
              deleted ? 'History deleted' : "Couldn't delete history")));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: CollapsingPage(title: 'History', slivers: [
          SliverToBoxAdapter(
            child: RowGroup(children: [
              SwitchRow(
                title: 'Keep history',
                subtitle:
                    'Only site names and times are kept, for 30 days, only on this phone. Private tabs may be counted too.',
                value: _on ?? true,
                enabled: _on != null,
                onChanged: _set,
              ),
              ActionRow(
                title: 'Delete history',
                icon: Icons.delete_sharp,
                destructive: true,
                onTap: _delete,
              ),
            ]),
          ),
        ]),
      );
}
