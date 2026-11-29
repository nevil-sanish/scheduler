import 'package:flutter_test/flutter_test.dart';
import 'package:scheduler/logic/habit_stats.dart';
import 'package:scheduler/logic/recurrence.dart';
import 'package:scheduler/logic/triggers.dart';
import 'package:scheduler/models.dart';

Item _item({String? rrule, DateTime? start, List<int> reminders = const [10], ItemType type = ItemType.event}) {
  final s = start ?? DateTime(2026, 12, 1, 9);
  return Item(
    id: 'a',
    calendarId: 'c',
    type: type,
    title: 'Standup',
    start: s,
    end: s.add(const Duration(minutes: 30)),
    rrule: rrule,
    reminders: reminders,
  );
}

void main() {
  group('recurrence', () {
    test('single event inside and outside the window', () {
      final i = _item();
      expect(occurrencesIn(i, DateTime(2026, 12, 1), DateTime(2026, 12, 2)).length, 1);
      expect(occurrencesIn(i, DateTime(2026, 12, 2), DateTime(2026, 12, 3)), isEmpty);
    });

    test('daily rule expands per day in local time', () {
      final i = _item(rrule: 'FREQ=DAILY');
      final o = occurrencesIn(i, DateTime(2026, 12, 1), DateTime(2026, 12, 8));
      expect(o.length, 7);
      expect(o.every((x) => x.start.hour == 9 && !x.start.isUtc), isTrue);
    });

    test('weekly on chosen days', () {
      final rule = buildRule(freq: 'WEEKLY', byDays: [3, 1]);
      expect(rule, 'FREQ=WEEKLY;BYDAY=MO,WE');
      // 2026-11-30 is a Monday.
      final i = _item(rrule: rule, start: DateTime(2026, 11, 30, 9));
      final o = occurrencesIn(i, DateTime(2026, 11, 30), DateTime(2026, 12, 14));
      expect(o.map((x) => x.start.weekday).toList(), [1, 3, 1, 3]);
    });

    test('monthly with until stops (until day is inclusive)', () {
      final rule = buildRule(freq: 'MONTHLY', until: DateTime(2027, 2, 1));
      final i = _item(rrule: rule);
      final o = occurrencesIn(i, DateTime(2026, 11, 1), DateTime(2027, 6, 1));
      expect(o.map((x) => x.start.month).toList(), [12, 1, 2]);
    });

    test('exdates hide moved or cancelled repeats', () {
      final i = _item(rrule: 'FREQ=DAILY')..exdates = [DateTime(2026, 12, 2, 9).millisecondsSinceEpoch];
      final o = occurrencesIn(i, DateTime(2026, 12, 1), DateTime(2026, 12, 4));
      expect(o.map((x) => x.start.day).toList(), [1, 3]);
    });

    test('Google rule parts (WKST, date-only UNTIL) parse and stay on their dates', () {
      final i = _item(rrule: 'FREQ=YEARLY;WKST=SU;UNTIL=20300101', start: DateTime(2023, 6, 21))..allDay = true;
      expect(occurrencesIn(i, DateTime(2026, 11, 29), DateTime(2026, 11, 30)), isEmpty);
      expect(occurrencesIn(i, DateTime(2026, 1, 1), DateTime(2027, 1, 1)).map((o) => o.start),
          [DateTime(2026, 6, 21)]);
    });

    test('unreadable rule shows once, not every day', () {
      final i = _item(rrule: 'FREQ=NONSENSE', start: DateTime(2023, 6, 21));
      expect(occurrencesIn(i, DateTime(2026, 11, 29), DateTime(2026, 11, 30)), isEmpty);
    });

    test('describeRule', () {
      expect(describeRule(null), 'Does not repeat');
      expect(describeRule('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO'), 'Every 2 weeks on MO');
    });
  });

  group('triggers', () {
    test('reminder lead times and window', () {
      final i = _item(rrule: 'FREQ=DAILY', reminders: [0, 10]);
      final t = computeTriggers(
        items: [i],
        habits: [],
        calendarsVisible: {'c'},
        occurrencesDone: {},
        habitLogs: {},
        now: DateTime(2026, 12, 1, 8),
        window: const Duration(days: 2),
      );
      expect(t.first.at, DateTime(2026, 12, 1, 8, 50));
      expect(t[1].at, DateTime(2026, 12, 1, 9));
      expect(t.length, 4);
      expect(t.map((x) => x.id).toSet().length, 4);
    });

    test('done task occurrence is skipped; hidden calendar is skipped', () {
      final i = _item(type: ItemType.task, rrule: 'FREQ=DAILY', reminders: [0]);
      final now = DateTime(2026, 12, 1, 8);
      List<Trigger> run(Set<String> done, Set<String> vis) => computeTriggers(
          items: [i], habits: [], calendarsVisible: vis, occurrencesDone: done,
          habitLogs: {}, now: now, window: const Duration(hours: 30));
      expect(run({}, {'c'}).length, 2);
      expect(run({'a@20261201'}, {'c'}).length, 1);
      expect(run({}, {}), isEmpty);
    });

    test('habit reminder skips completed days', () {
      final h = Habit(id: 'h', name: 'Read', color: 0, reminderMinutes: 20 * 60);
      final t = computeTriggers(
        items: [], habits: [h], calendarsVisible: {}, occurrencesDone: {},
        habitLogs: {'h': {20261201: 1}},
        now: DateTime(2026, 12, 1, 8), window: const Duration(days: 1, hours: 13));
      expect(t.map((x) => x.at).toList(), [DateTime(2026, 12, 2, 20)]);
    });
  });

  group('habit stats', () {
    final h = Habit(id: 'h', name: 'Run', color: 0, weekdays: [1, 3, 5], createdAt: DateTime(2026, 11, 2));
    test('non-due days do not break streaks; unfinished today does not reset', () {
      // Mon 2026-11-23, Wed 25, Fri 27 done; today Mon 30 not done yet.
      final log = {20261123: 1, 20261125: 1, 20261127: 1};
      final s = computeStats(h, log, DateTime(2026, 11, 30));
      expect(s.currentStreak, 3);
      expect(s.bestStreak, 3);
      expect(s.totalDone, 3);
    });

    test('a missed due day breaks the streak', () {
      final log = {20261123: 1, 20261127: 1, 20261130: 1};
      final s = computeStats(h, log, DateTime(2026, 11, 30));
      expect(s.currentStreak, 2);
      expect(s.bestStreak, 2);
      // Due days since Nov 2 up to today: 13, done 3.
      expect(s.rate30, closeTo(3 / 13, 1e-9));
    });
  });
}
