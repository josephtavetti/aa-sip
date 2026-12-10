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
    return Scaffold(
      appBar: AppBar(
        title: const Text('SIP log'),
        actions: [
          IconButton(
            tooltip: 'Copy all',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: AppLog.instance.dump()));
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Log copied to clipboard')));
            },
          ),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_outline),
            onPressed: AppLog.instance.clear,
          ),
        ],
      ),
      body: Column(children: [
        SwitchListTile(
          title: const Text('Capture SIP messages'),
          subtitle: const Text('On by default. Logs every SIP message.'),
          value: engine.sipTrace,
          onChanged: engine.setSipTrace,
        ),
        if (AppLog.instance.filePath != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.description_outlined),
            title: const Text('Log file (kept after a crash)'),
            subtitle: SelectableText(
                '${AppLog.instance.filePath}\nprevious session: ${AppLog.instance.previousFilePath}'),
            trailing: IconButton(
              tooltip: 'Copy file path',
              icon: const Icon(Icons.folder_copy_outlined),
              onPressed: () => Clipboard.setData(
                  ClipboardData(text: AppLog.instance.filePath!)),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: AppLog.instance.version,
            builder: (context, _, __) {
              final lines = AppLog.instance.lines;
              if (lines.isEmpty) {
                return const Center(child: Text('No log entries yet'));
              }
              return ListView.builder(
                reverse: true, // newest at the bottom, auto-scrolled
                itemCount: lines.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: SelectableText(
                    lines[lines.length - 1 - i],
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
