import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Round avatar with initials (or a person icon for plain numbers),
/// tinted with a brand-friendly colour picked from the name.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.size = 40, this.onDark = false});

  final String name;
  final double size;

  /// Translucent white style for the blue call screen.
  final bool onDark;

  static const _tones = [
    Color(0xFF2D529F), // Avetti blue
    Color(0xFF3D6FD0),
    Color(0xFF1F7A8C),
    Color(0xFF5B4BB7),
    Color(0xFF2F855A),
    Color(0xFFB4533D),
    Color(0xFF8A4F9E),
  ];

  static String initialsOf(String name) {
    final t = name.trim();
    if (t.isEmpty || RegExp(r'^[+\d\s().*#-]+$').hasMatch(t)) return '';
    final parts = t
        .replaceAll(RegExp(r'^sips?:'), '')
        .split(RegExp(r'[\s._@-]+'))
        .where((p) => p.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(p[0]))
        .toList();
    if (parts.isEmpty) return '';
    if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase();
    return parts[0].substring(0, math.min(2, parts[0].length)).toUpperCase();
  }

  static Color toneOf(String name) =>
      _tones[name.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff) % _tones.length];

  @override
  Widget build(BuildContext context) {
    final initials = initialsOf(name);
    final bg = onDark ? Colors.white.withValues(alpha: 0.16) : toneOf(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: onDark ? Border.all(color: Colors.white.withValues(alpha: 0.28), width: 1.5) : null,
      ),
      child: initials.isEmpty
          ? Icon(Icons.person_rounded, color: Colors.white, size: size * 0.56)
          : Text(
              initials,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.38,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
    );
  }
}
