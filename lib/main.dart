import 'package:calendar_view/calendar_view.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'db.dart';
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
    ThemeData theme(Brightness b) {
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB), brightness: b);
      return ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: scheme.surface,
        extensions: _calendarThemes(scheme),
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          toolbarHeight: 52,
          titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: scheme.onSurface),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: scheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surfaceContainer,
          indicatorColor: scheme.primaryContainer,
          // Icons only, short bar: leaves the screen to the content.
          height: 56,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        ),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      );
    }
    return CalendarControllerProvider<Object?>(
      controller: EventController<Object?>(),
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

/// calendar_view reads its colours from these theme extensions; its defaults are pink.
List<ThemeExtension> _calendarThemes(ColorScheme c) {
  final line = c.outlineVariant.withValues(alpha: 0.35);
  return [
    MonthViewThemeData(
      cellInMonthColor: c.surface,
      cellNotInMonthColor: c.surfaceContainerLow,
      cellTextColor: c.onSurface,
      cellBorderColor: line,
      weekDayTileColor: c.surface,
      weekDayTextColor: c.onSurfaceVariant,
      weekDayBorderColor: Colors.transparent,
      headerIconColor: c.onSurface,
      headerTextColor: c.onSurface,
      headerBackgroundColor: c.surface,
      cellHighlightColor: c.primary,
    ),
    WeekViewThemeData(
      weekDayTileColor: c.surface,
      weekDayTextColor: c.onSurface,
      hourLineColor: line,
      halfHourLineColor: Colors.transparent,
      quarterHourLineColor: Colors.transparent,
      liveIndicatorColor: c.error,
      pageBackgroundColor: c.surface,
      headerIconColor: c.onSurface,
      headerTextColor: c.onSurface,
      headerBackgroundColor: c.surface,
      timelineTextColor: c.onSurfaceVariant,
      borderColor: line,
      verticalLinesColor: line,
    ),
    DayViewThemeData(
      hourLineColor: line,
      halfHourLineColor: Colors.transparent,
      quarterHourLineColor: Colors.transparent,
      pageBackgroundColor: c.surface,
      liveIndicatorColor: c.error,
      headerIconColor: c.onSurface,
      headerTextColor: c.onSurface,
      headerBackgroundColor: c.surface,
      timelineTextColor: c.onSurfaceVariant,
    ),
    MultiDayViewThemeData(
      multiDayTileColor: c.surface,
      multiDayTextColor: c.onSurface,
      hourLineColor: line,
      halfHourLineColor: Colors.transparent,
      quarterHourLineColor: Colors.transparent,
      liveIndicatorColor: c.error,
      pageBackgroundColor: c.surface,
      headerIconColor: c.onSurface,
      headerTextColor: c.onSurface,
      headerBackgroundColor: c.surface,
      timelineTextColor: c.onSurfaceVariant,
      borderColor: line,
      verticalLinesColor: line,
    ),
  ];
}
