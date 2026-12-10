import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/call.dart';

class RecentsView extends StatelessWidget {
  const RecentsView({super.key, required this.onRedial});

  final ValueChanged<CallRecord> onRedial;

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final h = engine.history;

    if (h.isEmpty) return const Center(child: Text('No recent calls'));

    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: engine.clearHistory, child: const Text('Clear')),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: h.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final r = h[i];
              final (icon, color) = switch ((r.direction, r.outcome)) {
                (_, CallOutcome.missed) => (Icons.call_missed, Colors.red),
                (_, CallOutcome.rejected) => (Icons.call_end, Colors.red),
                (_, CallOutcome.failed) => (Icons.error_outline, Colors.orange),
                (CallDirection.incoming, _) => (Icons.call_received, Colors.green),
                (CallDirection.outgoing, _) => (Icons.call_made, Colors.blue),
              };
              return ListTile(
                leading: Icon(icon, color: color),
                title: Text(r.displayName),
                subtitle: Text('${_when(r.startedAt)} · ${_outcomeText(r)}'),
                trailing: IconButton(icon: const Icon(Icons.call), onPressed: () => onRedial(r)),
                onTap: () => onRedial(r),
              );
            },
          ),
        ),
      ],
    );
  }

  static String _outcomeText(CallRecord r) => switch (r.outcome) {
        CallOutcome.answered => _dur(r.duration),
        CallOutcome.missed => 'Missed',
        CallOutcome.rejected => 'Declined',
        CallOutcome.failed => 'Failed',
        CallOutcome.cancelled => 'Cancelled',
      };

  static String _dur(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  static String _when(DateTime t) {
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (now.year == t.year && now.month == t.month && now.day == t.day) return hm;
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} $hm';
  }
}
