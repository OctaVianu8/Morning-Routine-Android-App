import 'package:material_ui/material_ui.dart';

import '../services/reminder_service.dart';
import 'alarms_screen.dart';
import 'friends_screen.dart';
import 'limits_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// Set to a tab's number to show it.
  static final openTab = ValueNotifier<int?>(null);

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  final _openToday = ReminderService.instance.openTodayRequest;
  final _openAlarms = ReminderService.instance.openAlarmsRequest;

  @override
  void initState() {
    super.initState();
    _openToday.addListener(_consumeRequests);
    _openAlarms.addListener(_consumeRequests);
    HomeShell.openTab.addListener(_consumeRequests);
    // Cold start: the tap may have been recorded before this widget existed.
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeRequests());
  }

  @override
  void dispose() {
    _openToday.removeListener(_consumeRequests);
    _openAlarms.removeListener(_consumeRequests);
    HomeShell.openTab.removeListener(_consumeRequests);
    super.dispose();
  }

  void _consumeRequests() {
    if (!mounted) return;
    for (final (request, tab) in [(_openToday, 0), (_openAlarms, 1)]) {
      if (!request.value) continue;
      request.value = false;
      setState(() => _index = tab);
    }
    final tab = HomeShell.openTab.value;
    if (tab == null) return;
    HomeShell.openTab.value = null;
    setState(() => _index = tab);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          const TodayScreen(),
          const AlarmsScreen(),
          LimitsScreen(active: _index == 2),
          const FriendsScreen(),
          const SettingsScreen()
        ],
      ),
      floatingActionButton: _index == 1
          ? FloatingActionButton(
              onPressed: () => AlarmsScreen.openEditor(context),
              tooltip: 'Add alarm',
              child: const Icon(Icons.add_sharp),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.wb_sunny_sharp),
              selectedIcon: Icon(Icons.wb_sunny_sharp),
              label: 'Today'),
          NavigationDestination(
              icon: Icon(Icons.alarm_sharp),
              selectedIcon: Icon(Icons.alarm_sharp),
              label: 'Alarms'),
          NavigationDestination(
              icon: Icon(Icons.hourglass_bottom_sharp),
              selectedIcon: Icon(Icons.hourglass_bottom_sharp),
              label: 'Limits'),
          NavigationDestination(
              icon: Icon(Icons.group_sharp),
              selectedIcon: Icon(Icons.group_sharp),
              label: 'Friends'),
          NavigationDestination(
              icon: Icon(Icons.settings_sharp),
              selectedIcon: Icon(Icons.settings_sharp),
              label: 'Settings'),
        ],
      ),
    );
  }
}
