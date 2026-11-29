import 'package:calendar_view/calendar_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:scheduler/db.dart';
import 'package:scheduler/models.dart';
import 'package:scheduler/screens/calendar_screen.dart';
import 'package:scheduler/screens/habits_screen.dart';
import 'package:scheduler/screens/today_screen.dart';
import 'package:scheduler/screens/tasks_screen.dart';
import 'package:scheduler/state.dart';

class _FakeDb implements AppDb {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

AppState _state() {
  final s = AppState(_FakeDb());
  s.calendars = [
    SubCalendar(id: 'e', name: 'My schedule', color: 0xFF4285F4, kind: CalendarKind.events),
    SubCalendar(id: 'b', name: 'Birthdays', color: 0xFF0B8043, kind: CalendarKind.events, readOnly: true),
    SubCalendar(id: 't', name: 'My tasks', color: 0xFFD50000, kind: CalendarKind.tasks),
  ];
  final now = DateTime.now();
  s.items = [
    Item(id: '1', calendarId: 'e', type: ItemType.event, title: 'Standup',
        start: DateTime(now.year, now.month, now.day, 9), end: DateTime(now.year, now.month, now.day, 10)),
    Item(id: '2', calendarId: 'b', type: ItemType.event, title: 'Bday', allDay: true,
        start: DateTime(now.year, now.month, now.day), end: DateTime(now.year, now.month, now.day + 1)),
    Item(id: '3', calendarId: 't', type: ItemType.task, title: 'Call', start: now, end: now),
    Item(id: '4', calendarId: 't', type: ItemType.task, title: 'Someday', start: noDueDate, end: noDueDate),
  ];
  s.habits = [Habit(id: 'h', name: 'Read', color: 0xFF33B679, createdAt: DateTime(2026, 1, 1))];
  s.habitLogs = {'h': {dayKey(DateTime.now()): 1}};
  return s;
}

Widget _wrap(AppState s, Widget child) => ChangeNotifierProvider.value(
      value: s,
      child: CalendarControllerProvider<Object?>(
        controller: EventController<Object?>(),
        child: MaterialApp(home: child),
      ),
    );

void main() {
  testWidgets('calendar month/week/day render', (t) async {
    await t.binding.setSurfaceSize(const Size(430, 930));
    final s = _state();
    await t.pumpWidget(_wrap(s, const CalendarScreen()));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
    expect(find.text('Bday'), findsOneWidget, reason: 'month chip');
    await t.tap(find.byTooltip('Open navigation menu'));
    await t.pumpAndSettle();
    expect(find.text('Birthdays'), findsWidgets);
    expect(find.text('Holidays'), findsOneWidget);
    await t.tap(find.text('Week'));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Open navigation menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Day'));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
    expect(find.textContaining('Standup', skipOffstage: false), findsWidgets, reason: 'day');
    await t.tap(find.byTooltip('Today'));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.takeException(), isNull);
  });

  testWidgets('tasks render', (t) async {
    await t.pumpWidget(_wrap(_state(), const TasksScreen()));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Someday'), findsOneWidget);
  });

  test('undated tasks stay off the calendar', () {
    expect(_state().occurrences(DateTime(2000), DateTime(2100)).map((o) => o.item.title), isNot(contains('Someday')));
  });

  testWidgets('habits and today render', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 860));
    await t.pumpWidget(_wrap(_state(), const HabitsScreen()));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('1 of 1 done today'), findsOneWidget);
    await t.pumpWidget(_wrap(_state(), const TodayScreen()));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Ask the assistant'), findsOneWidget);
    expect(find.text('Standup'), findsOneWidget);
  });
}
