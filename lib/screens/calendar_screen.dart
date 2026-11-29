import 'package:calendar_view/calendar_view.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'widgets.dart';

enum CalView { day, week, month }

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  CalView _view = CalView.month;

  /// Date the current view was built at. Changing it (or [_jump]) rebuilds the view there.
  DateTime _focus = dateOnly(DateTime.now());
  int _jump = 0;

  /// Page currently on screen; differs from [_focus] after a swipe. Kept apart so
  /// swiping updates the title and loaded range without rebuilding the view.
  late DateTime _shown = _focus;

  late EventController<Object?> _controller;
  (int, int, int)? _builtFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = CalendarControllerProvider.of<Object?>(context).controller;
  }

  /// Feeds the shared controller with occurrences around the visible month,
  /// only when data or the month changed.
  void _refreshEvents(AppState s) {
    final key = (s.version, _shown.year, _shown.month);
    if (key == _builtFor) return;
    _builtFor = key;
    final from = DateTime(_shown.year, _shown.month - 2);
    final to = DateTime(_shown.year, _shown.month + 3);
    _controller.clear();
    _controller.addAll([
      for (final o in s.occurrences(from, to))
        if (s.showTasksInCalendar || o.item.type != ItemType.task)
          CalendarEventData<Object?>(
            title: o.item.title,
            description: o.item.description,
            date: o.start,
            endDate: o.item.allDay ? o.end.subtract(const Duration(days: 1)) : o.end,
            startTime: o.item.allDay ? null : o.start,
            endTime: o.item.allDay
                ? null
                : (o.item.type == ItemType.task || !o.end.isAfter(o.start)
                      ? o.start.add(const Duration(minutes: 30))
                      : o.end),
            color: s.calendar(o.item.calendarId)?.colorValue ?? Colors.blue,
            event: o,
          ),
    ]);
  }

  void _goTo(DateTime d, {CalView? view}) => setState(() {
    _focus = _shown = dateOnly(d);
    if (view != null) _view = view;
    _jump++;
  });

  void _openEvents(List<CalendarEventData<Object?>> evs, DateTime _) {
    final o = evs.firstOrNull?.event as Occurrence?;
    if (o != null) openEditor(context, o.item);
  }

  void _newAt(DateTime start) => openEditor(context, context.read<AppState>().newItem(ItemType.event, start));

  // All-day events stacked as slim bars, every one shown, no inner scrolling (like Google Calendar).
  Widget _allDay(List<CalendarEventData<Object?>> evs, {bool compact = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final e in evs)
            GestureDetector(
              onTap: () => _openEvents([e], e.date),
              child: Container(
                height: compact ? 18 : 24,
                margin: EdgeInsets.symmetric(horizontal: compact ? 1 : 0, vertical: 1),
                padding: EdgeInsets.symmetric(horizontal: compact ? 3 : 8),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: e.color, borderRadius: BorderRadius.circular(4)),
                child: Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: TextStyle(
                    color: e.color.computeLuminance() > 0.5 ? Colors.black87 : Colors.white,
                    fontSize: compact ? 10 : 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _eventTile(DateTime _, List<CalendarEventData<Object?>> evs, Rect _, DateTime _, DateTime _) {
    final e = evs.first;
    final dark = ThemeData.estimateBrightnessForColor(e.color) == Brightness.dark;
    return Container(
      margin: const EdgeInsets.all(1),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(color: e.color, borderRadius: BorderRadius.circular(6)),
      child: Text(
        evs.length > 1 ? '${e.title} +${evs.length - 1}' : e.title,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: dark ? Colors.white : Colors.black87),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    _refreshEvents(s);
    final scheme = Theme.of(context).colorScheme;
    final today = dateOnly(DateTime.now());
    final key = ValueKey('$_view$_focus$_jump');

    // Compact Google-style header: small weekday letter over the date, today in a filled circle.
    Widget dayHeader(DateTime d) {
      final isToday = d == today;
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              DateFormat.E().format(d).substring(0, 1),
              style: TextStyle(fontSize: 11, color: isToday ? scheme.primary : scheme.onSurfaceVariant),
            ),
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: isToday ? BoxDecoration(color: scheme.primary, shape: BoxShape.circle) : null,
              child: Text(
                '${d.day}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isToday ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final body = switch (_view) {
      CalView.month => MonthView<Object?>(
        key: key,
        monthViewStyle: MonthViewStyle(
          initialMonth: _focus,
          useAvailableVerticalSpace: true,
          borderColor: scheme.outlineVariant.withValues(alpha: 0.4),
        ),
        monthViewBuilders: MonthViewBuilders<Object?>(
          headerBuilder: (_) => const SizedBox.shrink(),
          weekDayBuilder: (i) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][i],
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          onCellTap: (_, d) => _goTo(d, view: CalView.day),
          onEventTap: (CalendarEventData<Object?> e, DateTime _) => openEditor(context, (e.event as Occurrence).item),
          onDateLongPress: (d) => _newAt(DateTime(d.year, d.month, d.day, 9)),
          onPageChange: (d, _) => setState(() => _shown = d),
          cellBuilder: (
            DateTime date,
            List<CalendarEventData<Object?>> events,
            bool isToday,
            bool inMonth,
            bool hideDays,
          ) => _MonthCell(date: date, events: events, isToday: isToday, inMonth: inMonth),
        ),
      ),
      CalView.week => WeekView<Object?>(
        key: key,
        initialDay: _focus,
        heightPerMinute: 0.8,
        weekTitleHeight: 44,
        timeLineWidth: 52,
        weekNumberBuilder: (_) => const SizedBox.shrink(),
        backgroundColor: scheme.surface,
        weekPageHeaderBuilder: (_, _) => const SizedBox.shrink(),
        weekDayBuilder: dayHeader,
        eventTileBuilder: _eventTile,
        fullDayEventBuilder: (evs, _) => _allDay(evs, compact: true),
        showLiveTimeLineInAllDays: true,
        onEventTap: _openEvents,
        onDateTap: _newAt,
        onDateLongPress: _newAt,
        onPageChange: (d, _) => setState(() => _shown = d),
      ),
      CalView.day => DayView<Object?>(
        key: key,
        initialDay: _focus,
        heightPerMinute: 1.0,
        backgroundColor: scheme.surface,
        dayTitleBuilder: (d) => Align(
          alignment: Alignment.centerLeft,
          child: Padding(padding: const EdgeInsets.only(left: 12), child: dayHeader(d)),
        ),
        eventTileBuilder: _eventTile,
        fullDayEventBuilder: (evs, d) => Padding(
          padding: const EdgeInsets.only(left: 60, right: 8),
          child: _allDay(evs),
        ),
        onEventTap: _openEvents,
        onDateTap: _newAt,
        onDateLongPress: _newAt,
        onPageChange: (d, _) => setState(() => _shown = d),
      ),
    };

    return Scaffold(
      drawer: _CalendarDrawer(
        view: _view,
        onView: (v) {
          Navigator.pop(context);
          _goTo(_shown, view: v);
        },
      ),
      appBar: AppBar(
        titleSpacing: 0,
        toolbarHeight: 48,
        titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        title: Text(DateFormat(_shown.year == today.year ? 'MMMM' : 'MMMM y').format(_shown)),
        actions: [
          if (s.accountEmail != null)
            IconButton(
              tooltip: 'Sync with Google',
              icon: s.syncing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              onPressed: s.syncing
                  ? null
                  : () async {
                      await s.sync(interactive: true);
                      if (context.mounted && s.lastSyncMessage != null) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.lastSyncMessage!)));
                      }
                    },
            ),
          IconButton(
            tooltip: 'Today',
            onPressed: () => _goTo(today),
            icon: Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: scheme.onSurface, width: 1.8),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text('${today.day}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
      floatingActionButton: FloatingActionButton.small(
        onPressed: () {
          final now = DateTime.now();
          final base = _view == CalView.month ? now : _shown;
          _newAt(DateTime(base.year, base.month, base.day, now.hour + 1));
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({required this.date, required this.events, required this.isToday, required this.inMonth});
  final DateTime date;
  final List<CalendarEventData<Object?>> events;
  final bool isToday;
  final bool inMonth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: inMonth ? scheme.surface : scheme.surfaceContainerLow,
      padding: const EdgeInsets.all(2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: isToday ? BoxDecoration(color: scheme.primary, shape: BoxShape.circle) : null,
              child: Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                  color: isToday
                      ? scheme.onPrimary
                      : (inMonth ? scheme.onSurface : scheme.onSurfaceVariant.withValues(alpha: 0.6)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: LayoutBuilder(
              builder: (c, box) {
                final fit = (box.maxHeight / 15).floor().clamp(0, 6);
                final shown = events.length > fit ? (fit - 1).clamp(0, 6) : events.length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in events.take(shown))
                      Container(
                        height: 14,
                        margin: const EdgeInsets.only(bottom: 1),
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(color: e.color, borderRadius: BorderRadius.circular(3)),
                        child: Text(
                          e.title,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                            fontSize: 10,
                            height: 1.35,
                            color: ThemeData.estimateBrightnessForColor(e.color) == Brightness.dark
                                ? Colors.white
                                : Colors.black87,
                          ),
                        ),
                      ),
                    if (events.length > shown && fit > 0)
                      Text('+${events.length - shown}', style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarDrawer extends StatelessWidget {
  const _CalendarDrawer({required this.view, required this.onView});
  final CalView view;
  final ValueChanged<CalView> onView;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    Widget viewTile(CalView v, IconData icon, String label) => Padding(
      padding: const EdgeInsets.only(right: 12),
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        selected: view == v,
        selectedTileColor: scheme.primaryContainer,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(28))),
        onTap: () => onView(v),
      ),
    );
    Widget group(String title, List<SubCalendar> cals) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 4),
          child: Text(
            title,
            style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
          ),
        ),
        for (final c in cals)
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: c.colorValue,
            side: BorderSide(color: c.colorValue, width: 2),
            value: c.visible,
            title: Text(c.name, overflow: TextOverflow.ellipsis),
            onChanged: (v) => s.saveCalendar(c..visible = v ?? true),
          ),
      ],
    );
    final mine = s.eventCalendars.where((c) => !c.readOnly).toList();
    final other = s.eventCalendars.where((c) => c.readOnly && !AppState.isHolidayCalendar(c)).toList();
    Widget toggle(String label, bool value, Color color, ValueChanged<bool> on) => CheckboxListTile(
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: color,
      side: BorderSide(color: color, width: 2),
      value: value,
      title: Text(label),
      onChanged: (v) => on(v ?? true),
    );
    return NavigationDrawer(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 16, 12),
          child: Text('Agentic Scheduler', style: Theme.of(context).textTheme.titleLarge),
        ),
        viewTile(CalView.day, Icons.view_day_outlined, 'Day'),
        viewTile(CalView.week, Icons.view_week_outlined, 'Week'),
        viewTile(CalView.month, Icons.calendar_view_month_outlined, 'Month'),
        const Divider(indent: 24, endIndent: 24),
        if (s.accountEmail != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 16, 0),
            child: Text(s.accountEmail!, style: Theme.of(context).textTheme.labelLarge),
          ),
        if (mine.isNotEmpty) group('My calendars', mine),
        toggle('Tasks', s.showTasksInCalendar, Colors.blue, (v) => s.setDisplay(tasks: v)),
        toggle('Birthdays', s.showBirthdays, Colors.teal, (v) => s.setDisplay(birthdays: v)),
        toggle('Holidays', s.showHolidays, Colors.green, (v) => s.setDisplay(holidays: v)),
        if (other.isNotEmpty) group('Other calendars', other),
        const Divider(indent: 24, endIndent: 24),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.refresh),
          title: const Text('Refresh'),
          onTap: s.syncing
              ? null
              : () {
                  Navigator.pop(context);
                  s.sync(interactive: true);
                },
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
