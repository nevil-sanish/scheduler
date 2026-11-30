import 'package:flutter/material.dart';

enum CalendarKind { events, tasks }

enum ItemType { event, task }

class SubCalendar {
  SubCalendar({
    required this.id,
    required this.name,
    required this.color,
    required this.kind,
    this.visible = true,
    this.readOnly = false,
    this.googleId,
    this.syncToken,
    this.lastSync,
  });

  final String id;
  String name;
  int color;
  CalendarKind kind;
  bool visible;

  /// Calendars you can only view in Google (Birthdays, holidays, shared ones).
  bool readOnly;

  /// Google Calendar id (events) or Google Tasks list id (tasks).
  String? googleId;
  String? syncToken;
  DateTime? lastSync;

  Color get colorValue => Color(color);

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'color': color,
        'kind': kind.name,
        'visible': visible ? 1 : 0,
        'read_only': readOnly ? 1 : 0,
        'google_id': googleId,
        'sync_token': syncToken,
        'last_sync': lastSync?.millisecondsSinceEpoch,
      };

  factory SubCalendar.fromMap(Map<String, Object?> m) => SubCalendar(
        id: m['id'] as String,
        name: m['name'] as String,
        color: m['color'] as int,
        kind: CalendarKind.values.byName(m['kind'] as String),
        visible: (m['visible'] as int) == 1,
        readOnly: (m['read_only'] as int? ?? 0) == 1,
        googleId: m['google_id'] as String?,
        syncToken: m['sync_token'] as String?,
        lastSync: _date(m['last_sync']),
      );
}

/// An event or a task. Times are local wall-clock times.
class Item {
  Item({
    required this.id,
    required this.calendarId,
    required this.type,
    required this.title,
    required this.start,
    required this.end,
    this.description = '',
    this.location = '',
    this.allDay = false,
    this.rrule,
    this.reminders = const [10],
    this.takeover = false,
    this.done = false,
    this.googleId,
    this.dirty = true,
    this.deleted = false,
    this.exdates = const [],
    this.birthday = false,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String calendarId;
  ItemType type;
  String title;
  String description;
  String location;
  DateTime start;
  DateTime end;
  bool allDay;

  /// RFC 5545 rule without the `RRULE:` prefix, e.g. `FREQ=WEEKLY;BYDAY=MO,WE`.
  String? rrule;

  /// Minutes before start. 0 means at start.
  List<int> reminders;

  /// When true, a reminder opens the full-screen takeover instead of only a notification.
  bool takeover;
  bool done;
  String? googleId;
  bool dirty;
  bool deleted;

  /// Original start times (ms) of repeats that were moved or cancelled in Google;
  /// the moved ones exist as their own items.
  List<int> exdates;

  /// A Google birthday event (shown or hidden with the Birthdays switch).
  bool birthday;
  DateTime updatedAt;

  Duration get duration => end.difference(start);

  /// A Google task without a due date; kept off the calendar and Today.
  bool get undated => type == ItemType.task && start.year <= noDueDate.year;
  bool get isRecurring => rrule != null && rrule!.isNotEmpty;

  Map<String, Object?> toMap() => {
        'id': id,
        'calendar_id': calendarId,
        'type': type.name,
        'title': title,
        'description': description,
        'location': location,
        'start': start.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
        'all_day': allDay ? 1 : 0,
        'rrule': rrule,
        'reminders': reminders.join(','),
        'takeover': takeover ? 1 : 0,
        'done': done ? 1 : 0,
        'google_id': googleId,
        'dirty': dirty ? 1 : 0,
        'deleted': deleted ? 1 : 0,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'exdates': exdates.join(','),
        'birthday': birthday ? 1 : 0,
      };

  factory Item.fromMap(Map<String, Object?> m) => Item(
        id: m['id'] as String,
        calendarId: m['calendar_id'] as String,
        type: ItemType.values.byName(m['type'] as String),
        title: m['title'] as String,
        description: (m['description'] as String?) ?? '',
        location: (m['location'] as String?) ?? '',
        start: _date(m['start'])!,
        end: _date(m['end'])!,
        allDay: (m['all_day'] as int) == 1,
        rrule: m['rrule'] as String?,
        reminders: _ints(m['reminders'] as String?),
        takeover: (m['takeover'] as int) == 1,
        done: (m['done'] as int) == 1,
        googleId: m['google_id'] as String?,
        dirty: (m['dirty'] as int) == 1,
        deleted: (m['deleted'] as int) == 1,
        exdates: _ints(m['exdates'] as String?),
        birthday: (m['birthday'] as int? ?? 0) == 1,
        updatedAt: _date(m['updated_at']),
      );

  Item copy() => Item.fromMap(toMap());
}

/// One concrete occurrence of an item (recurring items expand to many).
class Occurrence {
  Occurrence(this.item, this.start, this.end);
  final Item item;
  final DateTime start;
  final DateTime end;
}

class Habit {
  Habit({
    required this.id,
    required this.name,
    required this.color,
    this.weekdays = const [1, 2, 3, 4, 5, 6, 7],
    this.targetPerDay = 1,
    this.reminderMinutes,
    this.takeover = false,
    this.archived = false,
    this.googleEventId,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;
  int color;

  /// ISO weekdays (Mon=1 … Sun=7) on which the habit is due.
  List<int> weekdays;
  int targetPerDay;

  /// Minutes after midnight for the daily reminder, or null for none.
  int? reminderMinutes;
  bool takeover;
  bool archived;

  /// Repeating event mirroring this habit in the Google "Habits" calendar.
  String? googleEventId;
  DateTime createdAt;

  Color get colorValue => Color(color);
  bool isDueOn(DateTime day) => weekdays.contains(day.weekday);

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'color': color,
        'weekdays': weekdays.join(','),
        'target': targetPerDay,
        'reminder': reminderMinutes,
        'takeover': takeover ? 1 : 0,
        'archived': archived ? 1 : 0,
        'google_event_id': googleEventId,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Habit.fromMap(Map<String, Object?> m) => Habit(
        id: m['id'] as String,
        name: m['name'] as String,
        color: m['color'] as int,
        weekdays: _ints(m['weekdays'] as String?),
        targetPerDay: m['target'] as int,
        reminderMinutes: m['reminder'] as int?,
        takeover: (m['takeover'] as int) == 1,
        archived: (m['archived'] as int) == 1,
        googleEventId: m['google_event_id'] as String?,
        createdAt: _date(m['created_at']),
      );
}

/// A clock alarm. [days] are ISO weekdays it repeats on; empty means once.
class Alarm {
  Alarm({
    required this.id,
    required this.minutes,
    this.label = '',
    this.days = const [],
    this.enabled = true,
    this.ringtone,
    this.ringtoneName = 'Default alarm',
    this.volume = 0.8,
    this.vibrate = true,
    this.mathTask = true,
    this.snoozeMinutes = 0,
    this.awakeCheckMinutes = 0,
  });

  final String id;

  /// Minutes after midnight.
  int minutes;
  String label;
  List<int> days;
  bool enabled;

  /// Android ringtone URI, or null for the default alarm sound.
  String? ringtone;
  String ringtoneName;
  double volume;
  bool vibrate;

  /// Solve a sum to turn the alarm off.
  bool mathTask;
  int snoozeMinutes;

  /// Minutes after turning off to ask "Are you awake?"; 0 is off.
  int awakeCheckMinutes;

  int get hour => minutes ~/ 60;
  int get minute => minutes % 60;

  /// Next time this alarm rings after [now], or null when it is off.
  DateTime? nextAfter(DateTime now) {
    if (!enabled) return null;
    for (var i = 0; i < 8; i++) {
      final d = DateTime(now.year, now.month, now.day + i, hour, minute);
      if (!d.isAfter(now)) continue;
      if (days.isEmpty || days.contains(d.weekday)) return d;
    }
    return null;
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'minutes': minutes,
        'label': label,
        'days': days.join(','),
        'enabled': enabled ? 1 : 0,
        'ringtone': ringtone,
        'ringtone_name': ringtoneName,
        'volume': volume,
        'vibrate': vibrate ? 1 : 0,
        'math': mathTask ? 1 : 0,
        'snooze': snoozeMinutes,
        'awake_check': awakeCheckMinutes,
      };

  factory Alarm.fromMap(Map<String, Object?> m) => Alarm(
        id: m['id'] as String,
        minutes: m['minutes'] as int,
        label: (m['label'] as String?) ?? '',
        days: _ints(m['days'] as String?),
        enabled: (m['enabled'] as int) == 1,
        ringtone: m['ringtone'] as String?,
        ringtoneName: (m['ringtone_name'] as String?) ?? 'Default alarm',
        volume: (m['volume'] as num).toDouble(),
        vibrate: (m['vibrate'] as int) == 1,
        mathTask: (m['math'] as int) == 1,
        snoozeMinutes: m['snooze'] as int,
        awakeCheckMinutes: (m['awake_check'] as int?) ?? 0,
      );
}

/// Stand-in start for tasks that have no due date.
final noDueDate = DateTime(1970);

/// yyyymmdd key for a local calendar day.
int dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
DateTime fromDayKey(int k) => DateTime(k ~/ 10000, (k ~/ 100) % 100, k % 100);
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime? _date(Object? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int);

List<int> _ints(String? s) =>
    (s == null || s.isEmpty) ? <int>[] : s.split(',').map(int.parse).toList();

const calendarPalette = <int>[
  0xFF4285F4, 0xFF0B8043, 0xFFD50000, 0xFFF4511E, 0xFFF6BF26,
  0xFF33B679, 0xFF039BE5, 0xFF3F51B5, 0xFF7986CB, 0xFF8E24AA,
  0xFFE67C73, 0xFF616161,
];
