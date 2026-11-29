import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/alarms.dart';

/// What the app needs from Android to ring on time and show the alarm screen.
class PermissionStatus {
  PermissionStatus(this.battery, this.overlay, this.exact);
  final bool battery;
  final bool overlay;
  final bool exact;
  bool get allGood => battery && overlay && exact;

  static Future<PermissionStatus> read() async => PermissionStatus(
        await Alarms.instance.ignoresBattery(),
        await Alarms.instance.canOverlay(),
        await Alarms.instance.canExact(),
      );
}

/// Shows the permission sheet once after install (and again from [ensureAlarmPermissions]).
Future<void> maybeShowFirstRunPermissions(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool('permissions_asked') ?? false) return;
  await prefs.setBool('permissions_asked', true);
  await Alarms.instance.requestBasicPermissions();
  if (!context.mounted) return;
  if ((await PermissionStatus.read()).allGood || !context.mounted) return;
  await showPermissionSheet(context);
}

/// Before creating an alarm: ask for anything still missing.
Future<void> ensureAlarmPermissions(BuildContext context) async {
  await Alarms.instance.requestBasicPermissions();
  if ((await PermissionStatus.read()).allGood || !context.mounted) return;
  await showPermissionSheet(context);
}

Future<void> showPermissionSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _PermissionSheet(),
    );

class _PermissionSheet extends StatefulWidget {
  const _PermissionSheet();
  @override
  State<_PermissionSheet> createState() => _PermissionSheetState();
}

class _PermissionSheetState extends State<_PermissionSheet> with WidgetsBindingObserver {
  PermissionStatus? _st;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Re-check when the user comes back from Android settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final st = await PermissionStatus.read();
    if (mounted) setState(() => _st = st);
  }

  Widget _row(bool? ok, IconData icon, String title, String why, VoidCallback onTap) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(why),
        trailing: ok == true
            ? Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary)
            : FilledButton.tonal(onPressed: onTap, child: const Text('Allow')),
      );

  @override
  Widget build(BuildContext context) {
    final st = _st;
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Let alarms ring on time', style: Theme.of(context).textTheme.titleLarge),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Android needs these so alarms and reminders are not delayed or blocked.'),
        ),
        _row(st?.battery, Icons.battery_saver, 'Ignore battery optimisation',
            'Stops the phone from killing alarms to save battery', Alarms.instance.requestIgnoreBattery),
        _row(st?.overlay, Icons.open_in_new, 'Display over other apps',
            'Lets the alarm screen appear while you use the phone', Alarms.instance.openOverlaySettings),
        _row(st?.exact, Icons.alarm, 'Alarms and reminders', 'Rings at the exact minute', Alarms.instance.requestExact),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => Navigator.pop(context), child: Text(st?.allGood == true ? 'Done' : 'Later')),
          ),
        ),
      ]),
    );
  }
}
