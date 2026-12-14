import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_log.dart';
import '../core/softphone_engine.dart';

/// Shows recent SIP messages and engine log lines; Copy puts them on the
/// clipboard so they can be shared for troubleshooting. SIP digest auth
/// never puts the password itself on the wire, so it is not in the log.
class LogScreen extends StatelessWidget {
  const LogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('SIP log'),
        actions: [
          IconButton(
            tooltip: 'Copy all',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: AppLog.instance.dump()));
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Log copied to clipboard')));
            },
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: AppLog.instance.clear,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('Capture SIP messages',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                          const SizedBox(height: 2),
                          Text('Logs every SIP message, for troubleshooting',
                              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                        ]),
                      ),
                      Switch(value: engine.sipTrace, onChanged: engine.setSipTrace),
                    ]),
                    if (AppLog.instance.filePath != null) ...[
                      const SizedBox(height: 10),
                      const Divider(height: 1),
                      const SizedBox(height: 10),
                      Row(children: [
                        Icon(Icons.description_outlined, size: 18, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SelectableText(
                            AppLog.instance.filePath!,
                            maxLines: 2,
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy file path',
                          icon: const Icon(Icons.folder_copy_outlined, size: 20),
                          onPressed: () => Clipboard.setData(
                              ClipboardData(text: AppLog.instance.filePath!)),
                        ),
                      ]),
                    ],
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: ValueListenableBuilder<int>(
                    valueListenable: AppLog.instance.version,
                    builder: (context, _, __) {
                      final lines = AppLog.instance.lines;
                      if (lines.isEmpty) {
                        return Center(
                          child: Text('No log entries yet',
                              style: TextStyle(color: scheme.onSurfaceVariant)),
                        );
                      }
                      return ListView.builder(
                        reverse: true, // newest at the bottom, auto-scrolled
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: lines.length,
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                          child: SelectableText(
                            lines[lines.length - 1 - i],
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontFamilyFallback: ['Menlo', 'Consolas', 'Roboto Mono'],
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
