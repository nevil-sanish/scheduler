import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state.dart';
import 'widgets.dart';

/// Full-screen view shown when a schedule fires: what is starting now plus
/// everything still open today.
class TakeoverScreen extends StatefulWidget {
  const TakeoverScreen({super.key});
  @override
  State<TakeoverScreen> createState() => _TakeoverScreenState();
}

class _TakeoverScreenState extends State<TakeoverScreen> {
  late final Timer _tick;
  DateTime _now = DateTime.now();
  TakeoverRequest? _req;

  @override
  void initState() {
    super.initState();
    _req = context.read<AppState>().takeover;
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.takeover ?? _req;
    if (r == null) return const Scaffold();
    final item = r.item;
    final habit = r.habit;
    final color = item != null
        ? (s.calendar(item.calendarId)?.colorValue ?? Colors.blue)
        : habit!.colorValue;
    final today = dateOnly(_now);
    final rest = s
        .occurrences(today, today.add(const Duration(days: 1)))
        .where((o) => o.item.id != item?.id && o.end.isAfter(_now) && !(o.item.type == ItemType.task && s.isOccurrenceDone(o)))
        .toList();
    final habitsLeft = s.habits
        .where((h) => !h.archived && h.isDueOn(today) && h.id != habit?.id && s.habitCount(h, today) < h.targetPerDay)
        .toList();
    final onColor = ThemeData.estimateBrightnessForColor(color) == Brightness.dark ? Colors.white : Colors.black87;
    final canComplete = habit != null || item?.type == ItemType.task;

    return PopScope(
      child: Scaffold(
        backgroundColor: color,
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: DefaultTextStyle(
                style: TextStyle(color: onColor),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(DateFormat.jm().format(_now),
                      style: TextStyle(fontSize: 56, fontWeight: FontWeight.w300, color: onColor)),
                  Text(DateFormat.MMMMEEEEd().format(_now), style: TextStyle(color: onColor.withValues(alpha: 0.8))),
                  const SizedBox(height: 32),
                  Text(habit != null ? 'HABIT' : (item!.type == ItemType.task ? 'TASK' : 'NOW'),
                      style: TextStyle(letterSpacing: 2, color: onColor.withValues(alpha: 0.8))),
                  Text(item?.title ?? habit!.name,
                      style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold, color: onColor)),
                  if (item != null) ...[
                    const SizedBox(height: 4),
                    Text(timeRange(Occurrence(item, r.occurrenceStart!, r.occurrenceStart!.add(item.duration))),
                        style: TextStyle(fontSize: 18, color: onColor)),
                    if (item.location.isNotEmpty) Text('📍 ${item.location}', style: TextStyle(color: onColor)),
                    if (item.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(item.description, maxLines: 4, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Card(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), children: [
                  Text('Still to do today', style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 4),
                  if (rest.isEmpty && habitsLeft.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Nothing else today 🎉')),
                  for (final o in rest)
                    _CompactRow(
                      color: s.calendar(o.item.calendarId)?.colorValue ?? Colors.blue,
                      time: o.item.allDay ? 'All day' : DateFormat.jm().format(o.start),
                      title: o.item.title,
                    ),
                  for (final h in habitsLeft) _CompactRow(color: h.colorValue, time: 'Habit', title: h.name),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  for (final m in [5, 10])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: onColor, side: BorderSide(color: onColor)),
                          onPressed: () async {
                            await s.snooze(r, by: Duration(minutes: m));
                            _close();
                          },
                          child: Text('Snooze $m min'),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: onColor,
                          side: BorderSide(color: onColor, width: 1.5),
                          minimumSize: const Size.fromHeight(60),
                          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        icon: const Icon(Icons.update, size: 24),
                        label: const Text('Reschedule'),
                        onPressed: () => _reschedule(s, r),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: onColor,
                          foregroundColor: color,
                          minimumSize: const Size.fromHeight(60),
                          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                        icon: Icon(canComplete ? Icons.check : Icons.close, size: 24),
                        label: Text(canComplete ? 'Done' : 'Dismiss'),
                        onPressed: () async {
                          if (canComplete) {
                            await s.completeTakeover(r);
                          } else {
                            await s.dismissTakeover();
                          }
                          _close();
                        },
                      ),
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// One-off items move to the new time; repeating ones are reminded again then.
  Future<void> _reschedule(AppState s, TakeoverRequest r) async {
    final initial = DateTime.now().add(const Duration(hours: 1));
    final t = await pickDateTime(context, initial);
    if (t == null || !mounted) return;
    final item = r.item;
    if (item != null && !item.isRecurring) {
      await s.rescheduleItem(item, t);
      await s.dismissTakeover();
    } else {
      await s.snooze(r, by: t.difference(DateTime.now()));
    }
    _close();
  }
}

class _CompactRow extends StatelessWidget {
  const _CompactRow({required this.color, required this.time, required this.title});
  final Color color;
  final String time;
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Container(width: 4, height: 16, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(time,
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
        ]),
      );
}
