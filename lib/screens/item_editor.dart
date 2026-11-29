import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../logic/recurrence.dart';
import '../models.dart';
import '../state.dart';
import 'widgets.dart';

const _reminderChoices = [0, 5, 10, 15, 30, 60, 120, 1440, 10080];

String reminderLabel(int m) => switch (m) {
  0 => 'At start',
  < 60 => '$m min before',
  < 1440 => '${m ~/ 60} h before',
  10080 => '1 week before',
  _ => '${m ~/ 1440} day before',
};

class ItemEditor extends StatefulWidget {
  const ItemEditor({super.key, required this.item});
  final Item item;
  @override
  State<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<ItemEditor> {
  late final Item i = widget.item;
  late final _title = TextEditingController(text: i.title);
  late final _desc = TextEditingController(text: i.description);
  late final _loc = TextEditingController(text: i.location);

  late String _freq;
  late int _interval;
  late Set<int> _byDays;
  DateTime? _until;
  int? _count;

  bool get _isNew => !context.read<AppState>().items.any((x) => x.id == i.id);

  @override
  void initState() {
    super.initState();
    final parts = {
      for (final p in (i.rrule ?? '').split(';'))
        if (p.contains('=')) p.split('=')[0]: p.split('=')[1],
    };
    _freq = parts['FREQ'] ?? 'NONE';
    _interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
    _byDays = {
      for (final c in (parts['BYDAY'] ?? '').split(','))
        if (weekdayCodes.contains(c)) weekdayCodes.indexOf(c) + 1,
    };
    if (_byDays.isEmpty) _byDays = {i.start.weekday};
    final u = parts['UNTIL'];
    if (u != null && u.length >= 8) {
      _until = DateTime(int.parse(u.substring(0, 4)), int.parse(u.substring(4, 6)), int.parse(u.substring(6, 8)));
    }
    _count = int.tryParse(parts['COUNT'] ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _loc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.read<AppState>();
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add a title')));
      return;
    }
    if (i.calendarId.isEmpty || s.calendar(i.calendarId)?.kind != _kindFor(i.type)) {
      final list = i.type == ItemType.event ? s.eventCalendars : s.taskCalendars;
      if (list.isEmpty) return;
      i.calendarId = list.first.id;
    }
    i
      ..title = _title.text.trim()
      ..description = _desc.text
      ..location = _loc.text
      ..rrule = buildRule(freq: _freq, interval: _interval, byDays: _byDays.toList(), until: _until, count: _count);
    if (i.type == ItemType.task) i.end = i.start;
    if (i.allDay) {
      i.start = dateOnly(i.start);
      final e = dateOnly(i.end);
      i.end = e.isAfter(i.start) ? e : i.start.add(const Duration(days: 1));
    } else if (i.type == ItemType.event && !i.end.isAfter(i.start)) {
      i.end = i.start.add(const Duration(hours: 1));
    }
    await s.saveItem(i);
    if (mounted) Navigator.pop(context);
  }

  CalendarKind _kindFor(ItemType t) => t == ItemType.event ? CalendarKind.events : CalendarKind.tasks;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final readOnly = s.calendar(i.calendarId)?.readOnly ?? false;
    final cals = s.calendars.where((c) => c.kind == _kindFor(i.type) && (!c.readOnly || c.id == i.calendarId)).toList();
    if (!cals.any((c) => c.id == i.calendarId) && cals.isNotEmpty) i.calendarId = cals.first.id;
    final df = DateFormat.yMMMEd();
    final tf = DateFormat.jm();
    final isEvent = i.type == ItemType.event;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        title: readOnly ? const Text('View only') : null,
        actions: readOnly
            ? const []
            : [
                if (!_isNew)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(
                        context,
                        'Delete "${i.title}"?',
                        i.isRecurring ? 'All repeats are deleted.' : 'This cannot be undone.',
                      )) {
                        await s.deleteItem(i);
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton(onPressed: _save, child: const Text('Save')),
                ),
              ],
      ),
      body: AbsorbPointer(
        absorbing: readOnly,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _title,
                autofocus: _isNew,
                style: Theme.of(context).textTheme.headlineSmall,
                decoration: const InputDecoration(hintText: 'Add title', border: InputBorder.none),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<ItemType>(
                segments: const [
                  ButtonSegment(value: ItemType.event, icon: Icon(Icons.event), label: Text('Event')),
                  ButtonSegment(value: ItemType.task, icon: Icon(Icons.task_alt), label: Text('Task')),
                ],
                selected: {i.type},
                onSelectionChanged: _isNew ? (v) => setState(() => i.type = v.first) : null,
              ),
            ),
            const Divider(height: 24),
            if (!i.undated)
              SwitchListTile(
                secondary: const Icon(Icons.schedule),
                title: const Text('All day'),
                value: i.allDay,
                onChanged: (v) => setState(() => i.allDay = v),
              ),
            ListTile(
              leading: i.undated ? const Icon(Icons.event_outlined) : const SizedBox(),
              title: Text(i.undated ? 'Add date' : df.format(i.start)),
              trailing: i.undated
                  ? null
                  : !isEvent
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!i.allDay) Text(tf.format(i.start)),
                        IconButton(
                          tooltip: 'No date',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(
                            () {
                              _freq = 'NONE';
                              i
                                ..start = noDueDate
                                ..end = noDueDate
                                ..allDay = true
                                ..rrule = null;
                            },
                          ),
                        ),
                      ],
                    )
                  : (i.allDay ? null : Text(tf.format(i.start))),
              onTap: () async {
                if (i.undated) {
                  final n = DateTime.now();
                  setState(
                    () => i
                      ..start = DateTime(n.year, n.month, n.day, 9)
                      ..end = DateTime(n.year, n.month, n.day, 9)
                      ..allDay = true,
                  );
                }
                final d = await pickDateTime(context, i.start, withTime: !i.allDay);
                if (d == null) return;
                final dur = i.duration;
                setState(() {
                  i.start = d;
                  i.end = d.add(dur);
                });
              },
            ),
            if (isEvent)
              ListTile(
                leading: const SizedBox(),
                title: Text(df.format(i.allDay ? i.end.subtract(const Duration(days: 1)) : i.end)),
                trailing: i.allDay ? null : Text(tf.format(i.end)),
                onTap: () async {
                  final shown = i.allDay ? i.end.subtract(const Duration(days: 1)) : i.end;
                  final d = await pickDateTime(context, shown, withTime: !i.allDay);
                  if (d == null) return;
                  setState(() => i.end = i.allDay ? dateOnly(d).add(const Duration(days: 1)) : d);
                },
              ),
            if (!i.undated)
              ListTile(
                leading: const Icon(Icons.repeat),
                title: Text(
                  describeRule(
                    buildRule(freq: _freq, interval: _interval, byDays: _byDays.toList(), until: _until, count: _count),
                  ),
                ),
                onTap: _editRepeat,
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.calendar_today),
              title: DropdownButton<String>(
                isExpanded: true,
                underline: const SizedBox(),
                value: cals.any((c) => c.id == i.calendarId) ? i.calendarId : null,
                hint: const Text('Pick a calendar'),
                items: [
                  for (final c in cals)
                    DropdownMenuItem(
                      value: c.id,
                      child: Row(
                        children: [
                          CircleAvatar(radius: 7, backgroundColor: c.colorValue),
                          const SizedBox(width: 12),
                          Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => i.calendarId = v!),
              ),
            ),
            if (isEvent)
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: TextField(
                  controller: _loc,
                  decoration: const InputDecoration(hintText: 'Add location', border: InputBorder.none),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.notes),
              title: TextField(
                controller: _desc,
                minLines: 1,
                maxLines: 6,
                decoration: const InputDecoration(hintText: 'Add description', border: InputBorder.none),
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final m in i.reminders)
                    InputChip(
                      label: Text(reminderLabel(m)),
                      onDeleted: () => setState(() => i.reminders = [...i.reminders]..remove(m)),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('Reminder'),
                    onPressed: () async {
                      final m = await showDialog<int>(
                        context: context,
                        builder: (c) => SimpleDialog(
                          title: const Text('Remind me'),
                          children: [
                            for (final m in _reminderChoices.where((m) => !i.reminders.contains(m)))
                              SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text(reminderLabel(m))),
                          ],
                        ),
                      );
                      if (m != null) setState(() => i.reminders = [...i.reminders, m]..sort());
                    },
                  ),
                ],
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fullscreen),
              title: const Text('Take over the screen'),
              subtitle: const Text('Open this full screen with an alarm when a reminder fires'),
              value: i.takeover,
              onChanged: (v) => setState(() => i.takeover = v),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editRepeat() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          void upd(VoidCallback f) {
            set(f);
            setState(() {});
          }

          final unit = switch (_freq) {
            'DAILY' => 'day(s)',
            'WEEKLY' => 'week(s)',
            'MONTHLY' => 'month(s)',
            'YEARLY' => 'year(s)',
            _ => '',
          };
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Repeat', style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (f, l) in [
                        ('NONE', 'Never'),
                        ('DAILY', 'Daily'),
                        ('WEEKLY', 'Weekly'),
                        ('MONTHLY', 'Monthly'),
                        ('YEARLY', 'Yearly'),
                      ])
                        ChoiceChip(label: Text(l), selected: _freq == f, onSelected: (_) => upd(() => _freq = f)),
                    ],
                  ),
                  if (_freq != 'NONE') ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text('Every'),
                        IconButton(
                          onPressed: _interval > 1 ? () => upd(() => _interval--) : null,
                          icon: const Icon(Icons.remove),
                        ),
                        Text('$_interval'),
                        IconButton(onPressed: () => upd(() => _interval++), icon: const Icon(Icons.add)),
                        Text(unit),
                      ],
                    ),
                    if (_freq == 'WEEKLY')
                      Wrap(
                        spacing: 4,
                        children: [
                          for (var d = 1; d <= 7; d++)
                            FilterChip(
                              label: Text(DateFormat.E().format(DateTime(2024, 1, d))),
                              selected: _byDays.contains(d),
                              onSelected: (v) => upd(() {
                                v ? _byDays.add(d) : _byDays.remove(d);
                                if (_byDays.isEmpty) _byDays.add(i.start.weekday);
                              }),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Ends'),
                        ChoiceChip(
                          label: const Text('Never'),
                          selected: _until == null && _count == null,
                          onSelected: (_) => upd(() {
                            _until = null;
                            _count = null;
                          }),
                        ),
                        ChoiceChip(
                          label: Text(_until == null ? 'On date' : 'On ${DateFormat.yMMMd().format(_until!)}'),
                          selected: _until != null,
                          onSelected: (_) async {
                            final d = await showDatePicker(
                              context: c,
                              initialDate: _until ?? i.start.add(const Duration(days: 30)),
                              firstDate: i.start,
                              lastDate: DateTime(2100),
                            );
                            if (d != null) {
                              upd(() {
                                _until = d;
                                _count = null;
                              });
                            }
                          },
                        ),
                        ChoiceChip(
                          label: Text(_count == null ? 'After N times' : 'After $_count times'),
                          selected: _count != null,
                          onSelected: (_) => upd(() {
                            _count = (_count ?? 5);
                            _until = null;
                          }),
                        ),
                        if (_count != null) ...[
                          IconButton(
                            onPressed: _count! > 1 ? () => upd(() => _count = _count! - 1) : null,
                            icon: const Icon(Icons.remove),
                          ),
                          IconButton(onPressed: () => upd(() => _count = _count! + 1), icon: const Icon(Icons.add)),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
