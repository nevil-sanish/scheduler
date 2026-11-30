import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/alarms.dart';
import '../state.dart';
import 'permissions.dart';
import 'widgets.dart';

const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

String alarmTime(BuildContext context, Alarm a) =>
    MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay(hour: a.hour, minute: a.minute));

String alarmRepeat(Alarm a) {
  if (a.days.isEmpty) return 'Once';
  if (a.days.length == 7) return 'Every day';
  final s = [...a.days]..sort();
  if (s.join() == '12345') return 'Weekdays';
  if (s.join() == '67') return 'Weekends';
  return s.map((d) => DateFormat.E().format(DateTime(2024, 1, d))).join(', ');
}

/// "Rings in 7 h 20 min" for the next alarm.
String ringsIn(DateTime at) {
  final d = at.difference(DateTime.now());
  final h = d.inHours, m = d.inMinutes % 60;
  if (h >= 24) return 'Rings ${DateFormat('EEE h:mm a').format(at)}';
  return 'Rings in ${h > 0 ? '$h h ' : ''}$m min';
}

class AlarmsScreen extends StatelessWidget {
  const AlarmsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final now = DateTime.now();
    final next = s.alarms
        .map((a) => a.nextAfter(now))
        .whereType<DateTime>()
        .fold<DateTime?>(null, (best, d) => best == null || d.isBefore(best) ? d : best);
    return Scaffold(
      appBar: AppBar(title: const Text('Alarms')),
      body: s.alarms.isEmpty
          ? const EmptyHint(Icons.alarm, 'No alarms yet. Tap + to add one.')
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
              children: [
                if (next != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: Text(ringsIn(next), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
                for (final a in s.alarms) _AlarmCard(a),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New alarm',
        onPressed: () async {
          await ensureAlarmPermissions(context);
          if (context.mounted) await openAlarmEditor(context, s.newAlarm());
        },
        child: const Icon(Icons.add_alarm),
      ),
    );
  }
}

class _AlarmCard extends StatelessWidget {
  const _AlarmCard(this.a);
  final Alarm a;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final on = a.enabled;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openAlarmEditor(context, a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      alarmTime(context, a),
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w500,
                        color: on ? scheme.onSurface : scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    Text(
                      [if (a.label.isNotEmpty) a.label, alarmRepeat(a), if (a.mathTask) 'Math to stop'].join(' · '),
                      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Switch(value: on, onChanged: (v) => s.saveAlarm(a..enabled = v)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openAlarmEditor(BuildContext context, Alarm a) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlarmEditor(alarm: Alarm.fromMap(a.toMap()))));

class AlarmEditor extends StatefulWidget {
  const AlarmEditor({super.key, required this.alarm});
  final Alarm alarm;
  @override
  State<AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<AlarmEditor> {
  Alarm get a => widget.alarm;
  late final _label = TextEditingController(text: a.label);

  int _sample = 0;

  // Plays the alarm for a few seconds at the chosen volume.
  Future<void> _playSample() async {
    final mine = ++_sample;
    await Alarms.instance.stopSound();
    await Alarms.instance.playSound(widget.alarm);
    await Future<void>.delayed(const Duration(seconds: 3));
    if (mine == _sample) await Alarms.instance.stopSound();
  }

  @override
  void dispose() {
    _sample++;
    Alarms.instance.stopSound();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final exists = s.alarms.any((x) => x.id == a.id);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(exists ? 'Edit alarm' : 'New alarm'),
        actions: [
          if (exists)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await s.deleteAlarm(a);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          TextButton(
            onPressed: () async {
              a
                ..label = _label.text.trim()
                ..enabled = true;
              await s.saveAlarm(a);
              final at = a.nextAfter(DateTime.now());
              if (!context.mounted) return;
              Navigator.pop(context);
              if (at != null) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ringsIn(at))));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: a.hour, minute: a.minute),
                );
                if (t != null) setState(() => a.minutes = t.hour * 60 + t.minute);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: Text(alarmTime(context, a), style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w300)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var d = 1; d <= 7; d++)
                  _DayToggle(
                    label: _dayLetters[d - 1],
                    on: a.days.contains(d),
                    onTap: () => setState(() {
                      a.days = a.days.contains(d) ? (a.days.toList()..remove(d)) : [...a.days, d];
                    }),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(alarmRepeat(a), style: TextStyle(color: scheme.onSurfaceVariant)),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _label,
              decoration: const InputDecoration(labelText: 'Label', prefixIcon: Icon(Icons.label_outline)),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.music_note_outlined),
            title: const Text('Sound'),
            subtitle: Text(a.ringtoneName),
            onTap: () async {
              final r = await Alarms.instance.pickRingtone(a.ringtone);
              if (r != null) {
                setState(
                  () => a
                    ..ringtone = r.$1
                    ..ringtoneName = r.$2,
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.volume_up_outlined),
            title: const Text('Volume'),
            subtitle: Slider(
              value: a.volume,
              min: 0.05,
              onChanged: (v) => setState(() => a.volume = v),
              onChangeEnd: (_) => _playSample(),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.vibration),
            title: const Text('Vibrate'),
            value: a.vibrate,
            onChanged: (v) => setState(() => a.vibrate = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.calculate_outlined),
            title: const Text('Solve a sum to turn off'),
            subtitle: const Text('Makes sure you are awake'),
            value: a.mathTask,
            onChanged: (v) => setState(() => a.mathTask = v),
          ),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Check if awake'),
            subtitle: const Text('Asks "Are you awake?" later. No tap within 15 seconds and the alarm rings again.'),
            isThreeLine: true,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Off')),
                ButtonSegment(value: 2, label: Text('2 min')),
                ButtonSegment(value: 3, label: Text('3 min')),
                ButtonSegment(value: 5, label: Text('5 min')),
              ],
              selected: {a.awakeCheckMinutes},
              onSelectionChanged: (v) => setState(() => a.awakeCheckMinutes = v.first),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.snooze),
            title: const Text('Snooze'),
            trailing: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Off')),
                ButtonSegment(value: 5, label: Text('5 min')),
                ButtonSegment(value: 10, label: Text('10 min')),
              ],
              selected: {a.snoozeMinutes},
              onSelectionChanged: (v) => setState(() => a.snoozeMinutes = v.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: SizedBox(
              height: 52,
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('Preview', style: TextStyle(fontSize: 16)),
                onPressed: () async {
                  _sample++;
                  await Alarms.instance.stopSound();
                  await Alarms.instance.playSound(a);
                  if (!context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => AlarmRingScreen(alarm: a, preview: true),
                    ),
                  );
                  await Alarms.instance.stopSound();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayToggle extends StatelessWidget {
  const _DayToggle({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkResponse(
      onTap: onTap,
      radius: 24,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? scheme.primary : Colors.transparent,
          border: Border.all(color: on ? scheme.primary : scheme.outlineVariant),
        ),
        child: Text(
          label,
          style: TextStyle(fontWeight: FontWeight.w600, color: on ? scheme.onPrimary : scheme.onSurface),
        ),
      ),
    );
  }
}

/// Full-screen ringing alarm. With the math task on, the sum must be solved to turn it off.
class AlarmRingScreen extends StatefulWidget {
  const AlarmRingScreen({super.key, required this.alarm, this.preview = false});
  final Alarm alarm;

  /// Opened from the editor: turning off or snoozing just closes it.
  final bool preview;
  @override
  State<AlarmRingScreen> createState() => _AlarmRingScreenState();
}

class _AlarmRingScreenState extends State<AlarmRingScreen> {
  final _rnd = Random();
  late (String, int) _q = _question();
  final _answer = TextEditingController();
  bool _solving = false;
  bool _wrong = false;
  late final Timer _clock;

  (String, int) _question() {
    final a = 12 + _rnd.nextInt(78), b = 12 + _rnd.nextInt(78);
    if (_rnd.nextBool()) return ('$a + $b', a + b);
    final c = 3 + _rnd.nextInt(7), d = 11 + _rnd.nextInt(19);
    return ('$c × $d', c * d);
  }

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    _answer.dispose();
    super.dispose();
  }

  void _check() {
    if (int.tryParse(_answer.text.trim()) == _q.$2) {
      _stop();
    } else {
      setState(() {
        _wrong = true;
        _q = _question();
        _answer.clear();
      });
    }
  }

  void _stop({Duration? snooze}) {
    if (widget.preview) {
      Navigator.pop(context);
    } else {
      context.read<AppState>().stopAlarm(snooze: snooze);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alarm;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: widget.preview,
      child: Scaffold(
        backgroundColor: scheme.primaryContainer,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                Icon(Icons.alarm, size: 40, color: scheme.onPrimaryContainer),
                Text(
                  DateFormat.jm().format(DateTime.now()),
                  style: TextStyle(fontSize: 72, fontWeight: FontWeight.w300, color: scheme.onPrimaryContainer),
                ),
                if (a.label.isNotEmpty) Text(a.label, style: TextStyle(fontSize: 22, color: scheme.onPrimaryContainer)),
                const Spacer(),
                if (_solving) ...[
                  Text(
                    _wrong ? 'Not quite. Try this one:' : 'Solve to turn off',
                    style: TextStyle(color: scheme.onPrimaryContainer),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_q.$1} = ?',
                    style: TextStyle(fontSize: 40, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _answer,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 28),
                    decoration: const InputDecoration(filled: true, border: OutlineInputBorder()),
                    onSubmitted: (_) => _check(),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      onPressed: _check,
                      child: const Text('Turn off', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                ] else
                  SizedBox(
                    width: double.infinity,
                    height: 64,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.alarm_off),
                      label: const Text('Turn off', style: TextStyle(fontSize: 20)),
                      onPressed: () => a.mathTask ? setState(() => _solving = true) : _stop(),
                    ),
                  ),
                if (a.snoozeMinutes > 0) const SizedBox(height: 12),
                if (a.snoozeMinutes > 0)
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.snooze),
                      label: Text('Snooze ${a.snoozeMinutes} min', style: const TextStyle(fontSize: 18)),
                      onPressed: () => _stop(snooze: Duration(minutes: a.snoozeMinutes)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Are you awake?" after an alarm was turned off. No tap within 15 seconds rings the alarm again.
class AwakeCheckScreen extends StatefulWidget {
  const AwakeCheckScreen({super.key, required this.alarm, this.preview = false});
  final Alarm alarm;
  final bool preview;
  @override
  State<AwakeCheckScreen> createState() => _AwakeCheckScreenState();
}

class _AwakeCheckScreenState extends State<AwakeCheckScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 15))
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed) _timeout();
    })
    ..forward();

  void _timeout() {
    if (widget.preview) {
      Navigator.pop(context);
    } else {
      context.read<AppState>().awakeTimedOut();
    }
  }

  void _awake() {
    _c.stop();
    if (widget.preview) {
      Navigator.pop(context);
    } else {
      context.read<AppState>().confirmAwake();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: widget.preview,
      child: Scaffold(
        backgroundColor: scheme.tertiaryContainer,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                Text(
                  'Are you awake?',
                  style: TextStyle(fontSize: 34, fontWeight: FontWeight.w600, color: scheme.onTertiaryContainer),
                ),
                const SizedBox(height: 24),
                AnimatedBuilder(
                  animation: _c,
                  builder: (_, _) => SizedBox(
                    width: 120,
                    height: 120,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox.expand(
                          child: CircularProgressIndicator(
                            value: 1 - _c.value,
                            strokeWidth: 8,
                            color: scheme.tertiary,
                            backgroundColor: scheme.surface.withValues(alpha: 0.4),
                          ),
                        ),
                        Text(
                          '${(15 * (1 - _c.value)).ceil()}',
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w600,
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Tap the button, or the alarm rings again.', style: TextStyle(color: scheme.onTertiaryContainer)),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 72,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check, size: 28),
                    label: const Text("I'm awake", style: TextStyle(fontSize: 22)),
                    onPressed: _awake,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
