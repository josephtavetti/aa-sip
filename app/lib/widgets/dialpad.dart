import 'package:flutter/material.dart';

/// 12-key telephone keypad. Long-press 0 for '+'.
class Dialpad extends StatelessWidget {
  const Dialpad({
    super.key,
    required this.onKey,
    this.keySize = 72,
    this.onDark = false,
  });

  final ValueChanged<String> onKey;
  final double keySize;

  /// Translucent white keys for the blue call screen.
  final bool onDark;

  static const rows = [
    [['1', ''], ['2', 'ABC'], ['3', 'DEF']],
    [['4', 'GHI'], ['5', 'JKL'], ['6', 'MNO']],
    [['7', 'PQRS'], ['8', 'TUV'], ['9', 'WXYZ']],
    [['*', ''], ['0', '+'], ['#', '']],
  ];

  @override
  Widget build(BuildContext context) {
    final gapH = keySize * 0.36;
    final gapV = keySize * 0.2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Padding(
            padding: EdgeInsets.symmetric(vertical: gapV / 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final k in row)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gapH / 2),
                    child: DialKey(
                      digit: k[0],
                      letters: k[1],
                      size: keySize,
                      onDark: onDark,
                      onTap: () => onKey(k[0]),
                      onLongPress: k[0] == '0' ? () => onKey('+') : null,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class DialKey extends StatelessWidget {
  const DialKey({
    super.key,
    required this.digit,
    required this.letters,
    required this.size,
    required this.onTap,
    this.onLongPress,
    this.onDark = false,
  });

  final String digit;
  final String letters;
  final double size;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final light = Theme.of(context).brightness == Brightness.light;
    final bg = onDark
        ? Colors.white.withValues(alpha: 0.12)
        : (light ? Colors.white : scheme.surfaceContainerHighest);
    final fg = onDark ? Colors.white : scheme.onSurface;
    final sub = onDark ? Colors.white.withValues(alpha: 0.6) : scheme.onSurfaceVariant;
    final symbol = digit == '*' || digit == '#';

    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: bg,
        shape: CircleBorder(
          side: onDark || !light
              ? BorderSide.none
              : BorderSide(color: scheme.outlineVariant),
        ),
        elevation: onDark || !light ? 0 : 0.6,
        shadowColor: const Color(0x33223355),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          hoverColor: (onDark ? Colors.white : scheme.primary).withValues(alpha: 0.08),
          splashColor: (onDark ? Colors.white : scheme.primary).withValues(alpha: 0.16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                digit,
                style: TextStyle(
                  fontSize: size * (symbol ? 0.42 : 0.38),
                  height: 1.1,
                  fontWeight: FontWeight.w400,
                  color: fg,
                ),
              ),
              SizedBox(
                height: size * 0.17,
                child: letters.isEmpty
                    ? null
                    : Text(
                        letters,
                        style: TextStyle(
                          fontSize: size * 0.135,
                          height: 1.0,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.6,
                          color: sub,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Big round call-action button (call / answer / decline / end).
class CallActionButton extends StatelessWidget {
  const CallActionButton({
    super.key,
    required this.color,
    required this.icon,
    required this.onTap,
    this.size = 72,
    this.label,
    this.labelColor,
    this.tooltip,
  });

  final Color color;
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final String? label;
  final Color? labelColor;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Icon(icon, color: Colors.white, size: size * 0.42),
        ),
      ),
    );
    final withTip = Tooltip(message: tooltip ?? label ?? '', child: button);
    if (label == null) return withTip;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      withTip,
      const SizedBox(height: 8),
      Text(label!,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: labelColor ?? Theme.of(context).colorScheme.onSurfaceVariant,
          )),
    ]);
  }
}
