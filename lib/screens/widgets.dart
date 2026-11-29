import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'item_editor.dart';

String timeRange(Occurrence o) {
  if (o.item.allDay) return 'All day';
  final t = DateFormat.jm();
  if (o.item.type == ItemType.task) return t.format(o.start);
  return '${t.format(o.start)} – ${t.format(o.end)}';
}

class OccurrenceTile extends StatelessWidget {
  const OccurrenceTile(this.o, {super.key, this.showDate = false});
  final Occurrence o;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cal = s.calendar(o.item.calendarId);
    final isTask = o.item.type == ItemType.task;
    final done = isTask && s.isOccurrenceDone(o);
    final subtitle = [
      if (showDate) DateFormat.MMMEd().format(o.start),
      timeRange(o),
      if (o.item.location.isNotEmpty) o.item.location,
      if (o.item.isRecurring) '↻',
    ].join(' · ');
    return ListTile(
      leading: isTask
          ? Checkbox(
              value: done,
              shape: const CircleBorder(),
              activeColor: cal?.colorValue,
              onChanged: (v) => s.setDone(o, v ?? false),
            )
          : Container(
              width: 6, height: 40,
              decoration: BoxDecoration(color: cal?.colorValue ?? Colors.blue, borderRadius: BorderRadius.circular(3)),
            ),
      title: Text(o.item.title,
          style: done ? const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey) : null),
      subtitle: Text(subtitle),
      trailing: o.item.takeover && o.item.reminders.isNotEmpty ? const Icon(Icons.alarm, size: 18) : null,
      onTap: () => openEditor(context, o.item),
    );
  }
}

Future<void> openEditor(BuildContext context, Item item) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ItemEditor(item: item.copy())));

class EmptyHint extends StatelessWidget {
  const EmptyHint(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ]),
        ),
      );
}

Future<bool> confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    ) ??
    false;

Future<DateTime?> pickDateTime(BuildContext context, DateTime initial, {bool withTime = true}) async {
  final d = await showDatePicker(
      context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));
  if (d == null) return null;
  if (!withTime || !context.mounted) return DateTime(d.year, d.month, d.day, initial.hour, initial.minute);
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}
