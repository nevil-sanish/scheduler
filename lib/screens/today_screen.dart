import 'package:flutter/material.dart';

import 'about_screen.dart';
import 'settings_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'account_button.dart';
import 'alarms_screen.dart';
import 'assistant_screen.dart';
import 'habits_screen.dart';
import 'widgets.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final now = DateTime.now();
    final today = dateOnly(now);
    final occ = s.occurrences(today, today.add(const Duration(days: 1)));
    final events = occ.where((o) => o.item.type == ItemType.event).toList();
    final tasks = occ.where((o) => o.item.type == ItemType.task).toList();
    final habits = s.habits.where((h) => !h.archived && h.isDueOn(today)).toList();

    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
    );

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        actions: [
          IconButton(
            tooltip: 'About, support and legal',
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutScreen())),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
          const AccountButton(),
        ],
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_greeting(now.hour)),
            Text(
              DateFormat.MMMMEEEEd().format(now),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              _Summary(
                upcoming: events.where((o) => o.end.isAfter(now)).length,
                openTasks: s.items
                        .where((i) => i.type == ItemType.task && !i.isRecurring && !i.done && !i.deleted)
                        .length +
                    tasks.where((o) => o.item.isRecurring && !s.isOccurrenceDone(o)).length,
                openHabits: habits.where((h) => s.habitCount(h, today) < h.targetPerDay).length,
              ),
              _NextUp(next: events.where((o) => !o.item.allDay && o.start.isAfter(now)).firstOrNull),
              const _AlarmCard(),
              header('Schedule'),
              if (events.isEmpty) const ListTile(title: Text('No events today')),
              for (final o in events) OccurrenceTile(o),
              header('Tasks'),
              if (tasks.isEmpty) const ListTile(title: Text('No tasks due today')),
              for (final o in tasks) OccurrenceTile(o),
              if (habits.isNotEmpty) header('Habits'),
              for (final h in habits) HabitRow(h, day: today),
            ],
          ),
          // Assistant sits over the list at the bottom, beside the New button.
          Positioned(
            left: 16,
            right: 88,
            bottom: 16,
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              elevation: 3,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantScreen())),
                child: const SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      SizedBox(width: 18),
                      Icon(Icons.auto_awesome, size: 20),
                      SizedBox(width: 10),
                      Expanded(child: Text('Ask the assistant', overflow: TextOverflow.ellipsis)),
                      Icon(Icons.mic_none),
                      SizedBox(width: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New',
        child: const Icon(Icons.add),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (c) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.event),
                  title: const Text('Event'),
                  onTap: () {
                    Navigator.pop(c);
                    openEditor(
                      context,
                      s.newItem(ItemType.event, DateTime(now.year, now.month, now.day, now.hour + 1)),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.task_alt),
                  title: const Text('Task'),
                  onTap: () {
                    Navigator.pop(c);
                    openEditor(context, s.newItem(ItemType.task, DateTime(now.year, now.month, now.day, now.hour + 1)));
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.local_fire_department),
                  title: const Text('Habit'),
                  onTap: () {
                    Navigator.pop(c);
                    openHabitEditor(context, s.newHabit());
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _greeting(int h) => h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');

/// Big counts: events still to come today, open tasks, habits left today.
class _Summary extends StatelessWidget {
  const _Summary({required this.upcoming, required this.openTasks, required this.openHabits});
  final int upcoming;
  final int openTasks;
  final int openHabits;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    Widget cell(int n, String label, IconData icon, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(color: c.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 6),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: n.toDouble()),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Text('${v.round()}',
                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, height: 1.1, color: c.onSurface)),
              ),
              Text(label, style: TextStyle(fontSize: 12.5, color: c.onSurfaceVariant)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(children: [
        cell(upcoming, 'events left', Icons.event, c.primary),
        const SizedBox(width: 10),
        cell(openTasks, 'open tasks', Icons.check_circle_outline, Colors.teal),
        const SizedBox(width: 10),
        cell(openHabits, 'habits left', Icons.local_fire_department, Colors.deepOrange),
      ]),
    );
  }
}

/// The next timed event today and when it starts.
class _NextUp extends StatelessWidget {
  const _NextUp({required this.next});
  final Occurrence? next;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final o = next;
    final mins = o == null ? 0 : o.start.difference(DateTime.now()).inMinutes;
    final inText = mins < 60 ? 'in $mins min' : 'in ${mins ~/ 60} h ${mins % 60} min';
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      color: c.primaryContainer,
      child: ListTile(
        leading: Icon(Icons.schedule, color: c.onPrimaryContainer),
        title: Text(o == null ? 'Nothing else scheduled today' : o.item.title,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, color: c.onPrimaryContainer)),
        subtitle: o == null
            ? null
            : Text('${DateFormat.jm().format(o.start)} · $inText',
                style: TextStyle(color: c.onPrimaryContainer.withValues(alpha: 0.8))),
        onTap: o == null ? null : () => openEditor(context, o.item),
      ),
    );
  }
}

/// Next alarm, and the way into the Alarms page.
class _AlarmCard extends StatelessWidget {
  const _AlarmCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final now = DateTime.now();
    final next = s.alarms.map((a) => a.nextAfter(now)).whereType<DateTime>().fold<DateTime?>(
        null, (b, d) => b == null || d.isBefore(b) ? d : b);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: ListTile(
        leading: const Icon(Icons.alarm),
        title: Text(next == null ? 'Set an alarm' : 'Alarm ${DateFormat('EEE h:mm a').format(next)}'),
        subtitle: Text(next == null ? 'Any number of alarms, with a sum to stop them' : ringsIn(next)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlarmsScreen())),
      ),
    );
  }
}
