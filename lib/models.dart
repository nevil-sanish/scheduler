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
    this.takeover = true,
    this.done = false,
    this.googleId,
    this.dirty = true,
    this.deleted = false,
    this.exdates = const [],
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
    this.takeover = true,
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
