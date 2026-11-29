import 'package:rrule/rrule.dart';

import '../models.dart';

// The rrule package works on UTC values treated as floating wall-clock times,
// so local times are copied field-by-field rather than converted.
DateTime _floating(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day, d.hour, d.minute, d.second);
DateTime _local(DateTime d) => DateTime(d.year, d.month, d.day, d.hour, d.minute, d.second);

/// Occurrences of [item] that overlap [from, to).
List<Occurrence> occurrencesIn(Item item, DateTime from, DateTime to) {
  if (item.deleted) return const [];
  final dur = item.duration;
  final rule = item.isRecurring ? _rule(item.rrule!) : null;
  if (rule == null) {
    // One-off item, or a rule we cannot read: show it once, at its own date.
    final end = item.end.isAfter(item.start) ? item.end : item.start;
    final overlaps = item.start.isBefore(to) && (end.isAfter(from) || item.start == from);
    return overlaps ? [Occurrence(item, item.start, item.end)] : const [];
  }
  final start = _floating(item.start);
  // Start the search early enough to catch occurrences that began before [from]
  // but are still running.
  var after = _floating(from.subtract(dur));
  if (after.isBefore(start)) after = start;
  final before = _floating(to);
  if (!before.isAfter(after)) return const [];
  return rule
      .getInstances(start: start, after: after, includeAfter: true, before: before)
      .map((d) => Occurrence(item, _local(d), _local(d).add(dur)))
      .where((o) => !item.exdates.contains(o.start.millisecondsSinceEpoch))
      .where((o) => o.end.isAfter(from) || o.start == from)
      .toList();
}

final _rules = <String, RecurrenceRule?>{};

/// Parses a Google/RFC 5545 rule. The rrule package rejects some parts Google
/// writes (WKST, date-only UNTIL), so those are normalised first.
RecurrenceRule? _rule(String raw) => _rules.putIfAbsent(raw, () {
      final parts = [
        for (final p in raw.replaceFirst('RRULE:', '').split(';'))
          if (p.isNotEmpty && !p.startsWith('WKST='))
            p.startsWith('UNTIL=') && p.length == 14 ? '${p}T235959Z' : p,
      ];
      try {
        return RecurrenceRule.fromString('RRULE:${parts.join(';')}');
      } on FormatException {
        return null;
      }
    });

/// Human label for the rule types the editor produces.
String describeRule(String? rrule) {
  if (rrule == null || rrule.isEmpty) return 'Does not repeat';
  final parts = {
    for (final p in rrule.split(';'))
      if (p.contains('=')) p.split('=')[0]: p.split('=')[1]
  };
  final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
  final every = interval > 1 ? 'Every $interval ' : 'Every ';
  final unit = switch (parts['FREQ']) {
    'DAILY' => interval > 1 ? 'days' : 'day',
    'WEEKLY' => interval > 1 ? 'weeks' : 'week',
    'MONTHLY' => interval > 1 ? 'months' : 'month',
    'YEARLY' => interval > 1 ? 'years' : 'year',
    _ => '',
  };
  var s = '$every$unit';
  if (parts['BYDAY'] != null) s += ' on ${parts['BYDAY']!.replaceAll(',', ', ')}';
  if (parts['UNTIL'] != null) s += ' until ${parts['UNTIL']!.substring(0, 8)}';
  if (parts['COUNT'] != null) s += ', ${parts['COUNT']} times';
  return s;
}

const weekdayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

/// Builds a rule string. [byDays] are ISO weekdays (1..7), only used for weekly.
String? buildRule({
  required String freq,
  int interval = 1,
  List<int> byDays = const [],
  DateTime? until,
  int? count,
}) {
  if (freq == 'NONE') return null;
  final parts = ['FREQ=$freq'];
  if (interval > 1) parts.add('INTERVAL=$interval');
  if (freq == 'WEEKLY' && byDays.isNotEmpty) {
    parts.add('BYDAY=${(byDays.toList()..sort()).map((d) => weekdayCodes[d - 1]).join(',')}');
  }
  if (until != null) {
    final u = DateTime.utc(until.year, until.month, until.day, 23, 59, 59);
    parts.add('UNTIL=${u.year.toString().padLeft(4, '0')}${_pad2(u.month)}${_pad2(u.day)}T235959Z');
  } else if (count != null) {
    parts.add('COUNT=$count');
  }
  return parts.join(';');
}

String _pad2(int v) => v.toString().padLeft(2, '0');
