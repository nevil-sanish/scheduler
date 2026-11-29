import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state.dart';
import 'settings_screen.dart';

/// The Google account's picture at the top right. Tap for accounts and settings;
/// swipe it sideways to switch account straight away.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onHorizontalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0).abs() > 200 && s.accountEmail != null) _switch(context);
        },
        child: IconButton(
          tooltip: s.accountEmail ?? 'Account and settings',
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => const _AccountSheet(),
          ),
          icon: Avatar(photo: s.accountPhoto, label: s.accountEmail, radius: 16),
        ),
      ),
    );
  }
}

Future<void> _switch(BuildContext context) async {
  final s = context.read<AppState>();
  try {
    await s.switchAccount();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not switch account: $e')));
    }
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, this.photo, this.label, this.radius = 18});
  final String? photo;
  final String? label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (label == null) {
      return CircleAvatar(
          radius: radius,
          backgroundColor: scheme.surfaceContainerHighest,
          child: Icon(Icons.person_outline, size: radius * 1.2));
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primary,
      foregroundImage: photo == null ? null : NetworkImage(photo!),
      child: Text(label!.substring(0, 1).toUpperCase(),
          style: TextStyle(color: scheme.onPrimary, fontSize: radius * 0.9, fontWeight: FontWeight.w600)),
    );
  }
}

class _AccountSheet extends StatelessWidget {
  const _AccountSheet();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final current = s.accountEmail;
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (current != null)
          ListTile(
            leading: Avatar(photo: s.accountPhoto, label: current),
            title: Text(s.accounts.where((a) => a.email == current).firstOrNull?.name ?? current),
            subtitle: Text(current),
            trailing: Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary),
          ),
        for (final a in s.accounts.where((a) => a.email != current))
          ListTile(
            leading: Avatar(photo: a.photo, label: a.email),
            title: Text(a.name ?? a.email),
            subtitle: Text(a.email),
            onTap: () {
              Navigator.pop(context);
              _switch(context);
            },
          ),
        ListTile(
          leading: const Icon(Icons.person_add_alt),
          title: Text(current == null ? 'Sign in with Google' : 'Add or switch account'),
          onTap: () async {
            Navigator.pop(context);
            if (current == null) {
              await s.signIn();
            } else {
              await _switch(context);
            }
          },
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.settings_outlined),
          title: const Text('Settings'),
          onTap: () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
          },
        ),
      ]),
    );
  }
}
