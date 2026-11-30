import 'package:flutter/material.dart';

import 'about_screen.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/alarms.dart';
import '../services/assistant.dart';
import '../services/google_sync.dart';
import '../state.dart';
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  bool? _overlay;
  bool? _exact;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final o = await Alarms.instance.canOverlay();
    final e = await Alarms.instance.canExact();
    if (mounted) {
      setState(() {
        _overlay = o;
        _exact = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final email = s.accountEmail;
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Text(
        t,
        style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          header('Google account'),
          if (!GoogleSync.instance.configured)
            const ListTile(
              leading: Icon(Icons.error_outline),
              title: Text('Google sign-in is not configured in this build'),
              subtitle: Text('Build with --dart-define-from-file=env.json (see README).'),
            )
          else if (email == null)
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text('Sign in with Google'),
              subtitle: const Text('Sync with Google Calendar and Google Tasks'),
              onTap: () async {
                try {
                  await s.signIn();
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sign-in failed: $e')));
                  }
                }
              },
            )
          else ...[
            ListTile(
              leading: const Icon(Icons.account_circle),
              title: Text(email),
              subtitle: Text(s.syncing ? 'Syncing…' : (s.lastSyncMessage ?? 'Signed in')),
              trailing: IconButton(
                icon: const Icon(Icons.sync),
                onPressed: s.syncing ? null : () => s.sync(interactive: true),
              ),
            ),
            ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: s.signOut),
          ],
          header('Calendars'),
          SwitchListTile(
            secondary: const Icon(Icons.check_circle_outline),
            title: const Text('Show tasks in calendar'),
            value: s.showTasksInCalendar,
            onChanged: (v) => s.setDisplay(tasks: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.cake_outlined),
            title: const Text('Birthdays'),
            value: s.showBirthdays,
            onChanged: (v) => s.setDisplay(birthdays: v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.celebration_outlined),
            title: const Text('Holidays'),
            value: s.showHolidays,
            onChanged: (v) => s.setDisplay(holidays: v),
          ),
          for (final c in s.eventCalendars)
            ListTile(
              leading: CircleAvatar(radius: 10, backgroundColor: c.colorValue),
              title: Text(c.name),
              subtitle: Text(
                [
                  c.kind == CalendarKind.events ? 'Events' : 'Tasks',
                  if (c.googleId != null) 'Google',
                  if (!c.visible) 'Hidden',
                ].join(' · '),
              ),
              trailing: Switch(value: c.visible, onChanged: (v) => s.saveCalendar(c..visible = v)),
              onTap: () => _editCalendar(context, c),
            ),
          Wrap(
            spacing: 8,
            children: [
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Calendar'),
                onPressed: () => _editCalendar(context, s.newCalendar(CalendarKind.events)),
              ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Task list'),
                onPressed: () => _editCalendar(context, s.newCalendar(CalendarKind.tasks)),
              ),
            ],
          ),
          header('About'),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About, support and legal'),
          subtitle: const Text('Developer, Buy a coffee, UPI, privacy, terms, refunds'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutScreen())),
        ),
        header('Assistant'),
          const _AssistantSettings(),
          header('Alarms and screen takeover'),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Notifications'),
            subtitle: const Text('Allow notifications so reminders can ring'),
            onTap: Alarms.instance.requestBasicPermissions,
          ),
          ListTile(
            leading: const Icon(Icons.lock_clock),
            title: const Text('Full-screen on the lock screen'),
            subtitle: const Text('Android 14+: allow "Full screen notifications" for Scheduler'),
            onTap: Alarms.instance.requestFullScreen,
          ),
          ListTile(
            leading: Icon(Icons.open_in_new, color: _overlay == false ? Colors.orange : null),
            title: const Text('Take over an unlocked screen'),
            subtitle: Text(
              _overlay == true
                  ? 'Allowed'
                  : 'Needs "Display over other apps". Without it you get a heads-up alert while using the phone.',
            ),
            onTap: () => Alarms.instance.openOverlaySettings(),
          ),
          ListTile(
            leading: Icon(Icons.alarm, color: _exact == false ? Colors.orange : null),
            title: const Text('Exact alarms'),
            subtitle: Text(_exact == true ? 'Allowed' : 'Not allowed: reminders may be late'),
            onTap: Alarms.instance.requestExact,
          ),
          ListTile(
            leading: const Icon(Icons.battery_saver),
            title: const Text('Battery optimisation'),
            subtitle: const Text('Exclude Scheduler so the phone maker does not kill alarms'),
            onTap: Alarms.instance.openBatterySettings,
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow),
            title: const Text('Test the takeover screen'),
            onTap: () {
              final now = DateTime.now();
              final o = s.occurrences(dateOnly(now), dateOnly(now).add(const Duration(days: 1))).firstOrNull;
              if (o != null) {
                s.openTakeover(TakeoverRequest(item: o.item, occurrenceStart: o.start));
              } else if (s.habits.isNotEmpty) {
                s.openTakeover(TakeoverRequest(habit: s.habits.first, day: dayKey(now)));
              } else {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Add an item for today first')));
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _editCalendar(BuildContext context, SubCalendar c) async {
    final s = context.read<AppState>();
    final exists = s.calendars.any((x) => x.id == c.id);
    final name = TextEditingController(text: c.name);
    var color = c.color;
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(
            exists
                ? 'Edit ${c.kind == CalendarKind.events ? 'calendar' : 'task list'}'
                : 'New ${c.kind == CalendarKind.events ? 'calendar' : 'task list'}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in calendarPalette)
                    GestureDetector(
                      onTap: () => set(() => color = p),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: Color(p),
                        child: color == p ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                      ),
                    ),
                ],
              ),
              if (exists && c.googleId != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    c.kind == CalendarKind.tasks
                        ? 'Renaming only changes this phone. Deleting also deletes the list in Google Tasks.'
                        : 'Renaming and deleting only change this phone; the Google copy stays.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          actions: [
            if (exists)
              TextButton(
                onPressed: () async {
                  final list = c.kind == CalendarKind.tasks;
                  if (await confirm(
                      d,
                      'Delete "${c.name}"?',
                      list && c.googleId != null
                          ? 'The list and its tasks are deleted here and in Google Tasks.'
                          : 'Its items are removed from this phone.')) {
                    try {
                      list ? await s.deleteTaskList(c) : await s.deleteCalendar(c);
                    } catch (e) {
                      if (d.mounted) {
                        ScaffoldMessenger.of(d).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
                      }
                      return;
                    }
                    if (d.mounted) Navigator.pop(d);
                  }
                },
                child: const Text('Delete'),
              ),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) return;
                await s.saveCalendar(
                  c
                    ..name = name.text.trim()
                    ..color = color,
                );
                if (d.mounted) Navigator.pop(d);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssistantSettings extends StatefulWidget {
  const _AssistantSettings();
  @override
  State<_AssistantSettings> createState() => _AssistantSettingsState();
}

class _AssistantSettingsState extends State<_AssistantSettings> {
  bool _hasKey = false;
  String _model = Assistant.models.first;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final k = await Assistant.apiKey();
    final m = await Assistant.model();
    if (!mounted) return;
    setState(() {
      _hasKey = k != null;
      _model = m;
    });
  }

  Future<void> _editKey() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Gemini API key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Create a free key at aistudio.google.com/apikey. It is stored encrypted on this phone only.'),
            TextField(
              controller: c,
              obscureText: true,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'API key'),
            ),
          ],
        ),
        actions: [
          if (_hasKey) TextButton(onPressed: () => Navigator.pop(d, ''), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (v == null) return;
    await Assistant.setApiKey(v);
    await _load();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        leading: const Icon(Icons.key),
        title: const Text('Gemini API key'),
        subtitle: Text(_hasKey ? 'Saved' : 'Not set: the assistant needs your own key'),
        onTap: _editKey,
      ),
      ListTile(
        leading: const Icon(Icons.auto_awesome),
        title: const Text('Model'),
        subtitle: Text(_model),
        onTap: () async {
          final m = await showDialog<String>(
            context: context,
            builder: (d) => SimpleDialog(
              title: const Text('Gemini model'),
              children: [
                for (final m in Assistant.models)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(d, m),
                    child: Text(
                      m + (m == Assistant.models.first ? ' (recommended)' : m.contains('lite') ? ' (fastest)' : ''),
                      style: TextStyle(fontWeight: m == _model ? FontWeight.bold : null),
                    ),
                  ),
              ],
            ),
          );
          if (m == null) return;
          await Assistant.setModel(m);
          setState(() => _model = m);
        },
      ),
    ],
  );
}
