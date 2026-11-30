import 'dart:convert';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:googleapis/calendar/v3.dart' as gcal;
import 'package:googleapis/tasks/v1.dart' as gtasks;
import 'package:googleapis_auth/googleapis_auth.dart' show AuthClient;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../db.dart';
import '../models.dart';

/// Web OAuth client from the shared Google Cloud project, passed at build time
/// with --dart-define-from-file=env.json. Only the public client id is used;
/// the client secret never ships in the app.
const webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

const defaultEventsId = 'default-events';
const defaultTasksId = 'default-tasks';

class SyncReport {
  int pushed = 0, pulled = 0, removed = 0;
  final errors = <String>[];
  @override
  String toString() => 'Sent $pushed, received $pulled, removed $removed'
      '${errors.isEmpty ? '' : ' · ${errors.length} error(s): ${errors.first}'}';
}

class GoogleSync {
  GoogleSync._();
  static final instance = GoogleSync._();

  static const scopes = [gcal.CalendarApi.calendarScope, gtasks.TasksApi.tasksScope];
  final _uuid = const Uuid();

  GoogleSignInAccount? account;

  /// The signed-in Google account. Restored from prefs at launch, so opening
  /// the app never shows Google's sign-in sheet.
  ({String email, String? name, String? photo})? user;
  static const _currentKey = 'current_account';
  bool _ready = false;

  bool get configured => webClientId.isNotEmpty;

  static const _ignoredKey = 'ignored_google_calendars';

  /// Prefix for this account's prefs keys; empty for the first account (older installs).
  static String scope = '';

  /// Google calendars/task lists the user removed from the phone; never re-imported.
  static Future<void> ignoreRemote(String googleId) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(scope + _ignoredKey, {...?p.getStringList(scope + _ignoredKey), googleId}.toList());
  }

  static Future<Set<String>> _ignored() async =>
      {...?(await SharedPreferences.getInstance()).getStringList(scope + _ignoredKey)};

  Future<void> init() async {
    if (_ready || !configured) return;
    await GoogleSignIn.instance.initialize(serverClientId: webClientId);
    _ready = true;
  }

  Future<({String email, String? name, String? photo})?> restore() async {
    await init();
    if (!_ready) return null;
    final p = await SharedPreferences.getInstance();
    final email = p.getString(_currentKey);
    if (email != null) {
      final saved = (jsonDecode(p.getString('accounts') ?? '[]') as List)
          .cast<Map<String, dynamic>>()
          .where((m) => m['email'] == email)
          .firstOrNull;
      return user = (email: email, name: saved?['name'] as String?, photo: saved?['photo'] as String?);
    }
    // Installs from before the account was remembered: one silent attempt.
    try {
      final a = await GoogleSignIn.instance.attemptLightweightAuthentication();
      if (a != null) await _remember(a);
    } catch (_) {}
    return user;
  }

  Future<void> _remember(GoogleSignInAccount a) async {
    account = a;
    user = (email: a.email, name: a.displayName, photo: a.photoUrl);
    await (await SharedPreferences.getInstance()).setString(_currentKey, a.email);
  }

  Future<GoogleSignInAccount> signIn() async {
    await init();
    if (!_ready) throw StateError('GOOGLE_WEB_CLIENT_ID was not set at build time');
    final a = await GoogleSignIn.instance.authenticate(scopeHint: scopes);
    await a.authorizationClient.authorizeScopes(scopes);
    await _remember(a);
    return a;
  }

  Future<void> signOut() async {
    account = null;
    user = null;
    await (await SharedPreferences.getInstance()).remove(_currentKey);
    if (_ready) await GoogleSignIn.instance.disconnect();
  }

  /// Signs out of this app only (the account stays on the phone) and shows
  /// Google's account picker, to add or switch to another account.
  Future<GoogleSignInAccount> switchAccount() async {
    await init();
    if (!_ready) throw StateError('GOOGLE_WEB_CLIENT_ID was not set at build time');
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    return signIn();
  }

  Future<AuthClient?> _client({required bool interactive}) async {
    final u = user;
    if (u == null) return null;
    await init();
    final a = account;
    if (a != null) {
      final auth = await a.authorizationClient.authorizationForScopes(scopes) ??
          (interactive ? await a.authorizationClient.authorizeScopes(scopes) : null);
      return auth?.authClient(scopes: scopes);
    }
    // Restored from prefs: ask Android for this account's token directly, without the sign-in sheet.
    final tokens = await GoogleSignInPlatform.instance.clientAuthorizationTokensForScopes(
      ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: scopes,
          userId: null,
          email: u.email,
          promptIfUnauthorized: interactive,
        ),
      ),
    );
    return tokens == null ? null : GoogleSignInClientAuthorization(accessToken: tokens.accessToken).authClient(scopes: scopes);
  }

  /// Deletes a task list and its tasks in Google Tasks.
  Future<void> deleteTaskList(String googleId) async {
    final client = await _client(interactive: true);
    if (client == null) throw 'Not signed in to Google';
    try {
      await gtasks.TasksApi(client).tasklists.delete(googleId);
    } finally {
      client.close();
    }
  }

  Future<SyncReport> sync(AppDb db, {bool interactive = false}) async {
    final report = SyncReport();
    final client = await _client(interactive: interactive);
    if (client == null) {
      report.errors.add('Not signed in to Google');
      return report;
    }
    try {
      final cal = gcal.CalendarApi(client);
      final tasks = gtasks.TasksApi(client);
      await _ensureHabitsCalendar(cal);
      await _linkCalendars(db, cal, tasks, report);
      final calendars = await db.calendars();
      for (final c in calendars.where((c) => c.googleId != null)) {
        try {
          if (c.kind == CalendarKind.events) {
            if (!c.readOnly) await _pushEvents(db, cal, c, report);
            await _pullEvents(db, cal, c, report);
          } else {
            await _pushTasks(db, tasks, c, report);
            await _pullTasks(db, tasks, c, report);
          }
        } catch (e) {
          report.errors.add('${c.name}: $e');
        }
      }
      try {
        await _syncHabits(db, cal, report);
      } catch (e) {
        report.errors.add('Habits: $e');
      }
    } catch (e) {
      report.errors.add('$e');
    } finally {
      client.close();
    }
    return report;
  }

  // ---- calendars and task lists ----

  Future<void> _linkCalendars(
      AppDb db, gcal.CalendarApi cal, gtasks.TasksApi tasks, SyncReport report) async {
    final local = await db.calendars();
    final byGoogle = <String, Object>{
      for (final c in local) if (c.googleId != null) c.googleId!: c,
      for (final id in await _ignored()) id: true,
    };

    final remoteCals = <gcal.CalendarListEntry>[];
    String? page;
    do {
      final r = await cal.calendarList.list(minAccessRole: 'freeBusyReader', pageToken: page);
      remoteCals.addAll(r.items ?? const []);
      page = r.nextPageToken;
    } while (page != null);

    for (final r in remoteCals) {
      if (r.id == null) continue;
      final ro = r.accessRole != 'owner' && r.accessRole != 'writer';
      final known = byGoogle[r.id];
      if (known is SubCalendar) {
        if (known.readOnly != ro) await db.saveCalendar(known..readOnly = ro);
        continue;
      }
      if (known != null) continue;
      final defaultLocal = local.where((c) => c.id == defaultEventsId && c.googleId == null);
      if (r.primary == true && defaultLocal.isNotEmpty) {
        final d = defaultLocal.first..googleId = r.id;
        await db.saveCalendar(d);
        continue;
      }
      await db.saveCalendar(SubCalendar(
        id: _uuid.v4(),
        name: r.summaryOverride ?? r.summary ?? 'Google calendar',
        color: _hex(r.backgroundColor) ?? calendarPalette[0],
        kind: CalendarKind.events,
        readOnly: ro,
        googleId: r.id,
      ));
    }

    final remoteLists = (await tasks.tasklists.list(maxResults: 100)).items ?? const [];
    for (final (i, r) in remoteLists.indexed) {
      if (r.id == null || byGoogle.containsKey(r.id)) continue;
      final defaultLocal = local.where((c) => c.id == defaultTasksId && c.googleId == null);
      if (i == 0 && defaultLocal.isNotEmpty) {
        await db.saveCalendar(defaultLocal.first..googleId = r.id);
        continue;
      }
      await db.saveCalendar(SubCalendar(
        id: _uuid.v4(),
        name: r.title ?? 'Google tasks',
        color: calendarPalette[(i + 3) % calendarPalette.length],
        kind: CalendarKind.tasks,
        googleId: r.id,
      ));
    }

    // Calendars made in the app become Google calendars / task lists.
    for (final c in await db.calendars()) {
      if (c.googleId != null) continue;
      if (c.kind == CalendarKind.events) {
        final created = await cal.calendars.insert(gcal.Calendar(summary: c.name, timeZone: tz.local.name));
        c.googleId = created.id;
      } else {
        final created = await tasks.tasklists.insert(gtasks.TaskList(title: c.name));
        c.googleId = created.id;
      }
      await db.saveCalendar(c);
    }
  }

  // ---- habits ----
  // Each habit is one repeating event in a Google calendar named "Habits".
  // That calendar is kept out of the phone's calendar list so habits don't
  // show twice.

  static const _habitsCalKey = 'habits_calendar_id';
  static const _habitDeletesKey = 'habit_events_to_delete';

  static Future<void> queueHabitDelete(String eventId) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(scope + _habitDeletesKey, [...?p.getStringList(scope + _habitDeletesKey), eventId]);
  }

  Future<String> _ensureHabitsCalendar(gcal.CalendarApi cal) async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString(scope + _habitsCalKey);
    if (id != null) {
      try {
        await cal.calendars.get(id);
      } catch (_) {
        id = null;
      }
    }
    if (id == null) {
      String? page;
      do {
        final r = await cal.calendarList.list(minAccessRole: 'owner', pageToken: page);
        id ??= r.items?.where((c) => c.summary == 'Habits').firstOrNull?.id;
        page = r.nextPageToken;
      } while (page != null && id == null);
      id ??= (await cal.calendars.insert(gcal.Calendar(summary: 'Habits', timeZone: tz.local.name))).id;
      await p.setString(scope + _habitsCalKey, id!);
    }
    await ignoreRemote(id);
    return id;
  }

  gcal.Event _habitEvent(Habit h) {
    final created = dateOnly(h.createdAt);
    final days = (h.weekdays.toList()..sort()).map((d) => const ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'][d - 1]);
    final rule = 'RRULE:FREQ=WEEKLY;BYDAY=${days.join(',')}';
    final start = h.reminderMinutes == null
        ? gcal.EventDateTime(date: DateTime.utc(created.year, created.month, created.day))
        : gcal.EventDateTime(
            dateTime: created.add(Duration(minutes: h.reminderMinutes!)).toUtc(), timeZone: tz.local.name);
    final end = h.reminderMinutes == null
        ? gcal.EventDateTime(date: DateTime.utc(created.year, created.month, created.day + 1))
        : gcal.EventDateTime(
            dateTime: created.add(Duration(minutes: h.reminderMinutes! + 15)).toUtc(), timeZone: tz.local.name);
    return gcal.Event(
      summary: h.name,
      description: h.targetPerDay > 1 ? '${h.targetPerDay} times a day · tracked in Scheduler' : 'Tracked in Scheduler',
      start: start,
      end: end,
      recurrence: [rule],
      transparency: 'transparent',
      reminders: gcal.EventReminders(useDefault: false, overrides: []),
    );
  }

  Future<void> _syncHabits(AppDb db, gcal.CalendarApi cal, SyncReport report) async {
    final calId = await _ensureHabitsCalendar(cal);
    final p = await SharedPreferences.getInstance();
    for (final id in p.getStringList(scope + _habitDeletesKey) ?? const <String>[]) {
      try {
        await cal.events.delete(calId, id);
      } catch (_) {}
    }
    await p.remove(scope + _habitDeletesKey);
    for (final h in await db.habits()) {
      if (h.archived) {
        if (h.googleEventId != null) {
          try {
            await cal.events.delete(calId, h.googleEventId!);
          } catch (_) {}
          await db.saveHabit(h..googleEventId = null);
        }
        continue;
      }
      final ev = _habitEvent(h);
      gcal.Event saved;
      if (h.googleEventId == null) {
        saved = await cal.events.insert(ev, calId);
      } else {
        try {
          saved = await cal.events.update(ev, calId, h.googleEventId!);
        } on gcal.DetailedApiRequestError catch (e) {
          if (e.status != 404 && e.status != 410) rethrow;
          saved = await cal.events.insert(ev, calId);
        }
      }
      if (saved.id != h.googleEventId) await db.saveHabit(h..googleEventId = saved.id);
      report.pushed++;
    }
  }

  // ---- events ----

  gcal.Event _toEvent(Item i) {
    final tzName = tz.local.name;
    gcal.EventDateTime when(DateTime d) => i.allDay
        ? gcal.EventDateTime(date: DateTime.utc(d.year, d.month, d.day))
        : gcal.EventDateTime(dateTime: d.toUtc(), timeZone: tzName);
    return gcal.Event(
      summary: i.title,
      description: i.description,
      location: i.location,
      start: when(i.start),
      end: when(i.allDay && !i.end.isAfter(i.start) ? i.start.add(const Duration(days: 1)) : i.end),
      recurrence: i.isRecurring ? ['RRULE:${i.rrule}'] : <String>[],
      reminders: gcal.EventReminders(
        useDefault: false,
        overrides: [
          for (final m in i.reminders.take(5)) gcal.EventReminder(method: 'popup', minutes: m),
        ],
      ),
    );
  }

  Future<void> _pushEvents(AppDb db, gcal.CalendarApi api, SubCalendar c, SyncReport report) async {
    for (final i in (await db.allItems()).where((i) => i.calendarId == c.id && i.dirty)) {
      if (i.deleted) {
        if (i.googleId != null) {
          try {
            await api.events.delete(c.googleId!, i.googleId!);
          } on gcal.DetailedApiRequestError catch (e) {
            if (e.status != 404 && e.status != 410) rethrow;
          }
        }
        await db.purgeItem(i.id);
        report.pushed++;
        continue;
      }
      final ev = i.googleId == null
          ? await api.events.insert(_toEvent(i), c.googleId!)
          : await api.events.patch(_toEvent(i), c.googleId!, i.googleId!);
      i
        ..googleId = ev.id
        ..dirty = false
        ..updatedAt = ev.updated?.toLocal() ?? DateTime.now();
      await db.saveItem(i);
      report.pushed++;
    }
  }

  Future<void> _pullEvents(AppDb db, gcal.CalendarApi api, SubCalendar c, SyncReport report) async {
    String? page;
    String? nextToken;
    final exceptions = <gcal.Event>[];
    try {
      do {
        final r = await api.events.list(
          c.googleId!,
          syncToken: c.syncToken,
          timeMin: c.syncToken == null ? DateTime.now().subtract(const Duration(days: 180)).toUtc() : null,
          showDeleted: true,
          maxResults: 250,
          pageToken: page,
        );
        for (final ev in r.items ?? const <gcal.Event>[]) {
          if (ev.recurringEventId != null) {
            exceptions.add(ev);
          } else {
            await _applyEvent(db, c, ev, report);
          }
        }
        page = r.nextPageToken;
        nextToken = r.nextSyncToken ?? nextToken;
      } while (page != null);
    } on gcal.DetailedApiRequestError catch (e) {
      if (e.status == 410 && c.syncToken != null) {
        c.syncToken = null;
        await db.saveCalendar(c);
        return _pullEvents(db, api, c, report);
      }
      rethrow;
    }
    // Series masters first, so each moved/cancelled repeat finds its parent.
    for (final ev in exceptions) {
      await _applyException(db, c, ev, report);
    }
    c
      ..syncToken = nextToken ?? c.syncToken
      ..lastSync = DateTime.now();
    await db.saveCalendar(c);
  }

  Future<void> _applyEvent(AppDb db, SubCalendar c, gcal.Event ev, SyncReport report) async {
    if (ev.id == null) return;
    final existing = await db.itemByGoogleId(c.id, ev.id!);
    if (ev.status == 'cancelled') {
      if (existing != null) {
        await db.purgeItem(existing.id);
        report.removed++;
      }
      return;
    }
    if (existing != null && existing.dirty) return;
    final allDay = ev.start?.date != null;
    DateTime read(gcal.EventDateTime? d, DateTime fallback) {
      if (d == null) return fallback;
      if (d.date != null) return DateTime(d.date!.year, d.date!.month, d.date!.day);
      return d.dateTime?.toLocal() ?? fallback;
    }

    final start = read(ev.start, DateTime.now());
    final end = read(ev.end, start.add(const Duration(hours: 1)));
    final rule = ev.recurrence
        ?.firstWhere((r) => r.startsWith('RRULE:'), orElse: () => '')
        .replaceFirst('RRULE:', '');
    final reminders = ev.reminders?.useDefault == false
        ? [for (final o in ev.reminders?.overrides ?? const <gcal.EventReminder>[]) o.minutes ?? 0]
        : (existing?.reminders ?? const [10]);

    final item = existing ?? Item(
      id: _uuid.v4(),
      calendarId: c.id,
      type: ItemType.event,
      title: '',
      start: start,
      end: end,
    );
    item
      ..title = ev.summary ?? '(No title)'
      ..birthday = ev.eventType == 'birthday'
      ..description = ev.description ?? ''
      ..location = ev.location ?? ''
      ..start = start
      ..end = end
      ..allDay = allDay
      ..rrule = (rule == null || rule.isEmpty) ? null : rule
      ..reminders = reminders
      ..googleId = ev.id
      ..dirty = false
      ..deleted = false
      ..updatedAt = ev.updated?.toLocal() ?? DateTime.now();
    await db.saveItem(item);
    report.pulled++;
  }

  /// A single repeat changed in Google: hide it on the series and, unless it was
  /// cancelled, keep the changed copy as its own item.
  Future<void> _applyException(AppDb db, SubCalendar c, gcal.Event ev, SyncReport report) async {
    final parent = await db.itemByGoogleId(c.id, ev.recurringEventId!);
    final o = ev.originalStartTime;
    final original = o?.dateTime?.toLocal() ??
        (o?.date != null ? DateTime(o!.date!.year, o.date!.month, o.date!.day) : null);
    if (parent != null && original != null) {
      final ms = original.millisecondsSinceEpoch;
      if (!parent.exdates.contains(ms)) {
        parent.exdates = [...parent.exdates, ms];
        await db.saveItem(parent);
      }
    }
    await _applyEvent(db, c, ev, report);
    final copy = await db.itemByGoogleId(c.id, ev.id!);
    if (copy != null && copy.rrule != null) await db.saveItem(copy..rrule = null);
  }

  // ---- tasks ----
  // Google Tasks keeps only the due *date* and has no repeat rule, so the time
  // of day and the repeat rule stay local.

  gtasks.Task _toTask(Item i) => gtasks.Task(
        title: i.title,
        notes: i.description,
        due: i.undated ? null : DateTime.utc(i.start.year, i.start.month, i.start.day).toIso8601String(),
        status: i.done ? 'completed' : 'needsAction',
      );

  Future<void> _pushTasks(AppDb db, gtasks.TasksApi api, SubCalendar c, SyncReport report) async {
    for (final i in (await db.allItems()).where((i) => i.calendarId == c.id && i.dirty)) {
      if (i.deleted) {
        if (i.googleId != null) {
          try {
            await api.tasks.delete(c.googleId!, i.googleId!);
          } on gtasks.DetailedApiRequestError catch (e) {
            if (e.status != 404 && e.status != 410) rethrow;
          }
        }
        await db.purgeItem(i.id);
        report.pushed++;
        continue;
      }
      final t = i.googleId == null
          ? await api.tasks.insert(_toTask(i), c.googleId!)
          : await api.tasks.patch(_toTask(i), c.googleId!, i.googleId!);
      i
        ..googleId = t.id
        ..dirty = false
        ..updatedAt = DateTime.tryParse(t.updated ?? '')?.toLocal() ?? DateTime.now();
      await db.saveItem(i);
      report.pushed++;
    }
  }

  Future<void> _pullTasks(AppDb db, gtasks.TasksApi api, SubCalendar c, SyncReport report) async {
    final started = DateTime.now();
    String? page;
    do {
      final r = await api.tasks.list(
        c.googleId!,
        showCompleted: true,
        showDeleted: true,
        showHidden: true,
        maxResults: 100,
        updatedMin: c.lastSync?.toUtc().toIso8601String(),
        pageToken: page,
      );
      for (final t in r.items ?? const <gtasks.Task>[]) {
        if (t.id == null) continue;
        final existing = await db.itemByGoogleId(c.id, t.id!);
        if (t.deleted == true) {
          if (existing != null) {
            await db.purgeItem(existing.id);
            report.removed++;
          }
          continue;
        }
        if (existing != null && existing.dirty) continue;
        final due = DateTime.tryParse(t.due ?? '');
        final keepTime = existing != null && !existing.allDay && !existing.undated;
        final dur = existing?.duration ?? Duration.zero;
        final start = due == null
            ? noDueDate
            : DateTime(due.year, due.month, due.day,
                keepTime ? existing.start.hour : 9, keepTime ? existing.start.minute : 0);
        final item = existing ?? Item(
          id: _uuid.v4(),
          calendarId: c.id,
          type: ItemType.task,
          title: '',
          start: start,
          end: start,
          reminders: const [0],
        );
        item
          ..title = t.title ?? '(No title)'
          ..description = t.notes ?? ''
          ..start = start
          ..end = due == null ? start : start.add(dur)
          ..done = t.status == 'completed'
          ..googleId = t.id
          ..dirty = false
          ..deleted = false
          ..updatedAt = DateTime.tryParse(t.updated ?? '')?.toLocal() ?? DateTime.now();
        await db.saveItem(item);
        report.pulled++;
      }
      page = r.nextPageToken;
    } while (page != null);
    c.lastSync = started;
    await db.saveCalendar(c);
  }
}

int? _hex(String? s) {
  if (s == null || !s.startsWith('#') || s.length != 7) return null;
  return int.tryParse('FF${s.substring(1)}', radix: 16);
}
