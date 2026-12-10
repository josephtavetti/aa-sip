import 'package:flutter/material.dart';

/// 12-key telephone keypad. Long-press 0 for '+'.
class Dialpad extends StatelessWidget {
  const Dialpad({super.key, required this.onKey, this.compact = false});

  final ValueChanged<String> onKey;
  final bool compact;

  static const _keys = [
    ['1', ''], ['2', 'ABC'], ['3', 'DEF'],
    ['4', 'GHI'], ['5', 'JKL'], ['6', 'MNO'],
    ['7', 'PQRS'], ['8', 'TUV'], ['9', 'WXYZ'],
    ['*', ''], ['0', '+'], ['#', ''],
  ];

  @override
  Widget build(BuildContext context) {
    final size = compact ? 64.0 : 76.0;
    return LayoutBuilder(builder: (context, _) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 18,
        runSpacing: 14,
        children: [
          for (final k in _keys)
            SizedBox(
              width: size,
              height: size,
              child: _Key(
                digit: k[0],
                letters: k[1],
                onTap: () => onKey(k[0]),
                onLongPress: k[0] == '0' ? () => onKey('+') : null,
              ),
            ),
        ],
      );
    });
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.digit, required this.letters, required this.onTap, this.onLongPress});

  final String digit;
  final String letters;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(digit, style: Theme.of(context).textTheme.headlineSmall),
            if (letters.isNotEmpty)
              Text(letters,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 1.5)),
          ],
        ),
      ),
    );
  }
}
