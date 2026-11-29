import 'package:material_ui/material_ui.dart';

import '../services/reminder_service.dart';
import 'alarms_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  final _openToday = ReminderService.instance.openTodayRequest;

  @override
  void initState() {
    super.initState();
    _openToday.addListener(_consumeOpenToday);
    // Cold start: the tap may have been recorded before this widget existed.
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeOpenToday());
  }

  @override
  void dispose() {
    _openToday.removeListener(_consumeOpenToday);
    super.dispose();
  }

  void _consumeOpenToday() {
    if (!_openToday.value || !mounted) return;
    _openToday.value = false;
    setState(() => _index = 0);
  }

  static const _titles = ['MorningGlory', 'Alarms', 'Settings'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_index])),
      body: IndexedStack(
        index: _index,
        children: const [TodayScreen(), AlarmsScreen(), SettingsScreen()],
      ),
      floatingActionButton: _index == 1
          ? FloatingActionButton(
              onPressed: () => AlarmsScreen.openEditor(context),
              tooltip: 'Add alarm',
              child: const Icon(Icons.add),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.wb_sunny_outlined),
              selectedIcon: Icon(Icons.wb_sunny),
              label: 'Today'),
          NavigationDestination(
              icon: Icon(Icons.alarm_outlined),
              selectedIcon: Icon(Icons.alarm),
              label: 'Alarms'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings'),
        ],
      ),
    );
  }
}
