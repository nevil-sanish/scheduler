import 'package:intl/intl.dart';

import '../models.dart';
import 'recurrence.dart';

class Trigger {
  Trigger({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.payload,
    required this.takeover,
    this.alarm,
  });
  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// `item:<id>:<occurrenceStartMs>` or `habit:<id>:<dayKey>`.
  final String payload;
  final bool takeover;

  /// Set for clock alarms: they ring with their own sound until dismissed.
  final Alarm? alarm;
}

/// Android caps pending alarms per app (~500), so only the nearest [limit]
/// triggers inside [window] are scheduled; the app reschedules on every launch,
/// change and sync.
List<Trigger> computeTriggers({
  required List<Item> items,
  required List<Habit> habits,
  required Set<String> calendarsVisible,
  required Set<String> occurrencesDone,
  required Map<String, Map<int, int>> habitLogs,
  required DateTime now,
  Duration window = const Duration(days: 21),
  int limit = 150,
}) {
  final out = <Trigger>[];
  final horizon = now.add(window);
  final time = DateFormat.jm();

  for (final item in items) {
    if (item.deleted || item.reminders.isEmpty) continue;
    if (!calendarsVisible.contains(item.calendarId)) continue;
    if (item.type == ItemType.task && item.done && !item.isRecurring) continue;
    final maxLead = item.reminders.reduce((a, b) => a > b ? a : b);
    for (final o in occurrencesIn(item, now, horizon.add(Duration(minutes: maxLead)))) {
      if (item.type == ItemType.task && occurrencesDone.contains('${item.id}@${dayKey(o.start)}')) {
        continue;
      }
      for (final lead in item.reminders) {
        final at = o.start.subtract(Duration(minutes: lead));
        if (!at.isAfter(now) || at.isAfter(horizon)) continue;
        final when = item.allDay ? 'Today' : time.format(o.start);
        out.add(Trigger(
          id: _id('${item.id}|${o.start.millisecondsSinceEpoch}|$lead'),
          at: at,
          title: item.title,
          body: lead == 0 ? 'Now · $when' : 'In ${_lead(lead)} · $when',
          payload: 'item:${item.id}:${o.start.millisecondsSinceEpoch}',
          takeover: item.takeover,
        ));
      }
    }
  }

  for (final h in habits) {
    if (h.archived || h.reminderMinutes == null) continue;
    for (var d = dateOnly(now); !d.isAfter(horizon); d = DateTime(d.year, d.month, d.day + 1)) {
      if (!h.isDueOn(d)) continue;
      if ((habitLogs[h.id]?[dayKey(d)] ?? 0) >= h.targetPerDay) continue;
      final at = d.add(Duration(minutes: h.reminderMinutes!));
      if (!at.isAfter(now)) continue;
      out.add(Trigger(
        id: _id('habit|${h.id}|${dayKey(d)}'),
        at: at,
        title: h.name,
        body: 'Habit check-in',
        payload: 'habit:${h.id}:${dayKey(d)}',
        takeover: h.takeover,
      ));
    }
  }

  out.sort((a, b) => a.at.compareTo(b.at));
  return out.length > limit ? out.sublist(0, limit) : out;
}

String _lead(int m) {
  if (m % 1440 == 0) return '${m ~/ 1440} d';
  if (m % 60 == 0) return '${m ~/ 60} h';
  return '$m min';
}

/// Stable positive 31-bit id (FNV-1a) so the same trigger keeps its id.
int _id(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h & 0x7FFFFFFF;
}
