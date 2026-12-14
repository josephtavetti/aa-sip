import 'package:flutter/material.dart';

import '../core/softphone_engine.dart';
import '../theme/brand.dart';

/// Pill showing an account's registration state (dot + label).
class RegBadge extends StatelessWidget {
  const RegBadge({super.key, required this.status, this.dotOnly = false});

  final RegStatus? status;
  final bool dotOnly;

  static (Color, String) styleOf(RegStatus? status) {
    final s = status ?? const RegStatus(RegState.off);
    return switch (s.state) {
      RegState.registered => (Brand.green, 'Online'),
      RegState.registering => (Brand.amber, 'Connecting'),
      RegState.failed => (Brand.red, 'Failed'),
      RegState.off => (Brand.grey, 'Offline'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = status ?? const RegStatus(RegState.off);
    final (color, label) = styleOf(s);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    return Tooltip(
      message: s.detail.isEmpty ? label : '$label: ${s.detail}',
      child: dotOnly
          ? dot
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                dot,
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color.lerp(color, dark ? Colors.white : Colors.black, dark ? 0.35 : 0.25),
                    )),
              ]),
            ),
    );
  }
}
