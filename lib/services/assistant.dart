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
  Assistant(this.state);
  final AppState state;

  static const models = ['gemini-3.5-flash-lite', 'gemini-3.6-flash', 'gemini-3.8-flash', 'gemini-2.5-flash'];
  static const _keyName = 'gemini_api_key';
  static const _modelPref = 'gemini_model';
  static const _storage = FlutterSecureStorage();

  static Future<String?> apiKey() => _storage.read(key: _keyName);
  static Future<void> setApiKey(String? k) =>
      (k == null || k.trim().isEmpty) ? _storage.delete(key: _keyName) : _storage.write(key: _keyName, value: k.trim());
  static Future<String> model() async =>
      (await SharedPreferences.getInstance()).getString(_modelPref) ?? models.first;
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
        {'text': text}
      ]
    });
    for (var round = 0; round < 8; round++) {
      final res = await http.post(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent'),
        headers: {'Content-Type': 'application/json', 'x-goog-api-key': key},
        body: jsonEncode({
          'systemInstruction': {
            'parts': [
              {'text': _system()}
            ]
          },
          'contents': _contents,
          'tools': [
            {'functionDeclarations': _tools}
          ],
        }),
      );
      if (res.statusCode != 200) return (_apiError(res), false);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final content = (body['candidates'] as List?)?.firstOrNull?['content'] as Map<String, dynamic>?;
      if (content == null) return ('I could not answer that. Try rephrasing.', false);
      final parts = (content['parts'] as List? ?? const []).cast<Map<String, dynamic>>();
      _contents.add({'role': 'model', 'parts': parts});
      final calls = [for (final p in parts) if (p['functionCall'] != null) p['functionCall'] as Map<String, dynamic>];
      if (calls.isEmpty) {
        return (parts.map((p) => p['text'] ?? '').join().trim(), true);
      }
      final responses = <Map<String, dynamic>>[];
      for (final c in calls) {
        final name = c['name'] as String;
        Object? result;
        try {
          result = await _run(name, (c['args'] as Map?)?.cast<String, dynamic>() ?? const {});
        } catch (e) {
          result = {'error': '$e'};
        }
        responses.add({
          'functionResponse': {
            if (c['id'] != null) 'id': c['id'],
            'name': name,
            'response': {'result': result}
          }
        });
      }
      _contents.add({'role': 'user', 'parts': responses});
    }
    return ('That took too many steps. Try a smaller request.', false);
  }

  String _apiError(http.Response r) {
    try {
      final msg = (jsonDecode(r.body)['error']?['message'] as String?) ?? r.reasonPhrase;
      if (r.statusCode == 400 && (msg ?? '').contains('API key')) return 'Your Gemini API key was rejected. Check it in Settings.';
      if (r.statusCode == 429) return 'Gemini rate limit reached. Wait a minute and try again.';
      return 'Gemini error ${r.statusCode}: $msg';
    } catch (_) {
      return 'Gemini error ${r.statusCode}.';
    }
  }

  String _system() {
    final now = DateTime.now();
    return '''
You are the assistant inside Scheduler, a calendar, tasks and habits app. Speak English only.
Now is ${DateFormat('EEEE yyyy-MM-dd HH:mm').format(now)} local time (UTC offset ${now.timeZoneOffset.inMinutes} minutes).
Use the tools to read and change the user's schedule. Never invent item ids: call get_schedule first to find them.
Times you send and receive are local, formatted yyyy-MM-ddTHH:mm. For a request like "tomorrow afternoon", pick a sensible time and say which.
Before deleting anything, ask the user to confirm in the conversation, then delete only after they agree.
Items on read-only calendars (birthdays, holidays, shared) cannot be changed.
Your replies are read aloud, so keep them short and plain: one to three sentences, no markdown, no lists of ids.''';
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
          'due': {'type': 'string', 'description': 'yyyy-MM-ddTHH:mm or yyyy-MM-dd'},
          'list_id': {'type': 'string'},
          'description': {'type': 'string'},
        },
        'required': ['title', 'due'],
      },
    },
    {
      'name': 'update_item',
      'description': 'Change or reschedule an event or task. For a repeating item only the time of day of the whole '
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
        },
        'required': ['id'],
      },
    },
    {
      'name': 'delete_item',
      'description': 'Delete an event or task. For a repeating item this deletes the whole series. Only after the user confirmed.',
      'parameters': {
        'type': 'object',
        'properties': {'id': {'type': 'string'}},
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
            'description': 'ISO weekdays 1=Mon..7=Sun; default every day'
          },
          'reminder_time': {'type': 'string', 'description': 'HH:mm'},
        },
        'required': ['name'],
      },
    },
  ];

  static final _fmt = DateFormat("yyyy-MM-dd'T'HH:mm");
  static DateTime _parse(String s) => DateTime.parse(s.trim().replaceFirst(' ', 'T')).toLocal();
  static bool _dateOnly(String s) => !s.contains('T') && !s.contains(' ');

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
            for (final o in state.occurrences(from, to))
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
              }
          ],
          'habits_due': [
            for (var d = from; d.isBefore(to); d = d.add(const Duration(days: 1)))
              for (final h in state.habits.where((h) => !h.archived && h.isDueOn(d)))
                {'date': DateFormat('yyyy-MM-dd').format(d), 'name': h.name, 'done': state.habitCount(h, d) >= h.targetPerDay}
          ],
        };
      case 'list_calendars':
        return [
          for (final c in state.calendars)
            {'id': c.id, 'name': c.name, 'kind': c.kind.name, 'writable': !c.readOnly, 'visible': c.visible}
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
        final due = _parse(a['due']);
        final i = state.newItem(ItemType.task, _dateOnly(a['due']) ? DateTime(due.year, due.month, due.day, 9) : due)
          ..calendarId = _writable(a['list_id'], CalendarKind.tasks)
          ..title = a['title']
          ..description = a['description'] ?? '';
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
          final o = state.occurrences(d, d.add(const Duration(days: 1))).where((o) => o.item.id == i.id).firstOrNull;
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
    }
    throw 'Unknown tool $name';
  }
}
