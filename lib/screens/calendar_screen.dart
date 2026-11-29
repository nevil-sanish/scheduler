import 'package:calendar_view/calendar_view.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'widgets.dart';

enum CalView { month, week, day, agenda }

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  CalView _view = CalView.month;
  DateTime _focus = dateOnly(DateTime.now());
  late AppState _state;
  late EventController<Occurrence> _controller;
  Object? _builtFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = context.read<AppState>();
    _controller = CalendarControllerProvider.of<Occurrence>(context).controller;
  }

  /// Feeds the shared controller with expanded occurrences around the focus.
  void _refreshEvents(AppState s) {
    final key = Object.hash(s.items.length, s.calendars.map((c) => '${c.id}${c.visible}${c.color}').join(),
        s.items.fold<int>(0, (h, i) => h ^ i.updatedAt.millisecondsSinceEpoch), _focus.year, _focus.month);
    if (key == _builtFor) return;
    _builtFor = key;
    final from = DateTime(_focus.year, _focus.month - 3);
    final to = DateTime(_focus.year, _focus.month + 9);
    _controller.clear();
    _controller.addAll([
      for (final o in s.occurrences(from, to))
        CalendarEventData<Occurrence>(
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

  void _openDay(DateTime d) => setState(() {
        _focus = dateOnly(d);
        _view = CalView.day;
      });

  void _onEvents(List<CalendarEventData<Occurrence>> evs, DateTime _) {
    final o = evs.firstOrNull?.event;
    if (o != null) openEditor(context, o.item);
  }

  void _newAt(DateTime start) => openEditor(context, _state.newItem(ItemType.event, start));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    _refreshEvents(s);
    final scheme = Theme.of(context).colorScheme;

    final body = switch (_view) {
      CalView.month => MonthView<Occurrence>(
          key: ValueKey('m$_focus'),
          monthViewStyle: MonthViewStyle(initialMonth: _focus, useAvailableVerticalSpace: true),
          monthViewBuilders: MonthViewBuilders<Occurrence>(
            onCellTap: (_, d) => _openDay(d),
            onEventTap: (e, _) => openEditor(context, e.event!.item),
            onDateLongPress: (d) => _newAt(DateTime(d.year, d.month, d.day, 9)),
            onPageChange: (d, _) => _focus = d,
          ),
        ),
      CalView.week => WeekView<Occurrence>(
          key: ValueKey('w$_focus'),
          initialDay: _focus,
          heightPerMinute: 0.9,
          onEventTap: _onEvents,
          onDateTap: (d) => _newAt(d),
          onDateLongPress: (d) => _newAt(d),
          onPageChange: (d, _) => _focus = d,
        ),
      CalView.day => DayView<Occurrence>(
          key: ValueKey('d$_focus'),
          initialDay: _focus,
          heightPerMinute: 1.1,
          onEventTap: _onEvents,
          onDateTap: (d) => _newAt(d),
          onDateLongPress: (d) => _newAt(d),
          onPageChange: (d, _) => _focus = d,
        ),
      CalView.agenda => _Agenda(from: _focus),
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(DateFormat.yMMMM().format(_focus)),
        actions: [
          IconButton(
            tooltip: 'Today',
            icon: const Icon(Icons.today),
            onPressed: () => setState(() => _focus = dateOnly(DateTime.now())),
          ),
          if (s.accountEmail != null)
            IconButton(
              tooltip: 'Sync with Google',
              icon: s.syncing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              onPressed: s.syncing ? null : () => s.sync(interactive: true),
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.layers_outlined),
            tooltip: 'Calendars',
            itemBuilder: (_) => [
              for (final c in s.calendars)
                CheckedPopupMenuItem(value: c.id, checked: c.visible, child: Text(c.name)),
            ],
            onSelected: (id) {
              final c = s.calendar(id)!;
              s.saveCalendar(c..visible = !c.visible);
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: SegmentedButton<CalView>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: CalView.month, label: Text('Month')),
                ButtonSegment(value: CalView.week, label: Text('Week')),
                ButtonSegment(value: CalView.day, label: Text('Day')),
                ButtonSegment(value: CalView.agenda, label: Text('Agenda')),
              ],
              selected: {_view},
              onSelectionChanged: (v) => setState(() => _view = v.first),
            ),
          ),
        ),
      ),
      body: DefaultTextStyle.merge(style: TextStyle(color: scheme.onSurface), child: body),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final now = DateTime.now();
          final base = _view == CalView.month ? now : _focus;
          _newAt(DateTime(base.year, base.month, base.day, now.hour + 1));
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _Agenda extends StatelessWidget {
  const _Agenda({required this.from});
  final DateTime from;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final start = dateOnly(from);
    final occ = s.occurrences(start, start.add(const Duration(days: 60)));
    if (occ.isEmpty) return const EmptyHint(Icons.event_available, 'Nothing in the next 60 days');
    final byDay = <int, List<Occurrence>>{};
    for (final o in occ) {
      (byDay[dayKey(o.start.isBefore(start) ? start : o.start)] ??= []).add(o);
    }
    final days = byDay.keys.toList()..sort();
    return ListView.builder(
      itemCount: days.length,
      itemBuilder: (c, n) {
        final d = fromDayKey(days[n]);
        final isToday = dayKey(DateTime.now()) == days[n];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(DateFormat.MMMMEEEEd().format(d),
                style: Theme.of(c).textTheme.titleSmall?.copyWith(
                    color: isToday ? Theme.of(c).colorScheme.primary : null, fontWeight: FontWeight.bold)),
          ),
          for (final o in byDay[days[n]]!) OccurrenceTile(o),
        ]);
      },
    );
  }
}
