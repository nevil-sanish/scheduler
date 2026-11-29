import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'widgets.dart';

/// Google Tasks-style list: list chips on top, open tasks, collapsible "Completed".
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String? _listId;
  bool _completedOpen = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final lists = s.taskCalendars;
    final scheme = Theme.of(context).colorScheme;
    if (lists.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tasks')),
        body: const EmptyHint(Icons.list_alt, 'Add a task list in Settings → Calendars'),
      );
    }
    final list = lists.firstWhere((l) => l.id == _listId, orElse: () => lists.first);
    final today = dateOnly(DateTime.now());

    // One-off tasks once each; a recurring task shows its occurrences from a week ago to 30 days ahead.
    final occ = <Occurrence>[];
    final recurring = s
        .occurrences(today.subtract(const Duration(days: 7)), today.add(const Duration(days: 30)), type: ItemType.task)
        .where((o) => o.item.calendarId == list.id && o.item.isRecurring);
    occ.addAll(recurring);
    for (final i in s.items) {
      if (i.calendarId == list.id && i.type == ItemType.task && !i.isRecurring && !i.deleted) {
        occ.add(Occurrence(i, i.start, i.end));
      }
    }
    // Dated tasks by date, then tasks without a date (as Google Tasks lists them).
    occ.sort((a, b) => a.item.undated == b.item.undated
        ? a.start.compareTo(b.start)
        : (a.item.undated ? 1 : -1));
    final open = occ.where((o) => !s.isOccurrenceDone(o)).toList();
    final done = occ.where(s.isOccurrenceDone).toList().reversed.toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Tasks')),
      body: Column(children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final l in lists)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(l.name),
                    selected: l.id == list.id,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _listId = l.id),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(list.name, style: Theme.of(context).textTheme.headlineSmall),
            ),
            if (open.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(children: [
                  Icon(Icons.task_alt, size: 64, color: scheme.primary.withValues(alpha: 0.5)),
                  const SizedBox(height: 12),
                  const Text('All tasks complete'),
                ]),
              ),
            for (final o in open) _TaskRow(o, today: today),
            if (done.isNotEmpty) ...[
              const Divider(height: 24),
              ListTile(
                title: Text('Completed (${done.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
                trailing: Icon(_completedOpen ? Icons.expand_less : Icons.expand_more),
                onTap: () => setState(() => _completedOpen = !_completedOpen),
              ),
              if (_completedOpen) for (final o in done) _TaskRow(o, today: today),
            ],
          ]),
        ),
      ]),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _quickAdd(context, list),
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _quickAdd(BuildContext context, SubCalendar list) async {
    final s = context.read<AppState>();
    final now = DateTime.now();
    final item = s.newItem(ItemType.task, DateTime(now.year, now.month, now.day, 9))..calendarId = list.id;
    final title = TextEditingController();
    final details = TextEditingController();
    var showDetails = false;
    DateTime due = item.start;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          Future<void> save() async {
            if (title.text.trim().isEmpty) return;
            item
              ..title = title.text.trim()
              ..description = details.text.trim()
              ..start = due
              ..end = due;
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
                ActionChip(
                  avatar: const Icon(Icons.event, size: 18),
                  label: Text(DateFormat.MMMEd().format(due)),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: c, initialDate: due, firstDate: DateTime(2000), lastDate: DateTime(2100));
                    if (d != null) set(() => due = DateTime(d.year, d.month, d.day, due.hour, due.minute));
                  },
                ),
                IconButton(
                  tooltip: 'More options',
                  icon: const Icon(Icons.open_in_full),
                  onPressed: () {
                    item
                      ..title = title.text.trim()
                      ..description = details.text.trim()
                      ..start = due
                      ..end = due;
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
    final overdue = !done && day.isBefore(today);
    final label = day == today
        ? 'Today'
        : day == today.add(const Duration(days: 1))
            ? 'Tomorrow'
            : DateFormat(day.year == today.year ? 'EEE, MMM d' : 'MMM d, y').format(day);
    final hasTime = o.start.hour != 0 || o.start.minute != 0;
    return InkWell(
      onTap: () => openEditor(context, o.item),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconButton(
            icon: Icon(done ? Icons.check : Icons.radio_button_unchecked,
                color: done ? scheme.primary : scheme.onSurfaceVariant),
            onPressed: () => s.setDone(o, !done),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.item.title,
                    style: TextStyle(
                      fontSize: 16,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? scheme.onSurfaceVariant : null,
                    )),
                if (!done && o.item.description.isNotEmpty)
                  Text(o.item.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                if (!done && !o.item.undated)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, children: [
                      _Pill(
                        icon: o.item.isRecurring ? Icons.repeat : null,
                        text: hasTime ? '$label, ${DateFormat.jm().format(o.start)}' : label,
                        color: overdue ? scheme.error : scheme.onSurfaceVariant,
                      ),
                    ]),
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
