import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'widgets.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  bool _showDone = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final lists = s.taskCalendars;
    final today = dateOnly(DateTime.now());

    return DefaultTabController(
      key: ValueKey(lists.length),
      length: lists.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Tasks'),
          actions: [
            IconButton(
              tooltip: _showDone ? 'Hide completed' : 'Show completed',
              icon: Icon(_showDone ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _showDone = !_showDone),
            ),
          ],
          bottom: lists.length > 1
              ? TabBar(isScrollable: true, tabs: [for (final l in lists) Tab(text: l.name)])
              : null,
        ),
        body: lists.isEmpty
            ? const EmptyHint(Icons.list_alt, 'Add a task list in Settings → Calendars')
            : TabBarView(children: [
                for (final l in lists)
                  Builder(builder: (_) {
                    // One-off tasks once each; recurring tasks show their next 30 days.
                    final mine = s.items.where((i) => i.calendarId == l.id && i.type == ItemType.task);
                    final occ = <Occurrence>[
                      for (final i in mine)
                        if (i.isRecurring)
                          ...s.occurrences(today.subtract(const Duration(days: 7)), today.add(const Duration(days: 30)))
                              .where((o) => o.item.id == i.id)
                        else
                          Occurrence(i, i.start, i.end),
                    ].where((o) => _showDone || !s.isOccurrenceDone(o)).toList()
                      ..sort((a, b) => a.start.compareTo(b.start));
                    if (occ.isEmpty) return const EmptyHint(Icons.task_alt, 'All done');
                    return ListView(children: [for (final o in occ) OccurrenceTile(o, showDate: true)]);
                  }),
              ]),
        floatingActionButton: Builder(
          builder: (c) => FloatingActionButton(
            onPressed: () {
              final now = DateTime.now();
              final item = s.newItem(ItemType.task, DateTime(now.year, now.month, now.day, now.hour + 1));
              if (lists.isNotEmpty) item.calendarId = lists[DefaultTabController.of(c).index].id;
              openEditor(context, item);
            },
            child: const Icon(Icons.add_task),
          ),
        ),
      ),
    );
  }
}
