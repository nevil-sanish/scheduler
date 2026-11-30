import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

const _alarmsTable = '''CREATE TABLE IF NOT EXISTS alarms(
  id TEXT PRIMARY KEY, minutes INTEGER NOT NULL, label TEXT, days TEXT,
  enabled INTEGER NOT NULL, ringtone TEXT, ringtone_name TEXT, volume REAL NOT NULL,
  vibrate INTEGER NOT NULL, math INTEGER NOT NULL, snooze INTEGER NOT NULL,
  awake_check INTEGER NOT NULL DEFAULT 0)''';

class AppDb {
  AppDb._(this.db);
  final Database db;

  static Future<AppDb> open({String? path, String name = 'scheduler.db'}) async {
    final file = path ?? p.join(await getDatabasesPath(), name);
    final db = await openDatabase(file, version: 6, onUpgrade: (db, from, _) async {
      if (from < 6 && from >= 5) {
        await db.execute('ALTER TABLE alarms ADD COLUMN awake_check INTEGER NOT NULL DEFAULT 0');
      }
      if (from < 5) {
        await db.execute('ALTER TABLE items ADD COLUMN birthday INTEGER NOT NULL DEFAULT 0');
        await db.execute(_alarmsTable);
        // Full re-pull so birthday events get tagged.
        await db.execute("UPDATE calendars SET sync_token = NULL WHERE kind = 'events'");
        // Takeover is now opt-in; before, every item had it on by default.
        await db.execute('UPDATE items SET takeover = 0');
        await db.execute('UPDATE habits SET takeover = 0');
      }
      if (from < 4) {
        // Re-pull task lists so tasks without a due date get the no-date marker.
        await db.execute("UPDATE calendars SET last_sync = NULL WHERE kind = 'tasks'");
      }
      if (from < 3) {
        await db.execute('ALTER TABLE calendars ADD COLUMN read_only INTEGER NOT NULL DEFAULT 0');
        await db.execute('ALTER TABLE habits ADD COLUMN google_event_id TEXT');
      }
      if (from < 2) {
        await db.execute('ALTER TABLE items ADD COLUMN exdates TEXT');
        // Full re-pull so earlier-skipped single-repeat changes arrive.
        await db.execute('UPDATE calendars SET sync_token = NULL');
      }
    }, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE calendars(
        id TEXT PRIMARY KEY, name TEXT NOT NULL, color INTEGER NOT NULL,
        kind TEXT NOT NULL, visible INTEGER NOT NULL DEFAULT 1,
        google_id TEXT, sync_token TEXT, last_sync INTEGER,
        read_only INTEGER NOT NULL DEFAULT 0)''');
      await db.execute('''CREATE TABLE items(
        id TEXT PRIMARY KEY, calendar_id TEXT NOT NULL, type TEXT NOT NULL,
        title TEXT NOT NULL, description TEXT, location TEXT,
        start INTEGER NOT NULL, "end" INTEGER NOT NULL, all_day INTEGER NOT NULL,
        rrule TEXT, reminders TEXT, takeover INTEGER NOT NULL, done INTEGER NOT NULL,
        google_id TEXT, dirty INTEGER NOT NULL, deleted INTEGER NOT NULL,
        updated_at INTEGER NOT NULL, exdates TEXT, birthday INTEGER NOT NULL DEFAULT 0)''');
      await db.execute(_alarmsTable);
      await db.execute('CREATE INDEX items_cal ON items(calendar_id)');
      await db.execute('CREATE INDEX items_google ON items(google_id)');
      // Per-occurrence completion for recurring tasks.
      await db.execute('''CREATE TABLE occurrence_done(
        item_id TEXT NOT NULL, day INTEGER NOT NULL, PRIMARY KEY(item_id, day))''');
      await db.execute('''CREATE TABLE habits(
        id TEXT PRIMARY KEY, name TEXT NOT NULL, color INTEGER NOT NULL,
        weekdays TEXT NOT NULL, target INTEGER NOT NULL, reminder INTEGER,
        takeover INTEGER NOT NULL, archived INTEGER NOT NULL, created_at INTEGER NOT NULL,
        google_event_id TEXT)''');
      await db.execute('''CREATE TABLE habit_log(
        habit_id TEXT NOT NULL, day INTEGER NOT NULL, count INTEGER NOT NULL,
        PRIMARY KEY(habit_id, day))''');
    });
    return AppDb._(db);
  }

  Future<List<SubCalendar>> calendars() async =>
      (await db.query('calendars', orderBy: 'kind, name')).map(SubCalendar.fromMap).toList();

  Future<void> saveCalendar(SubCalendar c) =>
      db.insert('calendars', c.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteCalendar(String id) async {
    await db.transaction((t) async {
      await t.delete('items', where: 'calendar_id = ?', whereArgs: [id]);
      await t.delete('calendars', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// All items including soft-deleted ones (needed for sync).
  Future<List<Item>> allItems() async => (await db.query('items')).map(Item.fromMap).toList();

  Future<Item?> itemByGoogleId(String calendarId, String googleId) async {
    final r = await db.query('items',
        where: 'calendar_id = ? AND google_id = ?', whereArgs: [calendarId, googleId], limit: 1);
    return r.isEmpty ? null : Item.fromMap(r.first);
  }

  Future<void> saveItem(Item i) =>
      db.insert('items', i.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> purgeItem(String id) async {
    await db.delete('items', where: 'id = ?', whereArgs: [id]);
    await db.delete('occurrence_done', where: 'item_id = ?', whereArgs: [id]);
  }

  Future<Set<String>> occurrencesDone() async {
    final r = await db.query('occurrence_done');
    return {for (final m in r) '${m['item_id']}@${m['day']}'};
  }

  Future<void> setOccurrenceDone(String itemId, int day, bool done) async {
    if (done) {
      await db.insert('occurrence_done', {'item_id': itemId, 'day': day},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.delete('occurrence_done', where: 'item_id = ? AND day = ?', whereArgs: [itemId, day]);
    }
  }

  Future<List<Habit>> habits() async =>
      (await db.query('habits', orderBy: 'created_at')).map(Habit.fromMap).toList();

  Future<void> saveHabit(Habit h) =>
      db.insert('habits', h.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteHabit(String id) async {
    await db.delete('habit_log', where: 'habit_id = ?', whereArgs: [id]);
    await db.delete('habits', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Alarm>> alarms() async =>
      (await db.query('alarms', orderBy: 'minutes')).map(Alarm.fromMap).toList();

  Future<void> saveAlarm(Alarm a) =>
      db.insert('alarms', a.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteAlarm(String id) => db.delete('alarms', where: 'id = ?', whereArgs: [id]);

  /// habitId -> (dayKey -> count)
  Future<Map<String, Map<int, int>>> habitLogs() async {
    final out = <String, Map<int, int>>{};
    for (final m in await db.query('habit_log')) {
      (out[m['habit_id'] as String] ??= {})[m['day'] as int] = m['count'] as int;
    }
    return out;
  }

  Future<void> setHabitCount(String habitId, int day, int count) async {
    if (count <= 0) {
      await db.delete('habit_log', where: 'habit_id = ? AND day = ?', whereArgs: [habitId, day]);
    } else {
      await db.insert('habit_log', {'habit_id': habitId, 'day': day, 'count': count},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }
}
