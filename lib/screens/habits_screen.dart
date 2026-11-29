import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../logic/habit_stats.dart';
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
    final doneToday = habits.where((h) => h.isDueOn(today) && s.habitCount(h, today) >= h.targetPerDay).length;
    final dueToday = habits.where((h) => h.isDueOn(today)).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Habits')),
      body: habits.isEmpty
          ? const EmptyHint(Icons.local_fire_department, 'Add a habit to start tracking the days you complete it')
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    '$doneToday of $dueToday done today',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
                for (final h in habits) _HabitCard(h, today: today),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New habit',
        onPressed: () => openHabitEditor(context, s.newHabit()),
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Habit name, streak, a check for today and a GitHub-style grid of recent weeks.
class _HabitCard extends StatelessWidget {
  const _HabitCard(this.h, {required this.today});
  final Habit h;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final st = s.stats(h);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SwipeActions(
        onEdit: () => openHabitEditor(context, h),
        onDelete: () async {
          if (await confirm(context, 'Delete "${h.name}"?', 'Its history is deleted too. This cannot be undone.')) {
            await s.deleteHabit(h);
          }
        },
        child: _card(context, s, st, muted),
      ),
    );
  }

  Widget _card(BuildContext context, AppState s, HabitStats st, Color muted) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetail(habitId: h.id))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: h.colorValue, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(h.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                        Text(
                          '🔥 ${st.currentStreak} day streak · best ${st.bestStreak} · ${(st.rate30 * 100).round()}%',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (h.isDueOn(today)) _DayCheck(h, today),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: HabitHeatmap(h, weeks: 20, showLabels: false, maxCell: 14),
              ),
            ],
          ),
        ),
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
          : Icon(
              due ? Icons.radio_button_unchecked : Icons.remove,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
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
      subtitle: Text(
        h.targetPerDay > 1 ? '$c of ${h.targetPerDay} today' : '🔥 ${s.stats(h).currentStreak} day streak',
      ),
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
      child: Column(
        children: [
          Text(v, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: h.colorValue)),
          Text(l, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(h.name),
        actions: [IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => openHabitEditor(context, h))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              stat('${st.currentStreak}', 'Current streak'),
              stat('${st.bestStreak}', 'Best streak'),
              stat('${(st.rate30 * 100).round()}%', 'Last 30 days'),
              stat('${st.totalDone}', 'Total'),
            ],
          ),
          const SizedBox(height: 24),
          Text('History', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          HabitHeatmap(h, weeks: 26),
          const SizedBox(height: 8),
          Text('Tap a day to mark it done or undone.', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// GitHub-style grid: one column per week, newest on the right.
class HabitHeatmap extends StatelessWidget {
  const HabitHeatmap(this.h, {super.key, this.weeks = 18, this.showLabels = true, this.maxCell = 22});
  final Habit h;
  final int weeks;
  final bool showLabels;
  final double maxCell;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = dateOnly(DateTime.now());
    final lastMonday = today.subtract(Duration(days: today.weekday - 1));
    final firstMonday = lastMonday.subtract(Duration(days: 7 * (weeks - 1)));
    final outline = Theme.of(context).colorScheme.surfaceContainerHighest;
    return LayoutBuilder(
      builder: (c, box) {
        final cell = ((box.maxWidth - (showLabels ? 20 : 0)) / weeks).clamp(6.0, maxCell);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showLabels)
              Column(
                children: [
                  for (final l in ['M', '', 'W', '', 'F', '', 'S'])
                    SizedBox(
                      height: cell,
                      width: 20,
                      child: Text(l, style: const TextStyle(fontSize: 10)),
                    ),
                ],
              ),
            for (var w = 0; w < weeks; w++)
              Column(
                children: [
                  for (var d = 0; d < 7; d++)
                    Builder(
                      builder: (_) {
                        final day = firstMonday.add(Duration(days: w * 7 + d));
                        if (day.isAfter(today)) return SizedBox(width: cell, height: cell);
                        final cnt = s.habitCount(h, day);
                        final frac = (cnt / h.targetPerDay).clamp(0.0, 1.0);
                        final due = h.isDueOn(day);
                        return GestureDetector(
                          onTap: () => s.toggleHabit(h, day),
                          child: Tooltip(
                            message: '${DateFormat.MMMd().format(day)}: $cnt',
                            child: Container(
                              width: cell - 2,
                              height: cell - 2,
                              margin: const EdgeInsets.all(1),
                              decoration: BoxDecoration(
                                color: frac == 0
                                    ? (due ? outline : outline.withValues(alpha: 0.4))
                                    : Color.lerp(outline, h.colorValue, 0.35 + 0.65 * frac),
                                borderRadius: BorderRadius.circular(3),
                                border: day == today ? Border.all(color: h.colorValue, width: 1.5) : null,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
          ],
        );
      },
    );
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
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            autofocus: !exists,
            decoration: const InputDecoration(labelText: 'Habit', hintText: 'e.g. Read 20 pages'),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in calendarPalette)
                GestureDetector(
                  onTap: () => setState(() => h.color = c),
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Color(c),
                    child: h.color == c ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text('Repeat on'),
          Wrap(
            spacing: 4,
            children: [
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
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Times per day'),
              const Spacer(),
              IconButton(
                onPressed: h.targetPerDay > 1 ? () => setState(() => h.targetPerDay--) : null,
                icon: const Icon(Icons.remove),
              ),
              Text('${h.targetPerDay}'),
              IconButton(onPressed: () => setState(() => h.targetPerDay++), icon: const Icon(Icons.add)),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Daily reminder'),
            subtitle: Text(
              h.reminderMinutes == null
                  ? 'Off'
                  : TimeOfDay(hour: h.reminderMinutes! ~/ 60, minute: h.reminderMinutes! % 60).format(context),
            ),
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
                  initialTime: TimeOfDay(hour: h.reminderMinutes! ~/ 60, minute: h.reminderMinutes! % 60),
                );
                if (t != null) setState(() => h.reminderMinutes = t.hour * 60 + t.minute);
              },
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Take over the screen'),
            value: h.takeover,
            onChanged: (v) => setState(() => h.takeover = v),
          ),
        ],
      ),
    );
  }
}

/// Swipe left to reveal Edit and Delete boxes beside the card; swipe right or tap one to close.
class SwipeActions extends StatefulWidget {
  const SwipeActions({super.key, required this.child, required this.onEdit, required this.onDelete});
  final Widget child;
  final VoidCallback onEdit;
  final Future<void> Function() onDelete;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions> with SingleTickerProviderStateMixin {
  static const _width = 168.0;
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _close() => _c.animateTo(0, curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget box(IconData icon, String label, Color bg, Color fg, VoidCallback onTap) => Expanded(
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              _close();
              onTap();
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: fg),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return GestureDetector(
      onHorizontalDragUpdate: (d) => _c.value = (_c.value - d.primaryDelta! / _width).clamp(0.0, 1.0),
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        final open = v < -300 || (v <= 300 && _c.value > 0.5);
        _c.animateTo(open ? 1 : 0, curve: Curves.easeOutCubic);
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: _c,
              child: Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: _width,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      box(
                        Icons.edit_outlined,
                        'Edit',
                        scheme.secondaryContainer,
                        scheme.onSecondaryContainer,
                        widget.onEdit,
                      ),
                      box(
                        Icons.delete_outline,
                        'Delete',
                        scheme.errorContainer,
                        scheme.onErrorContainer,
                        widget.onDelete,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _c,
            builder: (_, child) => Transform.translate(offset: Offset(-_width * _c.value, 0), child: child),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
