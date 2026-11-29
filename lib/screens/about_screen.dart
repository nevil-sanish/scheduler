import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'onboarding.dart';

const appVersion = '1.0.0';
const buyMeACoffee = 'https://buymeacoffee.com/nevilsanish';
const upiId = 'nevilsanish@oksbi';
final upiLink =
    'upi://pay?pa=$upiId&pn=${Uri.encodeComponent('Nevil Sanish')}&cu=INR&tn=${Uri.encodeComponent('Support Agentic Scheduler')}';
const repo = 'https://github.com/nevil-sanish/scheduler';
const developerGithub = 'https://github.com/nevil-sanish';

Future<bool> openUrl(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    Widget card(String title, List<Widget> children) => Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
    Widget link(IconData icon, String title, VoidCallback onTap, {String? subtitle}) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          card('About the developer', [
            Text('Nevil Mathew Sanish', style: t.titleSmall),
            const SizedBox(height: 6),
            Text(
              'I build Agentic Scheduler on my own: one place for your Google Calendar, Google Tasks, habits and alarms, '
              'with an assistant that can change any of it for you. There is no server: your data stays on your phone '
              'and in your Google account, and the assistant uses your own Gemini key.',
              style: t.bodyMedium?.copyWith(height: 1.4),
            ),
            link(Icons.code, 'GitHub', () => openUrl(developerGithub), subtitle: 'github.com/nevil-sanish'),
            link(
              Icons.bug_report_outlined,
              'Report a bug or suggest an idea',
              () => openUrl('$repo/issues/new'),
              subtitle: 'github.com/nevil-sanish/scheduler',
            ),
          ]),
          card('Support the app', [
            const Text('The app is free, with no ads. Support is optional and helps future work.'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => openUrl(buyMeACoffee),
                    icon: const Icon(Icons.local_cafe),
                    label: const Text('Buy a coffee'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (await openUrl(upiLink)) return;
                      await Clipboard.setData(const ClipboardData(text: upiId));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('No UPI app found. UPI ID $upiId copied.')));
                      }
                    },
                    icon: const Icon(Icons.currency_rupee),
                    label: const Text('UPI'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                onPressed: () async {
                  await Clipboard.setData(const ClipboardData(text: upiId));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('UPI ID copied')));
                  }
                },
                child: Text('UPI ID: $upiId · tap to copy', style: t.bodySmall?.copyWith(color: scheme.primary)),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => open(LegalScreen.refund),
                child: const Text('Paid by mistake? Refund within 7 days'),
              ),
            ),
          ]),
          card('Legal', [
            link(
              Icons.auto_stories_outlined,
              'Introduction',
              () => open(const OnboardingScreen()),
              subtitle: 'What the app can do',
            ),
            link(Icons.privacy_tip_outlined, 'Privacy Policy', () => open(LegalScreen.privacy)),
            link(Icons.gavel_outlined, 'Terms of Use', () => open(LegalScreen.terms)),
            link(Icons.receipt_long_outlined, 'Support and Refund Policy', () => open(LegalScreen.refund)),
            link(
              Icons.article_outlined,
              'Licenses',
              () => showLicensePage(
                context: context,
                applicationName: 'Agentic Scheduler',
                applicationVersion: appVersion,
              ),
            ),
          ]),
          Center(child: Text('Agentic Scheduler $appVersion', style: t.bodySmall)),
        ],
      ),
    );
  }
}

/// A legal text bundled with the app, so it reads offline. The same files are in assets/legal/ on GitHub.
class LegalScreen extends StatelessWidget {
  const LegalScreen({required this.title, required this.asset, super.key});
  final String title;
  final String asset;

  static const privacy = LegalScreen(title: 'Privacy Policy', asset: 'assets/legal/privacy.md');
  static const terms = LegalScreen(title: 'Terms of Use', asset: 'assets/legal/terms.md');
  static const refund = LegalScreen(title: 'Support and Refund Policy', asset: 'assets/legal/refund.md');

  // Headings, bullets and paragraphs with **bold** runs: all the documents use.
  static List<Widget> render(BuildContext context, String md) {
    final t = Theme.of(context).textTheme;
    TextSpan runs(String s, TextStyle? base) {
      final parts = s.split('**');
      return TextSpan(
        style: base,
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(
              text: parts[i],
              style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null,
            ),
        ],
      );
    }

    return [
      for (final raw in md.split('\n'))
        if (raw.trim().isEmpty)
          const SizedBox(height: 8)
        else if (raw.startsWith('## '))
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Text(raw.substring(3), style: t.titleMedium),
          )
        else if (raw.startsWith('# '))
          Text(raw.substring(2), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700))
        else if (raw.startsWith('- '))
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 3, bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(padding: EdgeInsets.only(top: 7, right: 10), child: Icon(Icons.circle, size: 6)),
                Expanded(child: SelectableText.rich(runs(raw.substring(2), t.bodyMedium?.copyWith(height: 1.4)))),
              ],
            ),
          )
        else
          SelectableText.rich(runs(raw, t.bodyMedium?.copyWith(height: 1.45))),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: FutureBuilder<String>(
      future: DefaultAssetBundle.of(context).loadString(asset),
      builder: (context, snap) => snap.hasData
          ? ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: render(context, snap.data!))
          : const Center(child: CircularProgressIndicator()),
    ),
  );
}
