/// Turns whatever the user typed into something a SIP server accepts.
///
/// - SIP addresses ("sip:...", "user@host") are only stripped of whitespace.
/// - Phone numbers lose formatting: spaces, brackets, dashes, dots, slashes.
/// - Vanity letters map to keypad digits ("1-800-FLOWERS" -> 18003569377).
/// - International prefixes "00" (and "011" in North America) become "+".
/// - With a [defaultCountryCode] (digits, e.g. "1" or "63"), national numbers
///   become E.164: "(647) 215-5895" -> "+16472155895",
///   "0917 123 4567" (code 63) -> "+639171234567".
/// - Short numbers (extensions, <= 6 digits) and feature codes with * or #
///   are left alone.
String normalizeDialString(String input, {String defaultCountryCode = ''}) {
  final t = input.trim();
  final lower = t.toLowerCase();
  if (t.contains('@') || lower.startsWith('sip:') || lower.startsWith('sips:')) {
    return t.replaceAll(RegExp(r'\s'), '');
  }

  // strip formatting characters
  var s = t.replaceAll(RegExp(r'[\s()\-. ‐-―/]'), '');

  // vanity numbers: letters -> keypad digits (only if it is otherwise a number)
  // (must start with a digit and be phone-length, so SIP user names such as
  // "jtorres2" are not touched)
  if (RegExp(r'^\+?[0-9][0-9A-Za-z*#]{9,}$').hasMatch(s) &&
      RegExp(r'[A-Za-z]').hasMatch(s)) {
    s = s.toUpperCase().split('').map(_keypadDigit).join();
  }
  if (!RegExp(r'^\+?[0-9*#]+$').hasMatch(s)) return s; // a SIP user name etc.

  if (s.startsWith('+')) return s;

  final cc = defaultCountryCode.replaceAll(RegExp(r'[^0-9]'), '');

  // international access prefixes
  if (s.startsWith('00') && s.length > 4) return '+${s.substring(2)}';
  if (cc == '1' && s.startsWith('011') && s.length > 5) return '+${s.substring(3)}';

  // extensions and feature codes stay as typed
  if (s.contains('*') || s.contains('#') || s.length <= 6 || cc.isEmpty) return s;

  if (cc == '1') {
    // North American Numbering Plan
    if (s.length == 10) return '+1$s';
    if (s.length == 11 && s.startsWith('1')) return '+$s';
    return s;
  }
  if (s.startsWith('0')) return '+$cc${s.substring(1)}'; // national trunk prefix
  if (s.startsWith(cc) && s.length >= cc.length + 8) return '+$s';
  return '+$cc$s';
}

String _keypadDigit(String c) {
  const map = {
    'ABC': '2', 'DEF': '3', 'GHI': '4', 'JKL': '5',
    'MNO': '6', 'PQRS': '7', 'TUV': '8', 'WXYZ': '9',
  };
  for (final e in map.entries) {
    if (e.key.contains(c)) return e.value;
  }
  return c;
}
