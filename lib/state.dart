import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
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
  AppState(this.db) : deviceDb = db;

  /// Calendars, items and habits of the current Google account.
  AppDb db;

  /// Alarms belong to the phone, not to an account.
  final AppDb deviceDb;
  final _uuid = const Uuid();
  static final _timeFmt = DateFormat.jm();

  List<SubCalendar> calendars = [];
  List<Item> items = [];
  List<Habit> habits = [];
  Map<String, Map<int, int>> habitLogs = {};
  Set<String> occurrenceDone = {};
  List<Alarm> alarms = [];

  /// Calendar display switches, as in Google Calendar's drawer.
  bool showBirthdays = true;
  bool showHolidays = true;
  bool showTasksInCalendar = true;

  /// The clock alarm ringing now, if any.
  Alarm? ringing;

  /// The alarm asking "Are you awake?" now, if any.
  Alarm? awakeCheck;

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

  String? get accountEmail => GoogleSync.instance.user?.email;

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
    alarms = await deviceDb.alarms();
    final prefs = await SharedPreferences.getInstance();
    showBirthdays = prefs.getBool('show_birthdays') ?? true;
    showHolidays = prefs.getBool('show_holidays') ?? true;
    showTasksInCalendar = prefs.getBool('show_tasks_calendar') ?? true;
    _taskListOrder = prefs.getStringList('task_list_order') ?? [];
    await _loadSnoozes();
    notifyListeners();
  }

  /// Call once after [load]; [launch] is the notification that started the app.
  Future<void> start(String? launch) async {
    _openSub = Alarms.instance.opened.listen(handleOpened);
    if (launch != null) await handleOpened(launch);
    await reschedule();
    await _loadAccounts();
    if (await GoogleSync.instance.restore() != null) {
      await _useAccountDb();
      unawaited(sync());
    }
  }

  @override
  void dispose() {
    _openSub?.cancel();
    super.dispose();
  }

  // ---- queries ----

  static bool isHolidayCalendar(SubCalendar c) => c.googleId?.contains('#holiday@') ?? false;

  Future<void> setDisplay({bool? birthdays, bool? holidays, bool? tasks}) async {
    final prefs = await SharedPreferences.getInstance();
    if (birthdays != null) await prefs.setBool('show_birthdays', showBirthdays = birthdays);
    if (holidays != null) await prefs.setBool('show_holidays', showHolidays = holidays);
    if (tasks != null) await prefs.setBool('show_tasks_calendar', showTasksInCalendar = tasks);
    await _changed();
  }

  // ---- alarms ----

  Alarm newAlarm() {
    final n = DateTime.now().add(const Duration(hours: 1));
    return Alarm(id: _uuid.v4(), minutes: n.hour * 60);
  }

  Future<void> saveAlarm(Alarm a) async {
    await deviceDb.saveAlarm(a);
    alarms = await deviceDb.alarms();
    await _changed();
  }

  Future<void> deleteAlarm(Alarm a) async {
    await deviceDb.deleteAlarm(a.id);
    alarms = await deviceDb.alarms();
    await _changed();
  }

  /// Stops the ringing alarm. A one-time alarm turns itself off.
  Future<void> stopAlarm({Duration? snooze}) async {
    final a = ringing;
    ringing = null;
    await Alarms.instance.stopSound();
    if (a != null) {
      _snoozes.removeWhere((k, _) => k.startsWith('alarm:${a.id}:') || k.startsWith('awake:${a.id}:'));
      if (snooze != null) {
        final at = DateTime.now().add(snooze);
        _snoozes['alarm:${a.id}:${at.millisecondsSinceEpoch}'] = (at, a.label.isEmpty ? 'Alarm' : a.label);
      } else {
        if (a.awakeCheckMinutes > 0) {
          final at = DateTime.now().add(Duration(minutes: a.awakeCheckMinutes));
          _snoozes['awake:${a.id}:${at.millisecondsSinceEpoch}'] = (at, 'Are you awake?');
        }
        if (a.days.isEmpty) {
          a.enabled = false;
          await deviceDb.saveAlarm(a);
          alarms = await deviceDb.alarms();
        }
      }
    }
    notifyListeners();
    await Alarms.instance.cancelShown();
    await reschedule();
  }

  /// The user answered the awake check in time: the alarm is done.
  Future<void> confirmAwake() async {
    awakeCheck = null;
    notifyListeners();
    await Alarms.instance.cancelShown();
  }

  /// No answer to the awake check: ring the alarm again.
  Future<void> awakeTimedOut() async {
    final a = awakeCheck;
    awakeCheck = null;
    if (a == null) return notifyListeners();
    ringing = a;
    notifyListeners();
    await Alarms.instance.playSound(a);
  }

  SubCalendar? calendar(String id) => calendars.where((c) => c.id == id).firstOrNull;
  Set<String> get visibleCalendarIds => {for (final c in calendars) if (c.visible) c.id};
  List<SubCalendar> get eventCalendars => calendars.where((c) => c.kind == CalendarKind.events).toList();
  /// Task lists in the user's order (new lists go last).
  List<SubCalendar> get taskCalendars {
    final l = calendars.where((c) => c.kind == CalendarKind.tasks).toList();
    int pos(SubCalendar c) {
      final i = _taskListOrder.indexOf(c.id);
      return i < 0 ? 1 << 20 : i;
    }

    l.sort((a, b) => pos(a).compareTo(pos(b)));
    return l;
  }

  List<String> _taskListOrder = [];

  Future<void> reorderTaskLists(List<String> ids) async {
    _taskListOrder = ids;
    await (await SharedPreferences.getInstance()).setStringList('task_list_order', ids);
    notifyListeners();
  }

  List<Occurrence> occurrences(DateTime from, DateTime to, {ItemType? type}) =>
      _occCache.putIfAbsent('${from.millisecondsSinceEpoch}|${to.millisecondsSinceEpoch}|${type?.name}',
          () => _computeOccurrences(from, to, type));

  /// Every occurrence, hidden calendars included (for the assistant).
  List<Occurrence> allOccurrences(DateTime from, DateTime to) => [
        for (final i in items)
          if (!i.deleted && calendar(i.calendarId)?.name != 'Habits') ...occurrencesIn(i, from, to)
      ]..sort((a, b) => a.start.compareTo(b.start));

  List<Occurrence> _computeOccurrences(DateTime from, DateTime to, ItemType? type) {
    final vis = visibleCalendarIds;
    if (!showHolidays) vis.removeAll(calendars.where(isHolidayCalendar).map((c) => c.id));
    final out = <Occurrence>[
      for (final i in items)
        if (vis.contains(i.calendarId) && (type == null || i.type == type) && (showBirthdays || !i.birthday))
          ...occurrencesIn(i, from, to)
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
  /// Deletes a task list here and, when it came from Google, in Google Tasks too.
  Future<void> deleteTaskList(SubCalendar c) async {
    if (c.googleId != null) await GoogleSync.instance.deleteTaskList(c.googleId!);
    await deleteCalendar(c);
  }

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
    for (final a in alarms) {
      final at = a.nextAfter(now);
      if (at == null) continue;
      triggers.add(Trigger(
        id: 'alarm|${a.id}'.hashCode & 0x3FFFFFFF,
        at: at,
        title: a.label.isEmpty ? 'Alarm' : a.label,
        body: _timeFmt.format(at),
        payload: 'alarm:${a.id}:${at.millisecondsSinceEpoch}',
        takeover: true,
        alarm: a,
      ));
    }
    for (final e in _snoozes.entries) {
      final p = e.key.split(':');
      final alarm = p[0] == 'alarm' || p[0] == 'awake' ? alarms.where((a) => a.id == p[1]).firstOrNull : null;
      final req = alarm == null ? _resolve(e.key) : null;
      if (alarm == null && req == null) continue;
      triggers.add(Trigger(
        id: e.key.hashCode & 0x3FFFFFFF,
        at: e.value.$1,
        title: e.value.$2,
        body: p[0] == 'awake' ? 'Tap within 15 seconds' : 'Snoozed',
        payload: e.key,
        takeover: alarm != null || (req!.item?.takeover ?? req.habit!.takeover),
        alarm: alarm,
      ));
    }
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
    if (payload.startsWith('awake:')) {
      final a = alarms.where((x) => x.id == payload.split(':')[1]).firstOrNull;
      if (a == null) return;
      awakeCheck = a;
      notifyListeners();
      return;
    }
    if (payload.startsWith('alarm:')) {
      final id = payload.split(':')[1];
      final a = alarms.where((x) => x.id == id).firstOrNull;
      if (a == null) return;
      // With snooze off, the notification's Snooze button just opens the ring screen.
      if (action == 'snooze' && a.snoozeMinutes > 0) {
        ringing = a;
        return stopAlarm(snooze: Duration(minutes: a.snoozeMinutes));
      }
      ringing = a;
      notifyListeners();
      await Alarms.instance.playSound(a);
      return;
    }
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

  /// Accounts signed in on this phone: email -> (name, photo URL).
  List<({String email, String? name, String? photo})> accounts = [];

  String? get accountPhoto => GoogleSync.instance.user?.photo;

  Future<void> _loadAccounts() async {
    final p = await SharedPreferences.getInstance();
    final raw = jsonDecode(p.getString('accounts') ?? '[]') as List;
    accounts = [
      for (final m in raw.cast<Map<String, dynamic>>())
        (email: m['email'] as String, name: m['name'] as String?, photo: m['photo'] as String?)
    ];
  }

  /// Opens the local database that belongs to the signed-in account. The first
  /// account keeps the original database so nothing is lost on upgrade.
  Future<void> _useAccountDb() async {
    final a = GoogleSync.instance.user;
    if (a == null) return;
    final p = await SharedPreferences.getInstance();
    final dbs = Map<String, String>.from(jsonDecode(p.getString('account_dbs') ?? '{}') as Map);
    final file = dbs[a.email] ??= dbs.isEmpty ? '' : 'scheduler_${a.email.hashCode.toUnsigned(32)}.db';
    await p.setString('account_dbs', jsonEncode(dbs));
    GoogleSync.scope = file.isEmpty ? '' : '${a.email}/';
    accounts.removeWhere((x) => x.email == a.email);
    accounts.insert(0, (email: a.email, name: a.name, photo: a.photo));
    await p.setString('accounts', jsonEncode([
      for (final x in accounts) {'email': x.email, 'name': x.name, 'photo': x.photo}
    ]));
    final target = file.isEmpty ? deviceDb : await AppDb.open(name: file);
    if (!identical(target, db)) {
      if (!identical(db, deviceDb)) await db.db.close();
      db = target;
    }
    await load();
  }

  Future<void> signIn() async {
    await GoogleSync.instance.signIn();
    await _useAccountDb();
    await sync(interactive: true);
  }

  /// Google's account picker; the chosen account's calendars, tasks and habits load.
  Future<void> switchAccount() async {
    await GoogleSync.instance.switchAccount();
    await _useAccountDb();
    await reschedule();
    await sync(interactive: true);
  }

  Future<void> signOut() async {
    await GoogleSync.instance.signOut();
    notifyListeners();
  }

  Timer? _pushDebounce;

  Future<void> sync({bool interactive = false}) async {
    if (syncing || GoogleSync.instance.user == null) return;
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
    if (push && GoogleSync.instance.user != null) {
      _pushDebounce?.cancel();
      _pushDebounce = Timer(const Duration(seconds: 3), () => sync());
    }
  }
}
