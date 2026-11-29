import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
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
    final next = occ.where((o) => o.end.isAfter(now) && !(o.item.type == ItemType.task && s.isOccurrenceDone(o)));

    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        );

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 84,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_greeting(now.hour)),
          Text(DateFormat.MMMMEEEEd().format(now),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Assistant',
            icon: const Icon(Icons.auto_awesome),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantScreen())),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          _Progress(
            tasksDone: tasks.where(s.isOccurrenceDone).length,
            tasksTotal: tasks.length,
            habitsDone: habits.where((h) => s.habitCount(h, today) >= h.targetPerDay).length,
            habitsTotal: habits.length,
            events: events.length,
          ),
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ListTile(
              leading: const Icon(Icons.mic_none),
              title: const Text('Ask the assistant'),
              subtitle: const Text('Plan, add or move things by voice or text'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantScreen())),
            ),
          ),
          if (next.isNotEmpty)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                leading: const Icon(Icons.play_circle_fill, size: 36),
                title: Text(next.first.item.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(timeRange(next.first)),
                trailing: const Icon(Icons.fullscreen),
                onTap: () => s.openTakeover(
                    TakeoverRequest(item: next.first.item, occurrenceStart: next.first.start)),
              ),
            ),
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
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('New'),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.event),
                title: const Text('Event'),
                onTap: () {
                  Navigator.pop(c);
                  openEditor(context, s.newItem(ItemType.event, DateTime(now.year, now.month, now.day, now.hour + 1)));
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
            ]),
          ),
        ),
      ),
    );
  }
}

String _greeting(int h) => h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');

class _Progress extends StatelessWidget {
  const _Progress({
    required this.tasksDone,
    required this.tasksTotal,
    required this.habitsDone,
    required this.habitsTotal,
    required this.events,
  });
  final int tasksDone, tasksTotal, habitsDone, habitsTotal, events;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = tasksTotal + habitsTotal;
    final frac = total == 0 ? 1.0 : (tasksDone + habitsDone) / total;
    Widget stat(IconData i, String v, String l) => Expanded(
          child: Row(children: [
            Icon(i, size: 20, color: scheme.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text(l, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ]),
            ),
          ]),
        );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          SizedBox(
            width: 56,
            height: 56,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                child: CircularProgressIndicator(
                  value: frac,
                  strokeWidth: 6,
                  strokeCap: StrokeCap.round,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              Text('${(frac * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
          const SizedBox(width: 16),
          stat(Icons.event, '$events', 'events'),
          stat(Icons.task_alt, '$tasksDone/$tasksTotal', 'tasks'),
          stat(Icons.local_fire_department, '$habitsDone/$habitsTotal', 'habits'),
        ]),
      ),
    );
  }
}
