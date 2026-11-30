import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import '../state.dart';

/// Gemini-backed assistant that reads and changes the schedule through function calls.
/// The user's own API key is kept in the Android keystore, never in the build.
class Assistant {
  Assistant(this.state, {required this.confirm});
  final AppState state;

  /// Asks the user (in the app, not in chat) to approve a change. Creating never asks.
  final Future<bool> Function(String what) confirm;

  static const _needsOk = {
    'update_item',
    'delete_item',
    'complete_task',
    'update_habit',
    'delete_habit',
    'log_habit',
    'update_alarm',
    'delete_alarm',
    'set_display',
  };

  static const models = ['gemini-3.6-flash', 'gemini-3.5-flash-lite', 'gemini-3.8-flash', 'gemini-2.5-flash'];
  static const _keyName = 'gemini_api_key';
  static const _modelPref = 'gemini_model';
  static const _storage = FlutterSecureStorage();

  static Future<String?> apiKey() => _storage.read(key: _keyName);
  static Future<void> setApiKey(String? k) =>
      (k == null || k.trim().isEmpty) ? _storage.delete(key: _keyName) : _storage.write(key: _keyName, value: k.trim());
  static Future<String> model() async => (await SharedPreferences.getInstance()).getString(_modelPref) ?? models.first;
  static Future<void> setModel(String m) async => (await SharedPreferences.getInstance()).setString(_modelPref, m);

  /// Conversation in Gemini's wire format. Model turns are kept verbatim so
  /// thought signatures go back unchanged.
  final List<Map<String, dynamic>> _contents = [];

  void reset() => _contents.clear();

  Future<String> send(String text) async {
    final key = await apiKey();
    if (key == null) return 'Add your Gemini API key in Settings → Assistant first.';
    final m = await model();
    final mark = _contents.length;
    var ok = false;
    try {
      final r = await _loop(key, m, text);
      ok = r.$2;
      return r.$1;
    } catch (e) {
      return 'I could not reach Gemini. Check your connection and try again.';
    } finally {
      // A failed exchange would leave unmatched function calls that break later turns.
      if (!ok) _contents.removeRange(mark, _contents.length);
    }
  }

  Future<(String, bool)> _loop(String key, String m, String text) async {
    _contents.add({
      'role': 'user',
      'parts': [
        {'text': text},
      ],
    });
    for (var round = 0; round < 8; round++) {
      final res = await http.post(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent'),
        headers: {'Content-Type': 'application/json', 'x-goog-api-key': key},
        body: jsonEncode({
          'systemInstruction': {
            'parts': [
              {'text': _system()},
            ],
          },
          'contents': _contents,
          'tools': [
            {'functionDeclarations': _tools},
          ],
        }),
      );
      if (res.statusCode != 200) return (_apiError(res), false);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final content = (body['candidates'] as List?)?.firstOrNull?['content'] as Map<String, dynamic>?;
      if (content == null) return ('I could not answer that. Try rephrasing.', false);
      final parts = (content['parts'] as List? ?? const []).cast<Map<String, dynamic>>();
      _contents.add({'role': 'model', 'parts': parts});
      final calls = [
        for (final p in parts)
          if (p['functionCall'] != null) p['functionCall'] as Map<String, dynamic>,
      ];
      if (calls.isEmpty) {
        return (parts.map((p) => p['text'] ?? '').join().trim(), true);
      }
      final responses = <Map<String, dynamic>>[];
      for (final c in calls) {
        final name = c['name'] as String;
        Object? result;
        try {
          final args = (c['args'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
          if (_needsOk.contains(name) && !await confirm(_describe(name, args))) {
            result = {'cancelled': true, 'reason': 'The user said no. Do not retry; ask what they want instead.'};
          } else {
            result = await _run(name, args);
          }
        } catch (e) {
          result = {'error': '$e'};
        }
        responses.add({
          'functionResponse': {
            if (c['id'] != null) 'id': c['id'],
            'name': name,
            'response': {'result': result},
          },
        });
      }
      _contents.add({'role': 'user', 'parts': responses});
    }
    return ('That took too many steps. Try a smaller request.', false);
  }

  String _apiError(http.Response r) {
    try {
      final msg = (jsonDecode(r.body)['error']?['message'] as String?) ?? r.reasonPhrase;
      if (r.statusCode == 400 && (msg ?? '').contains('API key')) {
        return 'Your Gemini API key was rejected. Check it in Settings.';
      }
      if (r.statusCode == 429) return 'Gemini rate limit reached. Wait a minute and try again.';
      return 'Gemini error ${r.statusCode}: $msg';
    } catch (_) {
      return 'Gemini error ${r.statusCode}.';
    }
  }

  String _system() {
    final now = DateTime.now();
    return '''
You are the assistant inside Agentic Scheduler, a calendar, tasks, habits and alarms app. You can do anything the user can do by hand. Speak English only.
Now is ${DateFormat('EEEE yyyy-MM-dd HH:mm').format(now)} local time (UTC offset ${now.timeZoneOffset.inMinutes} minutes).
Use the tools to read and change the user's schedule, habits, alarms and display settings. Never invent ids: call get_schedule, list_habits, list_alarms or list_calendars first to find them.
Times you send and receive are local, formatted yyyy-MM-ddTHH:mm. For a request like "tomorrow afternoon", pick a sensible time and say which.
Creating events, tasks, habits and alarms needs no confirmation: just do it. Every edit, completion, log or delete is shown to the user for approval by the app itself, so call the tool directly and never ask "are you sure" in chat. If a tool result says cancelled, accept it and ask what they would like instead.
Work like a careful human assistant:
- Resolve what the user means before acting. To find an item by name use search_items; for "today", "tomorrow", "this week" use get_schedule over that range. If several items match, ask which one in one short question.
- Use sensible defaults: meetings 1 hour, reminders 10 minutes before, tasks without a time are all-day, morning 9:00, afternoon 15:00, evening 19:00, tonight 21:00. Never create an event in the past; move it to the next sensible date.
- Do several steps in one go when asked, for example create three tasks, or move every meeting on Friday.
- Answer questions about the schedule from tool data only, with titles and times, in order. Say when there is nothing.
- After acting, say exactly what changed with title, day and time, for example: Added Dentist on Tuesday 2 Dec at 10 am.
get_schedule and search_items already include hidden calendars; never change calendar visibility unless the user asks to show or hide one.
Items on read-only calendars (birthdays, holidays, shared) cannot be changed.
Your replies are read aloud, so keep them short and plain: one to four sentences, no markdown, no ids, natural times like "10 am".''';
  }

  // ---- tools ----

  static final _tools = [
    {
      'name': 'get_schedule',
      'description': 'List events, tasks and habits between two local dates (end exclusive).',
      'parameters': {
        'type': 'object',
        'properties': {
          'from': {'type': 'string', 'description': 'yyyy-MM-dd'},
          'to': {'type': 'string', 'description': 'yyyy-MM-dd, exclusive'},
        },
        'required': ['from', 'to'],
      },
    },
    {
      'name': 'search_items',
      'description':
          'Find events and tasks whose title, description or location contains the text (case-insensitive). '
          'Returns each item with its next occurrence.',
      'parameters': {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
        },
        'required': ['text'],
      },
    },
    {
      'name': 'list_calendars',
      'description': 'List calendars and task lists with ids and whether they are writable.',
      'parameters': {'type': 'object', 'properties': {}},
    },
    {
      'name': 'create_event',
      'description': 'Create a calendar event.',
      'parameters': {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'start': {'type': 'string', 'description': 'yyyy-MM-ddTHH:mm, or yyyy-MM-dd when all_day'},
          'end': {'type': 'string', 'description': 'yyyy-MM-ddTHH:mm; default one hour after start'},
          'all_day': {'type': 'boolean'},
          'calendar_id': {'type': 'string'},
          'description': {'type': 'string'},
          'location': {'type': 'string'},
          'rrule': {'type': 'string', 'description': 'RFC 5545 rule without RRULE:, e.g. FREQ=WEEKLY;BYDAY=MO'},
          'reminder_minutes': {'type': 'integer', 'description': 'Minutes before start; default 10'},
        },
        'required': ['title', 'start'],
      },
    },
    {
      'name': 'create_task',
      'description': 'Create a task.',
      'parameters': {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'due': {'type': 'string', 'description': 'yyyy-MM-ddTHH:mm or yyyy-MM-dd; omit for a task with no date'},
          'list_id': {'type': 'string'},
          'description': {'type': 'string'},
        },
        'required': ['title'],
      },
    },
    {
      'name': 'update_item',
      'description':
          'Change or reschedule an event or task. For a repeating item only the time of day of the whole '
          'series can change; one occurrence cannot be moved to another day, so tell the user to do that in the app.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'title': {'type': 'string'},
          'start': {'type': 'string', 'description': 'yyyy-MM-ddTHH:mm'},
          'end': {'type': 'string', 'description': 'yyyy-MM-ddTHH:mm; if omitted the length is kept'},
          'description': {'type': 'string'},
          'location': {'type': 'string'},
          'full_screen_reminder': {
            'type': 'boolean',
            'description': 'Show the full-screen reminder instead of a notification',
          },
          'reminder_minutes': {'type': 'integer', 'description': 'Minutes before start'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'delete_item',
      'description':
          'Delete an event or task. For a repeating item this deletes the whole series. Only after the user confirmed.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'complete_task',
      'description': 'Mark a task done or not done. For repeating tasks give the occurrence date.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'date': {'type': 'string', 'description': 'yyyy-MM-dd of the occurrence'},
          'done': {'type': 'boolean'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'create_habit',
      'description': 'Create a habit to track.',
      'parameters': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'weekdays': {
            'type': 'array',
            'items': {'type': 'integer'},
            'description': 'ISO weekdays 1=Mon..7=Sun; default every day',
          },
          'reminder_time': {'type': 'string', 'description': 'HH:mm'},
        },
        'required': ['name'],
      },
    },
    {
      'name': 'list_habits',
      'description': 'List habits with ids, schedule, streak and today\'s progress.',
      'parameters': {'type': 'object', 'properties': {}},
    },
    {
      'name': 'update_habit',
      'description': 'Change a habit.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'name': {'type': 'string'},
          'weekdays': {
            'type': 'array',
            'items': {'type': 'integer'},
            'description': 'ISO weekdays 1=Mon..7=Sun',
          },
          'reminder_time': {'type': 'string', 'description': 'HH:mm, or empty to remove'},
          'target_per_day': {'type': 'integer'},
          'archived': {'type': 'boolean'},
          'full_screen_reminder': {'type': 'boolean'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'delete_habit',
      'description': 'Delete a habit and its history. Only after the user confirmed.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'log_habit',
      'description': 'Set how many times a habit was done on a day (0 to undo, 1 for done).',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'date': {'type': 'string', 'description': 'yyyy-MM-dd; default today'},
          'count': {'type': 'integer', 'description': 'default target per day'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'list_alarms',
      'description': 'List alarms with ids and settings.',
      'parameters': {'type': 'object', 'properties': {}},
    },
    {
      'name': 'create_alarm',
      'description': 'Create an alarm.',
      'parameters': {
        'type': 'object',
        'properties': {
          'time': {'type': 'string', 'description': 'HH:mm, 24-hour'},
          'label': {'type': 'string'},
          'days': {
            'type': 'array',
            'items': {'type': 'integer'},
            'description': 'ISO weekdays 1=Mon..7=Sun; empty for once',
          },
          'enabled': {'type': 'boolean'},
          'volume': {'type': 'number', 'description': '0.05 to 1'},
          'vibrate': {'type': 'boolean'},
          'math_to_stop': {'type': 'boolean', 'description': 'Require solving a sum to turn it off'},
          'snooze_minutes': {'type': 'integer', 'description': '0 for no snooze, 5 or 10'},
          'awake_check_minutes': {
            'type': 'integer',
            'description': 'Ask "Are you awake?" this many minutes after turning off: 0 (off), 2, 3 or 5',
          },
        },
        'required': ['time'],
      },
    },
    {
      'name': 'update_alarm',
      'description': 'Change an alarm, or turn it on or off.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'time': {'type': 'string', 'description': 'HH:mm, 24-hour'},
          'label': {'type': 'string'},
          'days': {
            'type': 'array',
            'items': {'type': 'integer'},
            'description': 'ISO weekdays 1=Mon..7=Sun; empty for once',
          },
          'enabled': {'type': 'boolean'},
          'volume': {'type': 'number', 'description': '0.05 to 1'},
          'vibrate': {'type': 'boolean'},
          'math_to_stop': {'type': 'boolean', 'description': 'Require solving a sum to turn it off'},
          'snooze_minutes': {'type': 'integer', 'description': '5 or 10'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'delete_alarm',
      'description': 'Delete an alarm. Only after the user confirmed.',
      'parameters': {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
        },
        'required': ['id'],
      },
    },
    {
      'name': 'set_display',
      'description': 'Show or hide calendars, task lists, tasks, birthdays or holidays in the calendar.',
      'parameters': {
        'type': 'object',
        'properties': {
          'calendar_id': {'type': 'string', 'description': 'Calendar or task list to show or hide'},
          'visible': {'type': 'boolean', 'description': 'For calendar_id'},
          'tasks': {'type': 'boolean'},
          'birthdays': {'type': 'boolean'},
          'holidays': {'type': 'boolean'},
        },
      },
    },
    {
      'name': 'sync_now',
      'description': 'Sync with Google Calendar and Google Tasks now.',
      'parameters': {'type': 'object', 'properties': {}},
    },
  ];

  static final _fmt = DateFormat("yyyy-MM-dd'T'HH:mm");
  static DateTime _parse(String s) => DateTime.parse(s.trim().replaceFirst(' ', 'T')).toLocal();
  static bool _dateOnly(String s) => !s.contains('T') && !s.contains(' ');

  static String _hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  static int? _minutes(String t) {
    final p = t.trim().split(':');
    if (p.length != 2) return null;
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  DateTime _nextStart(Item i, DateTime now) {
    if (!i.isRecurring) return i.start;
    final o = state
        .allOccurrences(dateOnly(now), dateOnly(now).add(const Duration(days: 366)))
        .where((o) => o.item.id == i.id)
        .firstOrNull;
    return o?.start ?? i.start;
  }

  // A plain sentence for the confirmation dialog; the first line is the title.
  String _describe(String name, Map<String, dynamic> a) {
    String item() => state.items.where((x) => x.id == a['id']).firstOrNull?.title ?? 'this item';
    String habit() => state.habits.where((x) => x.id == a['id']).firstOrNull?.name ?? 'this habit';
    String alarm() {
      final x = state.alarms.where((x) => x.id == a['id']).firstOrNull;
      return x == null ? 'this alarm' : 'the ${_hm(x.minutes)} alarm${x.label.isEmpty ? '' : ' (${x.label})'}';
    }

    String changes(Map<String, String> labels) => [
      for (final e in labels.entries)
        if (a[e.key] != null) '${e.value} → ${a[e.key] is List ? (a[e.key] as List).join(', ') : a[e.key]}',
    ].join('\n');
    switch (name) {
      case 'update_item':
        return 'Change "${item()}"?\n${changes({'title': 'Title', 'start': 'Start', 'end': 'End', 'description': 'Notes', 'location': 'Place', 'reminder_minutes': 'Reminder (min before)', 'full_screen_reminder': 'Full-screen reminder'})}';
      case 'delete_item':
        return 'Delete "${item()}"?';
      case 'complete_task':
        return '${a['done'] == false ? 'Mark as not done' : 'Mark as done'}: "${item()}"${a['date'] != null ? ' on ${a['date']}' : ''}?';
      case 'update_habit':
        return 'Change habit "${habit()}"?\n${changes({'name': 'Name', 'weekdays': 'Days', 'reminder_time': 'Reminder', 'target_per_day': 'Times per day', 'archived': 'Archived', 'full_screen_reminder': 'Full-screen reminder'})}';
      case 'delete_habit':
        return 'Delete habit "${habit()}" and its history?';
      case 'log_habit':
        return 'Log "${habit()}" ${a['count'] ?? 1} time(s)${a['date'] != null ? ' on ${a['date']}' : ' today'}?';
      case 'update_alarm':
        return 'Change ${alarm()}?\n${changes({'time': 'Time', 'label': 'Label', 'days': 'Days', 'enabled': 'On', 'volume': 'Volume', 'vibrate': 'Vibrate', 'math_to_stop': 'Sum to stop', 'snooze_minutes': 'Snooze', 'awake_check_minutes': 'Check if awake'})}';
      case 'delete_alarm':
        return 'Delete ${alarm()}?';
      case 'set_display':
        final cal = a['calendar_id'] == null ? null : state.calendar(a['calendar_id'])?.name;
        final lines = [
          if (cal != null) '$cal → ${a['visible'] == false ? 'hidden' : 'shown'}',
          for (final k in ['tasks', 'birthdays', 'holidays'])
            if (a[k] != null) '$k → ${a[k] == true ? 'shown' : 'hidden'}',
        ];
        return 'Change what the calendar shows?\n${lines.join('\n')}';
    }
    return 'Allow $name?';
  }

  Habit _habit(String id) {
    final h = state.habits.where((h) => h.id == id).firstOrNull;
    if (h == null) throw 'No habit with id $id';
    return h;
  }

  Alarm _applyAlarm(Alarm x, Map<String, dynamic> a) {
    if (a['time'] != null) x.minutes = _minutes(a['time']) ?? x.minutes;
    if (a['label'] != null) x.label = a['label'];
    final days = (a['days'] as List?)?.map((e) => (e as num).toInt()).where((d) => d >= 1 && d <= 7).toList();
    if (days != null) x.days = days..sort();
    if (a['enabled'] != null) x.enabled = a['enabled'] == true;
    if (a['volume'] != null) x.volume = (a['volume'] as num).toDouble().clamp(0.05, 1.0);
    if (a['vibrate'] != null) x.vibrate = a['vibrate'] == true;
    if (a['math_to_stop'] != null) x.mathTask = a['math_to_stop'] == true;
    if (a['snooze_minutes'] != null) {
      final m = (a['snooze_minutes'] as num).toInt();
      x.snoozeMinutes = m <= 0 ? 0 : (m <= 5 ? 5 : 10);
    }
    if (a['awake_check_minutes'] != null) {
      final m = (a['awake_check_minutes'] as num).toInt();
      x.awakeCheckMinutes = const [0, 2, 3, 5].contains(m) ? m : 0;
    }
    return x;
  }

  Item _find(String id) {
    final i = state.items.where((x) => x.id == id && !x.deleted).firstOrNull;
    if (i == null) throw 'No item with id $id';
    if (state.calendar(i.calendarId)?.readOnly ?? false) throw 'That item is on a read-only calendar';
    return i;
  }

  String _writable(String? id, CalendarKind kind) {
    final pool = state.calendars.where((c) => c.kind == kind && !c.readOnly);
    final hit = pool.where((c) => c.id == id).firstOrNull ?? pool.firstOrNull;
    if (hit == null) throw 'No writable ${kind == CalendarKind.events ? 'calendar' : 'task list'}';
    return hit.id;
  }

  Future<Object?> _run(String name, Map<String, dynamic> a) async {
    switch (name) {
      case 'get_schedule':
        final from = dateOnly(_parse(a['from']));
        final to = dateOnly(_parse(a['to']));
        return {
          'items': [
            for (final o in state.allOccurrences(from, to))
              {
                'id': o.item.id,
                'type': o.item.type.name,
                'title': o.item.title,
                'start': o.item.allDay ? DateFormat('yyyy-MM-dd').format(o.start) : _fmt.format(o.start),
                if (o.item.type == ItemType.event && !o.item.allDay) 'end': _fmt.format(o.end),
                if (o.item.type == ItemType.task) 'done': state.isOccurrenceDone(o),
                if (o.item.isRecurring) 'repeats': o.item.rrule,
                if (o.item.location.isNotEmpty) 'location': o.item.location,
                'calendar': state.calendar(o.item.calendarId)?.name,
                if (state.calendar(o.item.calendarId)?.readOnly ?? false) 'read_only': true,
                if (!(state.calendar(o.item.calendarId)?.visible ?? true)) 'hidden_calendar': true,
              },
          ],
          'habits_due': [
            for (var d = from; d.isBefore(to); d = d.add(const Duration(days: 1)))
              for (final h in state.habits.where((h) => !h.archived && h.isDueOn(d)))
                {
                  'date': DateFormat('yyyy-MM-dd').format(d),
                  'name': h.name,
                  'done': state.habitCount(h, d) >= h.targetPerDay,
                },
          ],
        };
      case 'search_items':
        final q = (a['text'] as String).toLowerCase().trim();
        final now = DateTime.now();
        final hits = state.items.where(
          (i) =>
              !i.deleted &&
              (i.title.toLowerCase().contains(q) ||
                  i.description.toLowerCase().contains(q) ||
                  i.location.toLowerCase().contains(q)),
        );
        return [
          for (final i in hits.take(25))
            {
              'id': i.id,
              'type': i.type.name,
              'title': i.title,
              if (i.undated) 'date': 'none' else 'start': _fmt.format(_nextStart(i, now)),
              if (i.isRecurring) 'repeats': i.rrule,
              if (i.type == ItemType.task) 'done': i.done,
              'calendar': state.calendar(i.calendarId)?.name,
            },
        ];
      case 'list_calendars':
        return [
          for (final c in state.calendars)
            {'id': c.id, 'name': c.name, 'kind': c.kind.name, 'writable': !c.readOnly, 'visible': c.visible},
        ];
      case 'create_event':
        final allDay = a['all_day'] == true || _dateOnly(a['start']);
        final start = allDay ? dateOnly(_parse(a['start'])) : _parse(a['start']);
        final end = a['end'] != null
            ? _parse(a['end'])
            : start.add(allDay ? const Duration(days: 1) : const Duration(hours: 1));
        final i = state.newItem(ItemType.event, start)
          ..calendarId = _writable(a['calendar_id'], CalendarKind.events)
          ..title = a['title']
          ..allDay = allDay
          ..end = allDay && !end.isAfter(start) ? start.add(const Duration(days: 1)) : end
          ..description = a['description'] ?? ''
          ..location = a['location'] ?? ''
          ..rrule = (a['rrule'] as String?)?.replaceFirst('RRULE:', '')
          ..reminders = [(a['reminder_minutes'] as num?)?.toInt() ?? 10];
        await state.saveItem(i);
        return {'id': i.id, 'created': true};
      case 'create_task':
        final raw = a['due'] as String?;
        final due = raw == null || raw.trim().isEmpty ? null : _parse(raw);
        final i =
            state.newItem(
                ItemType.task,
                due == null
                    ? noDueDate
                    : _dateOnly(raw!)
                    ? DateTime(due.year, due.month, due.day, 9)
                    : due,
              )
              ..calendarId = _writable(a['list_id'], CalendarKind.tasks)
              ..title = a['title']
              ..description = a['description'] ?? '';
        if (due == null) {
          i
            ..allDay = true
            ..end = i.start
            ..rrule = null;
        }
        await state.saveItem(i);
        return {'id': i.id, 'created': true};
      case 'update_item':
        final i = _find(a['id']).copy();
        final len = i.duration;
        if (a['title'] != null) i.title = a['title'];
        if (a['description'] != null) i.description = a['description'];
        if (a['location'] != null) i.location = a['location'];
        if (a['start'] != null) {
          final ns = _parse(a['start']);
          // Keep a series anchored on its first date so earlier repeats stay put.
          i.start = i.isRecurring ? DateTime(i.start.year, i.start.month, i.start.day, ns.hour, ns.minute) : ns;
          i.end = i.start.add(len);
        }
        if (a['end'] != null && !i.isRecurring) i.end = _parse(a['end']);
        if (i.type == ItemType.task) i.end = i.start;
        if (a['full_screen_reminder'] != null) i.takeover = a['full_screen_reminder'] == true;
        if (a['reminder_minutes'] != null) i.reminders = [(a['reminder_minutes'] as num).toInt()];
        await state.saveItem(i);
        return {'updated': true};
      case 'delete_item':
        await state.deleteItem(_find(a['id']));
        return {'deleted': true};
      case 'complete_task':
        final i = _find(a['id']);
        var start = i.start;
        if (i.isRecurring) {
          if (a['date'] == null) throw 'date is required for a repeating task';
          final d = dateOnly(_parse(a['date']));
          final o = state.allOccurrences(d, d.add(const Duration(days: 1))).where((o) => o.item.id == i.id).firstOrNull;
          if (o == null) throw 'That task does not occur on ${a['date']}';
          start = o.start;
        }
        await state.setDone(Occurrence(i, start, start), a['done'] != false);
        return {'done': a['done'] != false};
      case 'create_habit':
        final h = state.newHabit()..name = a['name'];
        final days = (a['weekdays'] as List?)?.map((e) => (e as num).toInt()).where((d) => d >= 1 && d <= 7).toList();
        if (days != null && days.isNotEmpty) h.weekdays = days;
        final t = a['reminder_time'] as String?;
        if (t != null && t.contains(':')) {
          final p = t.split(':');
          h.reminderMinutes = int.parse(p[0]) * 60 + int.parse(p[1]);
        }
        await state.saveHabit(h);
        return {'id': h.id, 'created': true};
      case 'list_habits':
        final today = dateOnly(DateTime.now());
        return [
          for (final h in state.habits)
            {
              'id': h.id,
              'name': h.name,
              'weekdays': h.weekdays,
              'target_per_day': h.targetPerDay,
              if (h.reminderMinutes != null) 'reminder_time': _hm(h.reminderMinutes!),
              'archived': h.archived,
              'full_screen_reminder': h.takeover,
              'today': state.habitCount(h, today),
              'streak': state.stats(h).currentStreak,
            },
        ];
      case 'update_habit':
        final h = _habit(a['id']);
        if (a['name'] != null) h.name = a['name'];
        final days = (a['weekdays'] as List?)?.map((e) => (e as num).toInt()).where((d) => d >= 1 && d <= 7).toList();
        if (days != null && days.isNotEmpty) h.weekdays = days;
        if (a['reminder_time'] != null) h.reminderMinutes = _minutes(a['reminder_time']);
        if (a['target_per_day'] != null) h.targetPerDay = (a['target_per_day'] as num).toInt().clamp(1, 99);
        if (a['archived'] != null) h.archived = a['archived'] == true;
        if (a['full_screen_reminder'] != null) h.takeover = a['full_screen_reminder'] == true;
        await state.saveHabit(h);
        return {'updated': true};
      case 'delete_habit':
        await state.deleteHabit(_habit(a['id']));
        return {'deleted': true};
      case 'log_habit':
        final h = _habit(a['id']);
        final d = a['date'] == null ? dateOnly(DateTime.now()) : dateOnly(_parse(a['date']));
        final c = (a['count'] as num?)?.toInt() ?? h.targetPerDay;
        await state.setHabitCount(h, d, c);
        return {'count': c};
      case 'list_alarms':
        return [
          for (final x in state.alarms)
            {
              'id': x.id,
              'time': _hm(x.minutes),
              'label': x.label,
              'days': x.days,
              'enabled': x.enabled,
              'volume': x.volume,
              'vibrate': x.vibrate,
              'math_to_stop': x.mathTask,
              'snooze_minutes': x.snoozeMinutes,
              'awake_check_minutes': x.awakeCheckMinutes,
              'sound': x.ringtoneName,
            },
        ];
      case 'create_alarm':
        final x = _applyAlarm(state.newAlarm(), a);
        await state.saveAlarm(x);
        return {'id': x.id, 'created': true};
      case 'update_alarm':
        final x = state.alarms.where((x) => x.id == a['id']).firstOrNull;
        if (x == null) throw 'No alarm with id ${a['id']}';
        await state.saveAlarm(_applyAlarm(x, a));
        return {'updated': true};
      case 'delete_alarm':
        final x = state.alarms.where((x) => x.id == a['id']).firstOrNull;
        if (x == null) throw 'No alarm with id ${a['id']}';
        await state.deleteAlarm(x);
        return {'deleted': true};
      case 'set_display':
        if (a['calendar_id'] != null) {
          final c = state.calendar(a['calendar_id']);
          if (c == null) throw 'No calendar with id ${a['calendar_id']}';
          await state.saveCalendar(c..visible = a['visible'] != false);
        }
        await state.setDisplay(birthdays: a['birthdays'], holidays: a['holidays'], tasks: a['tasks']);
        return {'updated': true};
      case 'sync_now':
        await state.sync(interactive: false);
        return {'synced': true};
    }
    throw 'Unknown tool $name';
  }
}
