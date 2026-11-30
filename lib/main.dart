import 'package:calendar_view/calendar_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'db.dart';
import 'screens/calendar_screen.dart';
import 'screens/onboarding.dart';
import 'screens/habits_screen.dart';
import 'screens/alarms_screen.dart';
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
        // Smooth, consistent page transitions.
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        }),
      );
    }
    return CalendarControllerProvider<Object?>(
      controller: EventController<Object?>(),
      child: MaterialApp(
        title: 'Agentic Scheduler',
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
  bool _ringOpen = false;
  late final AppState _state;

  @override
  void initState() {
    super.initState();
    _state = context.read<AppState>();
    _state.addListener(_onState);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onState();
      maybeShowOnboarding(context);
    });
  }

  @override
  void dispose() {
    _state.removeListener(_onState);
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

  void _onState() {
    _maybeShowRing();
    _maybeShowAwake();
    _maybeShowTakeover();
  }

  Future<void> _maybeShowRing() async {
    final a = _state.ringing;
    if (_ringOpen || a == null || !mounted) return;
    _ringOpen = true;
    final nav = Navigator.of(context);
    void closeWhenStopped() {
      if (_state.ringing == null && nav.canPop()) nav.pop();
    }

    _state.addListener(closeWhenStopped);
    await nav.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => AlarmRingScreen(alarm: a)));
    _state.removeListener(closeWhenStopped);
    _ringOpen = false;
  }

  bool _awakeOpen = false;

  Future<void> _maybeShowAwake() async {
    final a = _state.awakeCheck;
    if (_awakeOpen || a == null || !mounted) return;
    _awakeOpen = true;
    final nav = Navigator.of(context);
    void closeWhenDone() {
      if (_state.awakeCheck == null && nav.canPop()) nav.pop();
    }

    _state.addListener(closeWhenDone);
    await nav.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => AwakeCheckScreen(alarm: a)));
    _state.removeListener(closeWhenDone);
    _awakeOpen = false;
    _maybeShowRing();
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

  static const _items = [
    (Icons.today_outlined, Icons.today, 'Today'),
    (Icons.calendar_month_outlined, Icons.calendar_month, 'Calendar'),
    (Icons.check_circle_outline, Icons.check_circle, 'Tasks'),
    (Icons.local_fire_department_outlined, Icons.local_fire_department, 'Habits'),
    (Icons.alarm_outlined, Icons.alarm, 'Alarms'),
  ];

  @override
  Widget build(BuildContext context) {
    const pages = [TodayScreen(), CalendarScreen(), TasksScreen(), HabitsScreen(), AlarmsScreen()];
    return Scaffold(
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: _NavBar(
        index: _tab,
        items: _items,
        onTap: (i) {
          if (i != _tab) HapticFeedback.selectionClick();
          setState(() => _tab = i);
        },
      ),
    );
  }
}

/// Compact icon bar with a sliding pill behind the selected tab and its label.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.items, required this.onTap});
  final int index;
  final List<(IconData, IconData, String)> items;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                flex: i == index ? 2 : 1,
                child: InkResponse(
                  onTap: () => onTap(i),
                  radius: 32,
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(horizontal: i == index ? 14 : 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: i == index ? c.primaryContainer : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(i == index ? items[i].$2 : items[i].$1,
                            size: 22, color: i == index ? c.onPrimaryContainer : c.onSurfaceVariant),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: i == index
                              ? Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(items[i].$3,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.fade,
                                      style: TextStyle(
                                          fontSize: 12.5, fontWeight: FontWeight.w600, color: c.onPrimaryContainer)),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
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
