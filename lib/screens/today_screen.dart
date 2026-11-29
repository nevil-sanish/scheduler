import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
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
    final overdue = s
        .occurrences(today.subtract(const Duration(days: 14)), today, type: ItemType.task)
        .where((o) => !s.isOccurrenceDone(o))
        .toList();
    final habits = s.habits.where((h) => !h.archived && h.isDueOn(today)).toList();
    final next = occ.where((o) => o.end.isAfter(now) && !(o.item.type == ItemType.task && s.isOccurrenceDone(o)));

    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        );

    return Scaffold(
      appBar: AppBar(title: Text(DateFormat.MMMMEEEEd().format(now))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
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
          if (tasks.isEmpty && overdue.isEmpty) const ListTile(title: Text('No tasks due today')),
          for (final o in overdue) OccurrenceTile(o, showDate: true),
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
