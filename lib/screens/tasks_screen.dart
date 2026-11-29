import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'account_button.dart';
import 'widgets.dart';

/// Tasks in a list: one-off tasks once each, repeating ones for the week behind and month ahead.
/// Dated tasks come first by date, then tasks without a date.
List<Occurrence> _tasksOf(AppState s, SubCalendar list) {
  final today = dateOnly(DateTime.now());
  final occ = <Occurrence>[
    ...s
        .occurrences(today.subtract(const Duration(days: 7)), today.add(const Duration(days: 30)), type: ItemType.task)
        .where((o) => o.item.calendarId == list.id && o.item.isRecurring),
    for (final i in s.items)
      if (i.calendarId == list.id && i.type == ItemType.task && !i.isRecurring && !i.deleted)
        Occurrence(i, i.start, i.end),
  ];
  occ.sort((a, b) =>
      a.item.undated == b.item.undated ? a.start.compareTo(b.start) : (a.item.undated ? 1 : -1));
  return occ;
}

/// Google Tasks layout: list tabs with counts, a card per list, a collapsible Completed card.
class TasksScreen extends StatelessWidget {
  const TasksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final lists = s.taskCalendars;
    if (lists.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tasks'), actions: const [AccountButton()]),
        body: const EmptyHint(Icons.list_alt, 'Sign in with Google or add a task list in Settings'),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      key: ValueKey(lists.map((l) => l.id).join()),
      length: lists.length,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: const Text('Tasks'),
          actions: [
            IconButton(
              tooltip: 'Reorder lists',
              icon: const Icon(Icons.swap_vert),
              onPressed: () => _reorder(context, lists),
            ),
            Builder(
              builder: (c) => PopupMenuButton<String>(
                tooltip: 'List options',
                onSelected: (_) => _deleteList(c, lists[DefaultTabController.of(c).index]),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('Delete this list')),
                ],
              ),
            ),
            const AccountButton(),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            tabs: [
              for (final l in lists)
                Tab(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(l.name),
                    Builder(builder: (_) {
                      final n = _tasksOf(s, l).where((o) => !s.isOccurrenceDone(o)).length;
                      if (n == 0) return const SizedBox.shrink();
                      return Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                        child: Text('$n', style: const TextStyle(fontSize: 11)),
                      );
                    }),
                  ]),
                ),
            ],
          ),
        ),
        body: TabBarView(children: [for (final l in lists) _ListPage(list: l)]),
        floatingActionButton: Builder(
          builder: (c) => FloatingActionButton(
            tooltip: 'New task',
            onPressed: () => quickAddTask(context, lists[DefaultTabController.of(c).index]),
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
  }
}

Future<void> _deleteList(BuildContext context, SubCalendar list) async {
  final s = context.read<AppState>();
  if (s.taskCalendars.length <= 1) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You need at least one task list.')));
    return;
  }
  final n = s.items.where((i) => i.calendarId == list.id && !i.deleted).length;
  final ok = await confirm(
    context,
    'Delete "${list.name}"?',
    '${n == 0 ? 'The list' : 'The list and its $n tasks'} will be deleted'
        '${list.googleId != null ? ' here and in Google Tasks' : ''}. This cannot be undone.',
  );
  if (!ok || !context.mounted) return;
  try {
    await s.deleteTaskList(list);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete the list: $e')));
    }
  }
}

Future<void> _reorder(BuildContext context, List<SubCalendar> lists) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) {
        final ids = [for (final l in lists) l.id];
        final names = {for (final l in lists) l.id: l.name};
        return StatefulBuilder(
          builder: (c, set) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text('Drag to reorder lists', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              Flexible(
                child: ReorderableListView(
                  shrinkWrap: true,
                  onReorderItem: (from, to) {
                    set(() => ids.insert(to, ids.removeAt(from)));
                    context.read<AppState>().reorderTaskLists([...ids]);
                  },
                  children: [
                    for (final id in ids)
                      ListTile(key: ValueKey(id), leading: const Icon(Icons.drag_handle), title: Text(names[id]!)),
                  ],
                ),
              ),
            ]),
          ),
        );
      },
    );

class _ListPage extends StatefulWidget {
  const _ListPage({required this.list});
  final SubCalendar list;
  @override
  State<_ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<_ListPage> with AutomaticKeepAliveClientMixin {
  bool _completedOpen = false;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final today = dateOnly(DateTime.now());
    final occ = _tasksOf(s, widget.list);
    final open = occ.where((o) => !s.isOccurrenceDone(o)).toList();
    final done = occ.where(s.isOccurrenceDone).toList().reversed.toList();
    final card = BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(20));

    return ListView(padding: const EdgeInsets.fromLTRB(10, 8, 10, 96), children: [
      Container(
        decoration: card,
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
            child: Text(widget.list.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
          if (open.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Center(
                child: Column(children: [
                  Icon(Icons.task_alt, size: 56, color: scheme.primary.withValues(alpha: 0.5)),
                  const SizedBox(height: 10),
                  const Text('All tasks complete'),
                ]),
              ),
            ),
          for (final o in open) _TaskRow(o, today: today),
        ]),
      ),
      if (done.isNotEmpty) ...[
        const SizedBox(height: 10),
        Container(
          decoration: card,
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            ListTile(
              title: Text('Completed (${done.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: AnimatedRotation(
                turns: _completedOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Icon(Icons.expand_more),
              ),
              onTap: () => setState(() => _completedOpen = !_completedOpen),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _completedOpen
                  ? Column(children: [for (final o in done) _TaskRow(o, today: today)])
                  : const SizedBox(width: double.infinity),
            ),
          ]),
        ),
      ],
    ]);
  }
}

/// Bottom sheet to add a task. It has no date unless one is picked.
Future<void> quickAddTask(BuildContext context, SubCalendar list) async {
  final s = context.read<AppState>();
  final title = TextEditingController();
  final details = TextEditingController();
  var showDetails = false;
  DateTime? due;
  Item build() {
    final when = due ?? noDueDate;
    return s.newItem(ItemType.task, when)
      ..calendarId = list.id
      ..title = title.text.trim()
      ..description = details.text.trim()
      ..allDay = due == null
      ..end = when;
  }

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Future<void> save() async {
          if (title.text.trim().isEmpty) return;
          final item = build();
          Navigator.pop(c);
          await s.saveItem(item);
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(c).viewInsets.bottom + 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: title,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'New task', border: InputBorder.none),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => save(),
            ),
            if (showDetails)
              TextField(
                controller: details,
                decoration: const InputDecoration(hintText: 'Add details', border: InputBorder.none),
                maxLines: null,
              ),
            Row(children: [
              IconButton(
                tooltip: 'Add details',
                icon: const Icon(Icons.notes),
                onPressed: () => set(() => showDetails = true),
              ),
              if (due == null)
                IconButton(
                  tooltip: 'Add date',
                  icon: const Icon(Icons.event_outlined),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: c,
                        initialDate: DateTime.now(),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100));
                    if (d != null) set(() => due = DateTime(d.year, d.month, d.day, 9));
                  },
                )
              else
                InputChip(
                  label: Text(DateFormat.MMMEd().format(due!)),
                  onDeleted: () => set(() => due = null),
                ),
              IconButton(
                tooltip: 'More options',
                icon: const Icon(Icons.open_in_full),
                onPressed: () {
                  final item = build();
                  Navigator.pop(c);
                  openEditor(context, item);
                },
              ),
              const Spacer(),
              TextButton(onPressed: save, child: const Text('Save')),
            ]),
          ]),
        );
      },
    ),
  );
}

class _TaskRow extends StatelessWidget {
  const _TaskRow(this.o, {required this.today});
  final Occurrence o;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final done = s.isOccurrenceDone(o);
    final day = dateOnly(o.start);
    final overdue = !done && !o.item.undated && day.isBefore(today);
    final label = day == today
        ? 'Today'
        : day == today.add(const Duration(days: 1))
            ? 'Tomorrow'
            : DateFormat(day.year == today.year ? 'EEE, MMM d' : 'MMM d, y').format(day);
    final hasTime = !o.item.allDay && (o.start.hour != 0 || o.start.minute != 0);
    return InkWell(
      onTap: () => openEditor(context, o.item),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 16, 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconButton(
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Icon(done ? Icons.check : Icons.radio_button_unchecked,
                  key: ValueKey(done), color: done ? scheme.primary : scheme.onSurfaceVariant),
            ),
            onPressed: () => s.setDone(o, !done),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.item.title,
                    style: TextStyle(
                      fontSize: 16,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? scheme.onSurfaceVariant : null,
                    )),
                if (!done && o.item.description.isNotEmpty)
                  Text(o.item.description,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant)),
                if (!done && !o.item.undated)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _Pill(
                      icon: o.item.isRecurring ? Icons.repeat : null,
                      text: hasTime ? '$label, ${DateFormat.jm().format(o.start)}' : label,
                      color: overdue ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 12, color: color)),
        ]),
      );
}
