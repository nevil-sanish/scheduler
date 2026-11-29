import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/alarms.dart';
import '../services/assistant.dart';
import '../state.dart';
import 'permissions.dart';

/// Shows the introduction once, the first time the app opens.
Future<void> maybeShowOnboarding(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool('onboarded') ?? false) return;
  if (!context.mounted) return;
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const OnboardingScreen()));
  await prefs.setBool('onboarded', true);
  await prefs.setBool('permissions_asked', true);
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> with WidgetsBindingObserver {
  final _pages = PageController();
  final _key = TextEditingController();
  int _page = 0;
  PermissionStatus? _perm;
  static const _count = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    _key.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final p = await PermissionStatus.read();
    if (mounted) setState(() => _perm = p);
  }

  Future<void> _next() async {
    if (_page == 3 && _key.text.trim().isNotEmpty) await Assistant.setApiKey(_key.text);
    if (_page == _count - 1) {
      if (mounted) Navigator.pop(context);
      return;
    }
    _pages.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Skip')),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _page = i),
                children: [_welcome(), _google(), _permissions(), _assistant(), _ready()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Row(
                children: [
                  for (var i = 0; i < _count; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(right: 6),
                      width: i == _page ? 20 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? scheme.primary : scheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _next,
                    style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
                    child: Text(_page == _count - 1 ? 'Get started' : 'Next'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _frame(IconData icon, String title, String body, [List<Widget> extra = const []]) {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      children: [
        const SizedBox(height: 24),
        CircleAvatar(
          radius: 36,
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(icon, size: 36, color: Theme.of(context).colorScheme.onPrimaryContainer),
        ),
        const SizedBox(height: 24),
        Text(title, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Text(body, style: t.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 20),
        ...extra,
      ],
    );
  }

  Widget _feature(IconData i, String title, String sub) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(i, color: Theme.of(context).colorScheme.primary),
    title: Text(title),
    subtitle: Text(sub),
  );

  Widget _welcome() => _frame(
    Icons.auto_awesome,
    'Welcome to Agentic Scheduler',
    'Your calendar, tasks, habits and alarms in one place.',
    [
      _feature(Icons.calendar_month, 'Google Calendar', 'Two-way sync with all your calendars'),
      _feature(Icons.check_circle_outline, 'Google Tasks', 'Your task lists, with or without dates'),
      _feature(Icons.local_fire_department, 'Habits', 'Saved as repeating events in a separate "Habits" calendar'),
      _feature(Icons.alarm, 'Alarms', 'Any number, with ringtone, volume, repeat and a sum to turn off'),
      _feature(Icons.mic_none, 'Assistant', 'Ask it to add, move or change anything for you'),
    ],
  );

  Widget _google() {
    final s = context.watch<AppState>();
    final email = s.accountEmail;
    return _frame(
      Icons.sync,
      'Sync with Google',
      'Sign in to bring in your Google Calendar events and Google Tasks. Changes sync both ways. You can add more accounts later.',
      [
        if (email != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary),
            title: Text('Signed in as $email'),
          )
        else
          FilledButton.tonalIcon(
            onPressed: () async {
              try {
                await s.signIn();
              } catch (e) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sign-in failed: $e')));
              }
            },
            icon: const Icon(Icons.login),
            label: const Text('Sign in with Google'),
          ),
      ],
    );
  }

  Widget _row(bool? ok, IconData icon, String title, String why, Future<void> Function() onTap) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(why),
    trailing: ok == true
        ? Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary)
        : FilledButton.tonal(
            onPressed: () async {
              await onTap();
              _refresh();
            },
            child: const Text('Allow'),
          ),
  );

  Widget _permissions() {
    final p = _perm;
    return _frame(
      Icons.notifications_active_outlined,
      'Permissions',
      'These let reminders and alarms reach you on time. You can change them later in Android settings.',
      [
        _row(
          null,
          Icons.notifications_none,
          'Notifications',
          'Reminders for events, tasks and habits',
          Alarms.instance.requestBasicPermissions,
        ),
        _row(
          p?.overlay,
          Icons.open_in_new,
          'Display over other apps',
          'Shows the alarm and reminder screen on top',
          Alarms.instance.openOverlaySettings,
        ),
        _row(
          p?.battery,
          Icons.battery_saver,
          'Ignore battery optimisation',
          'Stops Android from delaying alarms',
          Alarms.instance.requestIgnoreBattery,
        ),
        _row(p?.exact, Icons.alarm, 'Alarms and reminders', 'Rings at the exact minute', Alarms.instance.requestExact),
      ],
    );
  }

  Widget _assistant() => _frame(
    Icons.mic_none,
    'Assistant (optional)',
    'The assistant can create, change and delete events, tasks, habits and alarms when you ask. It uses your own Gemini API key, stored only on this phone. Get one free at aistudio.google.com.',
    [
      TextField(
        controller: _key,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'Gemini API key', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 8),
      const Text('Leave empty to skip. You can add it later in Settings.'),
    ],
  );

  Widget _ready() => _frame(
    Icons.celebration_outlined,
    "You're all set",
    'Reminders arrive as quiet notifications. Turn on the full-screen reminder for any event, task or habit when you want it to take over the screen.',
  );
}
