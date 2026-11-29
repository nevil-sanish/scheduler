import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'db.dart';
import 'logic/habit_stats.dart';
import 'logic/recurrence.dart';
import 'logic/triggers.dart';
import 'models.dart';
import 'services/alarms.dart';
import 'services/google_sync.dart';

/// What the takeover screen should show.
class TakeoverRequest {
  TakeoverRequest({this.item, this.occurrenceStart, this.habit, this.day});
  final Item? item;
  final DateTime? occurrenceStart;
  final Habit? habit;
  final int? day;
}

class AppState extends ChangeNotifier {
  AppState(this.db);
  final AppDb db;
  final _uuid = const Uuid();

  List<SubCalendar> calendars = [];
  List<Item> items = [];
  List<Habit> habits = [];
  Map<String, Map<int, int>> habitLogs = {};
  Set<String> occurrenceDone = {};

  /// Bumped on every change; screens use it to skip recomputing.
  int version = 0;
  final Map<String, List<Occurrence>> _occCache = {};
  final Map<String, HabitStats> _statsCache = {};

  @override
  void notifyListeners() {
    version++;
    _occCache.clear();
    _statsCache.clear();
    super.notifyListeners();
  }

  bool syncing = false;
  String? lastSyncMessage;
  TakeoverRequest? takeover;

  /// Snoozed reminders survive rescheduling: payload -> (at, title).
  final Map<String, (DateTime, String)> _snoozes = {};

  StreamSubscription<String>? _openSub;

  String? get accountEmail => GoogleSync.instance.account?.email;

  Future<void> load() async {
    calendars = await db.calendars();
    if (calendars.isEmpty) {
      await db.saveCalendar(SubCalendar(
          id: defaultEventsId, name: 'My schedule', color: calendarPalette[0], kind: CalendarKind.events));
      await db.saveCalendar(SubCalendar(
          id: defaultTasksId, name: 'My tasks', color: calendarPalette[1], kind: CalendarKind.tasks));
      calendars = await db.calendars();
    }
    items = (await db.allItems()).where((i) => !i.deleted).toList();
    habits = await db.habits();
    habitLogs = await db.habitLogs();
    occurrenceDone = await db.occurrencesDone();
    await _loadSnoozes();
    notifyListeners();
  }

  /// Call once after [load]; [launch] is the notification that started the app.
  Future<void> start(String? launch) async {
    _openSub = Alarms.instance.opened.listen(handleOpened);
    if (launch != null) await handleOpened(launch);
    await reschedule();
    if (await GoogleSync.instance.restore() != null) {
      notifyListeners();
      unawaited(sync());
    }
  }

  @override
  void dispose() {
    _openSub?.cancel();
    super.dispose();
  }

  // ---- queries ----

  SubCalendar? calendar(String id) => calendars.where((c) => c.id == id).firstOrNull;
  Set<String> get visibleCalendarIds => {for (final c in calendars) if (c.visible) c.id};
  List<SubCalendar> get eventCalendars => calendars.where((c) => c.kind == CalendarKind.events).toList();
  List<SubCalendar> get taskCalendars => calendars.where((c) => c.kind == CalendarKind.tasks).toList();

  List<Occurrence> occurrences(DateTime from, DateTime to, {ItemType? type}) =>
      _occCache.putIfAbsent('${from.millisecondsSinceEpoch}|${to.millisecondsSinceEpoch}|${type?.name}',
          () => _computeOccurrences(from, to, type));

  List<Occurrence> _computeOccurrences(DateTime from, DateTime to, ItemType? type) {
    final vis = visibleCalendarIds;
    final out = <Occurrence>[
      for (final i in items)
        if (vis.contains(i.calendarId) && (type == null || i.type == type)) ...occurrencesIn(i, from, to)
    ]..sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  bool isOccurrenceDone(Occurrence o) => o.item.isRecurring
      ? occurrenceDone.contains('${o.item.id}@${dayKey(o.start)}')
      : o.item.done;

  int habitCount(Habit h, DateTime day) => habitLogs[h.id]?[dayKey(day)] ?? 0;
  HabitStats stats(Habit h) =>
      _statsCache.putIfAbsent(h.id, () => computeStats(h, habitLogs[h.id] ?? const {}, DateTime.now()));

  // ---- calendars ----

  Future<void> saveCalendar(SubCalendar c) async {
    await db.saveCalendar(c);
    calendars = await db.calendars();
    await _changed();
  }

  SubCalendar newCalendar(CalendarKind kind) => SubCalendar(
      id: _uuid.v4(), name: '', color: calendarPalette[calendars.length % calendarPalette.length], kind: kind);

  /// Removes the calendar and its items from this phone only; the Google copy is kept.
  Future<void> deleteCalendar(SubCalendar c) async {
    if (c.googleId != null) await GoogleSync.ignoreRemote(c.googleId!);
    await db.deleteCalendar(c.id);
    calendars = await db.calendars();
    items.removeWhere((i) => i.calendarId == c.id);
    await _changed();
  }

  // ---- items ----

  Item newItem(ItemType type, DateTime start) {
    final cal = (type == ItemType.event ? eventCalendars : taskCalendars).firstOrNull;
    return Item(
      id: _uuid.v4(),
      calendarId: cal?.id ?? '',
      type: type,
      title: '',
      start: start,
      end: type == ItemType.event ? start.add(const Duration(hours: 1)) : start,
      reminders: type == ItemType.event ? const [10] : const [0],
    );
  }

  Future<void> saveItem(Item i) async {
    i
      ..dirty = true
      ..updatedAt = DateTime.now();
    await db.saveItem(i);
    items.removeWhere((x) => x.id == i.id);
    items.add(i);
    await _changed(push: true);
  }

  Future<void> deleteItem(Item i) async {
    items.removeWhere((x) => x.id == i.id);
    if (i.googleId == null) {
      await db.purgeItem(i.id);
    } else {
      await db.saveItem(i
        ..deleted = true
        ..dirty = true
        ..updatedAt = DateTime.now());
    }
    await _changed(push: true);
  }

  Future<void> setDone(Occurrence o, bool done) async {
    if (o.item.isRecurring) {
      await db.setOccurrenceDone(o.item.id, dayKey(o.start), done);
      occurrenceDone = await db.occurrencesDone();
      await _changed();
    } else {
      await saveItem(o.item..done = done);
    }
  }

  /// Moves one occurrence (or a whole one-off item) to [newStart], keeping its length.
  Future<void> rescheduleItem(Item i, DateTime newStart) async {
    final d = i.duration;
    await saveItem(i
      ..start = newStart
      ..end = newStart.add(d));
  }

  // ---- habits ----

  Habit newHabit() => Habit(
      id: _uuid.v4(), name: '', color: calendarPalette[(habits.length + 5) % calendarPalette.length]);

  Future<void> saveHabit(Habit h) async {
    await db.saveHabit(h);
    habits = await db.habits();
    await _changed(push: true);
  }

  Future<void> deleteHabit(Habit h) async {
    if (h.googleEventId != null) await GoogleSync.queueHabitDelete(h.googleEventId!);
    await db.deleteHabit(h.id);
    habits = await db.habits();
    habitLogs.remove(h.id);
    await _changed();
  }

  Future<void> setHabitCount(Habit h, DateTime day, int count) async {
    await db.setHabitCount(h.id, dayKey(day), count);
    habitLogs = await db.habitLogs();
    await _changed();
  }

  Future<void> toggleHabit(Habit h, DateTime day) async {
    final c = habitCount(h, day);
    await setHabitCount(h, day, c >= h.targetPerDay ? 0 : c + 1);
  }

  // ---- alarms and takeover ----

  Future<void> reschedule() async {
    final now = DateTime.now();
    _snoozes.removeWhere((_, v) => !v.$1.isAfter(now));
    await _saveSnoozes();
    final triggers = computeTriggers(
      items: items,
      habits: habits,
      calendarsVisible: visibleCalendarIds,
      occurrencesDone: occurrenceDone,
      habitLogs: habitLogs,
      now: now,
    );
    triggers.addAll([
      for (final e in _snoozes.entries)
        Trigger(
          id: e.key.hashCode & 0x3FFFFFFF,
          at: e.value.$1,
          title: e.value.$2,
          body: 'Snoozed',
          payload: e.key,
          takeover: true,
        ),
    ]);
    triggers.sort((a, b) => a.at.compareTo(b.at));
    try {
      await Alarms.instance.scheduleAll(triggers);
    } catch (e) {
      debugPrint('scheduling failed: $e');
    }
  }

  /// [raw] is `<action>|<payload>` from a notification or the native takeover alarm.
  Future<void> handleOpened(String raw) async {
    final sep = raw.indexOf('|');
    final action = sep < 0 ? 'open' : raw.substring(0, sep);
    final payload = sep < 0 ? raw : raw.substring(sep + 1);
    final req = _resolve(payload);
    if (req == null) return;
    switch (action) {
      case 'done':
        await completeTakeover(req);
      case 'snooze':
        await snooze(req);
      default:
        takeover = req;
        notifyListeners();
    }
  }

  TakeoverRequest? _resolve(String payload) {
    final p = payload.split(':');
    if (p.length != 3) return null;
    if (p[0] == 'item') {
      final item = items.where((i) => i.id == p[1]).firstOrNull;
      final ms = int.tryParse(p[2]);
      if (item == null || ms == null) return null;
      return TakeoverRequest(item: item, occurrenceStart: DateTime.fromMillisecondsSinceEpoch(ms));
    }
    if (p[0] == 'habit') {
      final h = habits.where((x) => x.id == p[1]).firstOrNull;
      if (h == null) return null;
      return TakeoverRequest(habit: h, day: int.tryParse(p[2]));
    }
    return null;
  }

  String _payloadOf(TakeoverRequest r) => r.item != null
      ? 'item:${r.item!.id}:${r.occurrenceStart!.millisecondsSinceEpoch}'
      : 'habit:${r.habit!.id}:${r.day}';

  void openTakeover(TakeoverRequest r) {
    takeover = r;
    notifyListeners();
  }

  Future<void> dismissTakeover() async {
    takeover = null;
    notifyListeners();
    await Alarms.instance.cancelShown();
    await reschedule();
  }

  Future<void> completeTakeover(TakeoverRequest r) async {
    if (r.item != null) {
      final o = Occurrence(r.item!, r.occurrenceStart!, r.occurrenceStart!.add(r.item!.duration));
      if (r.item!.type == ItemType.task) await setDone(o, true);
    } else if (r.habit != null) {
      final day = r.day != null ? fromDayKey(r.day!) : DateTime.now();
      await setHabitCount(r.habit!, day, r.habit!.targetPerDay);
    }
    _snoozes.remove(_payloadOf(r));
    await dismissTakeover();
  }

  Future<void> snooze(TakeoverRequest r, {Duration by = const Duration(minutes: 10)}) async {
    _snoozes[_payloadOf(r)] = (DateTime.now().add(by), r.item?.title ?? r.habit!.name);
    await dismissTakeover();
  }

  Future<void> _loadSnoozes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('snoozes');
    if (raw == null) return;
    final m = jsonDecode(raw) as Map<String, dynamic>;
    _snoozes
      ..clear()
      ..addAll({
        for (final e in m.entries)
          e.key: (DateTime.fromMillisecondsSinceEpoch((e.value as List)[0] as int), e.value[1] as String)
      });
  }

  Future<void> _saveSnoozes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('snoozes', jsonEncode({
      for (final e in _snoozes.entries) e.key: [e.value.$1.millisecondsSinceEpoch, e.value.$2]
    }));
  }

  // ---- Google ----

  Future<void> signIn() async {
    await GoogleSync.instance.signIn();
    notifyListeners();
    await sync(interactive: true);
  }

  Future<void> signOut() async {
    await GoogleSync.instance.signOut();
    notifyListeners();
  }

  Timer? _pushDebounce;

  Future<void> sync({bool interactive = false}) async {
    if (syncing || GoogleSync.instance.account == null) return;
    syncing = true;
    notifyListeners();
    try {
      final r = await GoogleSync.instance.sync(db, interactive: interactive);
      lastSyncMessage = r.toString();
      await load();
      await reschedule();
    } catch (e) {
      lastSyncMessage = 'Sync failed: $e';
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> _changed({bool push = false}) async {
    notifyListeners();
    await reschedule();
    if (push && GoogleSync.instance.account != null) {
      _pushDebounce?.cancel();
      _pushDebounce = Timer(const Duration(seconds: 3), () => sync());
    }
  }
}
