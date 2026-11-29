import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'widgets.dart';

Future<void> openHabitEditor(BuildContext context, Habit h) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitEditor(habit: h)));

class HabitsScreen extends StatelessWidget {
  const HabitsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final habits = s.habits.where((h) => !h.archived).toList();
    final today = dateOnly(DateTime.now());
    final days = [for (var i = 4; i >= 0; i--) today.subtract(Duration(days: i))];

    return Scaffold(
      appBar: AppBar(title: const Text('Habits')),
      body: habits.isEmpty
          ? const EmptyHint(Icons.local_fire_department, 'Add a habit to start tracking the days you complete it')
          : ListView(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: Row(children: [
                  const Expanded(child: SizedBox()),
                  for (final d in days)
                    SizedBox(
                      width: 44,
                      child: Column(children: [
                        Text(DateFormat.E().format(d), style: Theme.of(context).textTheme.labelSmall),
                        Text('${d.day}', style: Theme.of(context).textTheme.labelMedium),
                      ]),
                    ),
                ]),
              ),
              for (final h in habits) _HabitWeekRow(h, days: days),
            ]),
      floatingActionButton: FloatingActionButton(
        onPressed: () => openHabitEditor(context, s.newHabit()),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _HabitWeekRow extends StatelessWidget {
  const _HabitWeekRow(this.h, {required this.days});
  final Habit h;
  final List<DateTime> days;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final st = s.stats(h);
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetail(habitId: h.id))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(h.name, style: TextStyle(color: h.colorValue, fontWeight: FontWeight.w600, fontSize: 16)),
              Text('🔥 ${st.currentStreak} · best ${st.bestStreak} · ${(st.rate30 * 100).round()}% (30 d)',
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          for (final d in days) SizedBox(width: 44, child: _DayCheck(h, d)),
        ]),
      ),
    );
  }
}

class _DayCheck extends StatelessWidget {
  const _DayCheck(this.h, this.day);
  final Habit h;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.habitCount(h, day);
    final done = c >= h.targetPerDay;
    final due = h.isDueOn(day);
    return IconButton(
      onPressed: () => s.toggleHabit(h, day),
      icon: done
          ? Icon(Icons.check_circle, color: h.colorValue)
          : c > 0
              ? Text('$c/${h.targetPerDay}', style: TextStyle(color: h.colorValue))
              : Icon(due ? Icons.radio_button_unchecked : Icons.remove,
                  color: Theme.of(context).colorScheme.outlineVariant),
    );
  }
}

/// Compact row for the Today screen.
class HabitRow extends StatelessWidget {
  const HabitRow(this.h, {super.key, required this.day});
  final Habit h;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.habitCount(h, day);
    return ListTile(
      leading: _DayCheck(h, day),
      title: Text(h.name),
      subtitle: Text(h.targetPerDay > 1 ? '$c of ${h.targetPerDay} today' : '🔥 ${s.stats(h).currentStreak} day streak'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetail(habitId: h.id))),
    );
  }
}

class HabitDetail extends StatelessWidget {
  const HabitDetail({super.key, required this.habitId});
  final String habitId;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final h = s.habits.where((x) => x.id == habitId).firstOrNull;
    if (h == null) return const Scaffold();
    final st = s.stats(h);
    Widget stat(String v, String l) => Expanded(
          child: Column(children: [
            Text(v, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: h.colorValue)),
            Text(l, style: Theme.of(context).textTheme.bodySmall),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(h.name), actions: [
        IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => openHabitEditor(context, h)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          stat('${st.currentStreak}', 'Current streak'),
          stat('${st.bestStreak}', 'Best streak'),
          stat('${(st.rate30 * 100).round()}%', 'Last 30 days'),
          stat('${st.totalDone}', 'Total'),
        ]),
        const SizedBox(height: 24),
        Text('History', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _Heatmap(h),
        const SizedBox(height: 8),
        Text('Tap a day to mark it done or undone.', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

/// GitHub-style grid: one column per week, newest on the right.
class _Heatmap extends StatelessWidget {
  const _Heatmap(this.h);
  final Habit h;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = dateOnly(DateTime.now());
    const weeks = 18;
    final lastMonday = today.subtract(Duration(days: today.weekday - 1));
    final firstMonday = lastMonday.subtract(const Duration(days: 7 * (weeks - 1)));
    final outline = Theme.of(context).colorScheme.surfaceContainerHighest;
    return LayoutBuilder(builder: (c, box) {
      final cell = ((box.maxWidth - 24) / weeks).clamp(10.0, 22.0);
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Column(children: [
          for (final l in ['M', '', 'W', '', 'F', '', 'S'])
            SizedBox(height: cell, width: 20, child: Text(l, style: const TextStyle(fontSize: 10))),
        ]),
        for (var w = 0; w < weeks; w++)
          Column(children: [
            for (var d = 0; d < 7; d++)
              Builder(builder: (_) {
                final day = firstMonday.add(Duration(days: w * 7 + d));
                if (day.isAfter(today)) return SizedBox(width: cell, height: cell);
                final cnt = s.habitCount(h, day);
                final frac = (cnt / h.targetPerDay).clamp(0.0, 1.0);
                return GestureDetector(
                  onTap: () => s.toggleHabit(h, day),
                  child: Tooltip(
                    message: '${DateFormat.MMMd().format(day)}: $cnt',
                    child: Container(
                      width: cell - 2,
                      height: cell - 2,
                      margin: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        color: frac == 0 ? outline : Color.lerp(outline, h.colorValue, 0.35 + 0.65 * frac),
                        borderRadius: BorderRadius.circular(3),
                        border: day == today ? Border.all(color: h.colorValue, width: 1.5) : null,
                      ),
                    ),
                  ),
                );
              }),
          ]),
      ]);
    });
  }
}

class HabitEditor extends StatefulWidget {
  const HabitEditor({super.key, required this.habit});
  final Habit habit;
  @override
  State<HabitEditor> createState() => _HabitEditorState();
}

class _HabitEditorState extends State<HabitEditor> {
  late final Habit h = Habit.fromMap(widget.habit.toMap());
  late final _name = TextEditingController(text: h.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final exists = s.habits.any((x) => x.id == h.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(exists ? 'Edit habit' : 'New habit'),
        actions: [
          if (exists)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, 'Delete "${h.name}"?', 'Its history is deleted too.')) {
                  await s.deleteHabit(h);
                  if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                }
              },
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: () async {
                if (_name.text.trim().isEmpty) return;
                await s.saveHabit(h..name = _name.text.trim());
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: _name,
          autofocus: !exists,
          decoration: const InputDecoration(labelText: 'Habit', hintText: 'e.g. Read 20 pages'),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in calendarPalette)
            GestureDetector(
              onTap: () => setState(() => h.color = c),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Color(c),
                child: h.color == c ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
              ),
            ),
        ]),
        const SizedBox(height: 16),
        const Text('Repeat on'),
        Wrap(spacing: 4, children: [
          for (var d = 1; d <= 7; d++)
            FilterChip(
              label: Text(DateFormat.E().format(DateTime(2024, 1, d))),
              selected: h.weekdays.contains(d),
              onSelected: (v) => setState(() {
                final w = {...h.weekdays};
                v ? w.add(d) : w.remove(d);
                if (w.isNotEmpty) h.weekdays = w.toList()..sort();
              }),
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Times per day'),
          const Spacer(),
          IconButton(
              onPressed: h.targetPerDay > 1 ? () => setState(() => h.targetPerDay--) : null,
              icon: const Icon(Icons.remove)),
          Text('${h.targetPerDay}'),
          IconButton(onPressed: () => setState(() => h.targetPerDay++), icon: const Icon(Icons.add)),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Daily reminder'),
          subtitle: Text(h.reminderMinutes == null
              ? 'Off'
              : TimeOfDay(hour: h.reminderMinutes! ~/ 60, minute: h.reminderMinutes! % 60).format(context)),
          value: h.reminderMinutes != null,
          onChanged: (v) async {
            if (!v) return setState(() => h.reminderMinutes = null);
            final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 20, minute: 0));
            if (t != null) setState(() => h.reminderMinutes = t.hour * 60 + t.minute);
          },
        ),
        if (h.reminderMinutes != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Change reminder time'),
            trailing: const Icon(Icons.access_time),
            onTap: () async {
              final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: h.reminderMinutes! ~/ 60, minute: h.reminderMinutes! % 60));
              if (t != null) setState(() => h.reminderMinutes = t.hour * 60 + t.minute);
            },
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Take over the screen'),
          value: h.takeover,
          onChanged: (v) => setState(() => h.takeover = v),
        ),
      ]),
    );
  }
}
