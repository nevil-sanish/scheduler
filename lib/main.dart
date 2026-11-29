import 'package:calendar_view/calendar_view.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'db.dart';
import 'models.dart';
import 'screens/calendar_screen.dart';
import 'screens/habits_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/takeover_screen.dart';
import 'screens/tasks_screen.dart';
import 'screens/today_screen.dart';
import 'services/alarms.dart';
import 'state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final launch = await Alarms.instance.init();
  final state = AppState(await AppDb.open());
  await state.load();
  runApp(ChangeNotifierProvider.value(value: state, child: const SchedulerApp()));
  await state.start(launch);
  await Alarms.instance.requestBasicPermissions();
}

class SchedulerApp extends StatelessWidget {
  const SchedulerApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1A73E8), brightness: b),
          useMaterial3: true,
        );
    return CalendarControllerProvider<Occurrence>(
      controller: EventController<Occurrence>(),
      child: MaterialApp(
        title: 'Scheduler',
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        home: const Shell(),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  bool _takeoverOpen = false;
  late final AppState _state;

  @override
  void initState() {
    super.initState();
    _state = context.read<AppState>();
    _state.addListener(_maybeShowTakeover);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowTakeover());
  }

  @override
  void dispose() {
    _state.removeListener(_maybeShowTakeover);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _state.reschedule();
      _state.sync();
    }
  }

  Future<void> _maybeShowTakeover() async {
    if (_takeoverOpen || _state.takeover == null || !mounted) return;
    _takeoverOpen = true;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const TakeoverScreen(),
    ));
    _takeoverOpen = false;
    if (_state.takeover != null) _state.dismissTakeover();
  }

  @override
  Widget build(BuildContext context) {
    const pages = [TodayScreen(), CalendarScreen(), TasksScreen(), HabitsScreen(), SettingsScreen()];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'Today'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Calendar'),
          NavigationDestination(
              icon: Icon(Icons.check_circle_outline), selectedIcon: Icon(Icons.check_circle), label: 'Tasks'),
          NavigationDestination(icon: Icon(Icons.local_fire_department_outlined),
              selectedIcon: Icon(Icons.local_fire_department), label: 'Habits'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
