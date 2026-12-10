import 'package:flutter/material.dart';

import '../core/softphone_engine.dart';

/// Small coloured dot + label showing an account's registration state.
class RegBadge extends StatelessWidget {
  const RegBadge({super.key, required this.status});

  final RegStatus? status;

  @override
  Widget build(BuildContext context) {
    final s = status ?? const RegStatus(RegState.off);
    final (color, label) = switch (s.state) {
      RegState.registered => (Colors.green, 'Online'),
      RegState.registering => (Colors.orange, 'Connecting'),
      RegState.failed => (Colors.red, 'Failed'),
      RegState.off => (Colors.grey, 'Offline'),
    };
    return Tooltip(
      message: s.detail.isEmpty ? label : '$label: ${s.detail}',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelMedium),
      ]),
    );
  }
}
