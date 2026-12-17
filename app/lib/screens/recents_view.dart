import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/contact_book.dart';
import '../core/softphone_engine.dart';
import '../models/call.dart';
import '../theme/brand.dart';
import '../widgets/avatar.dart';

class RecentsView extends StatefulWidget {
  const RecentsView({super.key, required this.onRedial, this.compact = false, this.onSeeAll});

  final ValueChanged<CallRecord> onRedial;

  /// Side-panel version for wide windows: header + latest calls only.
  final bool compact;
  final VoidCallback? onSeeAll;

  @override
  State<RecentsView> createState() => _RecentsViewState();
}

class _RecentsViewState extends State<RecentsView> {
  bool _missedOnly = false;

  static bool _isMissed(CallRecord r) =>
      r.direction == CallDirection.incoming &&
      (r.outcome == CallOutcome.missed || r.outcome == CallOutcome.rejected);

  Future<void> _confirmClear(SoftphoneEngine engine) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear recent calls?'),
        content: const Text('This removes the whole call history on this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true) engine.clearHistory();
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final scheme = Theme.of(context).colorScheme;
    final all = engine.history;
    final items = _missedOnly ? all.where(_isMissed).toList() : all;

    // flatten into day headers + rows
    final rows = <Object>[];
    String? lastDay;
    for (final r in items) {
      final d = _dayLabel(r.startedAt);
      if (d != lastDay) {
        rows.add(d);
        lastDay = d;
      }
      rows.add(r);
    }

    if (widget.compact) {
      final latest = all.take(30).toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
          child: Row(children: [
            Expanded(child: Text('Recent calls', style: Theme.of(context).textTheme.titleMedium)),
            if (widget.onSeeAll != null && all.isNotEmpty)
              TextButton(onPressed: widget.onSeeAll, child: const Text('See all')),
          ]),
        ),
        Expanded(
          child: latest.isEmpty
              ? Center(
                  child: Text('No recent calls', style: TextStyle(color: scheme.onSurfaceVariant)))
              : ListView.builder(
                  itemCount: latest.length,
                  itemBuilder: (context, i) => _RecentTile(
                    record: latest[i],
                    missed: _isMissed(latest[i]),
                    compact: true,
                    onCall: () => widget.onRedial(latest[i]),
                  ),
                ),
        ),
      ]);
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Row(children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('All')),
                  ButtonSegment(value: true, label: Text('Missed')),
                ],
                selected: {_missedOnly},
                onSelectionChanged: (s) => setState(() => _missedOnly = s.first),
              ),
              const Spacer(),
              if (all.isNotEmpty)
                IconButton(
                  tooltip: 'Clear history',
                  onPressed: () => _confirmClear(engine),
                  icon: Icon(Icons.delete_outline_rounded, color: scheme.onSurfaceVariant),
                ),
            ]),
          ),
          Expanded(
            child: items.isEmpty
                ? _Empty(missed: _missedOnly)
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      if (row is String) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                          child: Text(row.toUpperCase(),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.8,
                                color: scheme.onSurfaceVariant,
                              )),
                        );
                      }
                      return _RecentTile(
                        record: row as CallRecord,
                        missed: _isMissed(row),
                        onCall: () => widget.onRedial(row),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }

  static String _dayLabel(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const wd = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    if (diff < 7) return wd[t.weekday - 1];
    return '${mo[t.month - 1]} ${t.day}${t.year == now.year ? '' : ', ${t.year}'}';
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({
    required this.record,
    required this.missed,
    required this.onCall,
    this.compact = false,
  });

  final CallRecord record;
  final bool missed;
  final bool compact;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = record;
    final (icon, color, what) = switch ((r.direction, r.outcome)) {
      (CallDirection.incoming, CallOutcome.missed) => (Icons.call_missed_rounded, Brand.red, 'Missed'),
      (CallDirection.incoming, CallOutcome.rejected) => (Icons.call_missed_rounded, Brand.red, 'Declined'),
      (_, CallOutcome.failed) => (Icons.error_outline_rounded, Brand.amber, 'Failed'),
      (CallDirection.outgoing, CallOutcome.cancelled) =>
        (Icons.call_made_rounded, scheme.onSurfaceVariant, 'Cancelled'),
      (CallDirection.outgoing, CallOutcome.missed) =>
        (Icons.call_made_rounded, scheme.onSurfaceVariant, 'No answer'),
      (CallDirection.outgoing, CallOutcome.rejected) =>
        (Icons.call_made_rounded, scheme.onSurfaceVariant, 'Busy'),
      (CallDirection.incoming, _) => (Icons.call_received_rounded, Brand.green, 'Incoming'),
      (CallDirection.outgoing, _) => (Icons.call_made_rounded, scheme.primary, 'Outgoing'),
    };
    final base = r.outcome == CallOutcome.answered ? '$what · ${_dur(r.duration)}' : what;
    final detail = [base, if (r.callerName != null) r.callerName!, if (r.reason != null) r.reason!].join(' · ');

    final title = r.callerName ??
        Provider.of<ContactBook?>(context)?.forTarget(r.callbackTarget)?.name ??
        r.displayName;

    return InkWell(
      onTap: onCall,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Avatar(name: title, size: compact ? 36 : 42),
          SizedBox(width: compact ? 12 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 14 : 15.5,
                      fontWeight: FontWeight.w600,
                      color: missed ? Brand.red : scheme.onSurface,
                    )),
                const SizedBox(height: 3),
                Row(children: [
                  Icon(icon, size: 15, color: color),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                  ),
                ]),
              ],
            ),
          ),
          Text(compact ? _shortWhen(r.startedAt) : _time(r.startedAt),
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Call back',
            icon: Icon(Icons.call_outlined, color: scheme.primary),
            onPressed: onCall,
          ),
        ]),
      ),
    );
  }

  static String _dur(Duration d) {
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  static String _shortWhen(DateTime t) {
    final now = DateTime.now();
    final d = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
    if (d == 0) return _time(t);
    if (d == 1) return 'Yesterday';
    return '${t.month}/${t.day}';
  }

  static String _time(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.missed});

  final bool missed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
          child: Icon(missed ? Icons.call_missed_rounded : Icons.history_rounded,
              size: 38, color: scheme.primary),
        ),
        const SizedBox(height: 16),
        Text(missed ? 'No missed calls' : 'No recent calls',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text('Calls you make and receive will appear here.',
            style: TextStyle(color: scheme.onSurfaceVariant)),
      ]),
    );
  }
}
