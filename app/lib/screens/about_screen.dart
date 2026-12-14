import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One open-source component and its license, parsed from
/// assets/THIRD_PARTY_NOTICES.md ("## <name> <version>" sections).
class Notice {
  Notice(this.name, this.version, this.license, this.source, this.text);

  final String name;
  final String version;
  final String license;
  final String source;
  final String text; // full license + copyright, as published

  static String _licenseName(String spdx) => switch (spdx.trim()) {
        'BSD-3-Clause' => 'BSD 3-Clause License',
        'Apache-2.0' => 'Apache License 2.0',
        'MIT' => 'MIT License',
        final other => other,
      };

  static Future<List<Notice>> load() async {
    final md = await rootBundle.loadString('assets/THIRD_PARTY_NOTICES.md');
    final out = <Notice>[];
    final sections = md.split(RegExp(r'^## ', multiLine: true)).skip(1);
    for (final sec in sections) {
      final lines = sec.split('\n');
      final head = lines.first.trim().split(' ');
      final version = head.length > 1 ? head.last : '';
      final name = head.length > 1 ? head.sublist(0, head.length - 1).join(' ') : head.first;
      final lic = RegExp(r'^License:\s*(.+?)\s*$', multiLine: true).firstMatch(sec)?.group(1) ?? '';
      final src = RegExp(r'^Source:\s*(.+?)\s*$', multiLine: true).firstMatch(sec)?.group(1) ?? '';
      final body = RegExp(r'```\n([\s\S]*?)```').firstMatch(sec)?.group(1)?.trim() ?? '';
      out.add(Notice(name == 'Opus' ? 'Opus audio codec' : name, version,
          _licenseName(lic.split(' ').first), src, body));
    }
    // main components first
    const order = ['baresip', 'libre', 'Opus audio codec', 'OpenSSL'];
    int rank(Notice n) => order.contains(n.name) ? order.indexOf(n.name) : order.length;
    out.sort((a, b) => rank(a).compareTo(rank(b)));
    return out;
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, required this.coreVersion});

  final String coreVersion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
            children: [
              Center(
                child: Image.asset(
                  dark
                      ? 'assets/branding/avetti_talk_logo_white.png'
                      : 'assets/branding/avetti_talk_logo.png',
                  height: 52,
                  semanticLabel: 'Avetti Talk',
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: Text('Version 0.1.0 · core $coreVersion',
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 28),
              const _SectionLabel('LEGAL'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  title: const Text('Open-source licenses',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('baresip, libre, Opus, OpenSSL and more'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const LicensesScreen())),
                ),
              ),
              const SizedBox(height: 40),
              Text(
                '© 2026 Avetti.com Corporation\n'
                'Avetti Talk uses open-source software.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, height: 1.5, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LicensesScreen extends StatelessWidget {
  const LicensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Open-source licenses')),
      body: FutureBuilder<List<Notice>>(
        future: Notice.load(),
        builder: (context, snap) {
          final notices = snap.data ?? const <Notice>[];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Avetti Talk is built with these open-source components. '
                      'Tap one to read its full license and copyright notice.',
                      style: TextStyle(height: 1.5, color: scheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const _SectionLabel('CALLING ENGINE'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (var i = 0; i < notices.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          title: Text(notices[i].name,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('${notices[i].version} · ${notices[i].license}'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => LicenseTextScreen(notice: notices[i]))),
                        ),
                      ],
                      if (snap.connectionState != ConnectionState.done)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  const _SectionLabel('APP FRAMEWORK'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      title: const Text('Flutter and Dart packages',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text('Flutter, provider, shared_preferences and others'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showLicensePage(
                        context: context,
                        applicationName: 'Avetti Talk',
                        applicationVersion: '0.1.0',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class LicenseTextScreen extends StatelessWidget {
  const LicenseTextScreen({super.key, required this.notice});

  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(notice.name)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            children: [
              Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.description_outlined, size: 14, color: scheme.onPrimaryContainer),
                    const SizedBox(width: 6),
                    Text(notice.license,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onPrimaryContainer)),
                  ]),
                ),
                Text(notice.version, style: TextStyle(color: scheme.onSurfaceVariant)),
              ]),
              if (notice.source.isNotEmpty) ...[
                const SizedBox(height: 8),
                SelectableText(notice.source,
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              ],
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    notice.text,
                    style: const TextStyle(
                        fontFamily: 'monospace',
                        fontFamilyFallback: ['Menlo', 'Consolas', 'Roboto Mono'],
                        fontSize: 12,
                        height: 1.55),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: notice.text));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('License text copied')));
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copy license text'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            )),
      );
}
