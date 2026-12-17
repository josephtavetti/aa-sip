import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/contact.dart';
import 'app_log.dart';

/// Contacts saved on this device.
class ContactBook extends ChangeNotifier {
  static const _key = 'contacts_v1';

  final List<Contact> _all = [];
  bool loaded = false;

  /// Sorted by name.
  List<Contact> get all => List.unmodifiable(_all);

  List<Contact> search(String query) => _all.where((c) => c.matches(query)).toList();

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    _all.clear();
    if (raw != null) {
      try {
        for (final j in jsonDecode(raw) as List) {
          _all.add(Contact.fromJson((j as Map).cast<String, dynamic>()));
        }
      } catch (e) {
        AppLog.instance.add('Contacts: could not read saved contacts ($e)');
      }
    }
    _sort();
    loaded = true;
    notifyListeners();
  }

  /// Tests and screenshots: contacts without touching storage.
  @visibleForTesting
  void seed(List<Contact> contacts) {
    _all
      ..clear()
      ..addAll(contacts);
    _sort();
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final c in _all) c.toJson()]));
  }

  void _sort() => _all.sort((a, b) => a.sortKey.compareTo(b.sortKey));

  static String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Future<void> upsert(Contact c) async {
    final i = _all.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      _all[i] = c;
    } else {
      _all.add(c);
    }
    _sort();
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    _all.removeWhere((c) => c.id == id);
    notifyListeners();
    await _save();
  }

  Contact? byId(String id) {
    for (final c in _all) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The contact a call came from or went to, for names in Recents and on
  /// the keypad. Matches SIP usernames and the last 9+ digits of numbers.
  Contact? forTarget(String target) {
    final t = target.trim().toLowerCase();
    if (t.isEmpty) return null;
    final user = RegExp(r'^(?:sips?:)?([^@;>]+)').firstMatch(t)?.group(1) ?? t;
    final digits = user.replaceAll(RegExp(r'\D'), '');
    final isNumber = RegExp(r'^\+?[\d\s().-]+$').hasMatch(user);
    for (final c in _all) {
      for (final e in c.entries) {
        if (e.isSip) {
          final eu = RegExp(r'^(?:sips?:)?([^@;>]+)').firstMatch(e.value.trim().toLowerCase())?.group(1);
          if (!isNumber && eu == user) return c;
        } else if (isNumber && digits.length >= 7) {
          final ed = e.digits;
          final n = digits.length < 9 ? digits.length : 9;
          if (ed.length >= n && ed.substring(ed.length - n) == digits.substring(digits.length - n)) {
            return c;
          }
        }
      }
    }
    return null;
  }

  /// Keypad suggestion: contacts whose numbers contain the typed digits, or
  /// (when letters are typed) whose name or SIP username contains them.
  List<(Contact, ContactEntry)> suggest(String typed, {int max = 2}) {
    final q = typed.trim().toLowerCase();
    final out = <(Contact, ContactEntry)>[];
    if (q.isEmpty) return out;
    final digitsOnly = RegExp(r'^[\d\s()+*#.-]+$').hasMatch(q);
    final qd = q.replaceAll(RegExp(r'\D'), '');
    for (final c in _all) {
      ContactEntry? hit;
      if (digitsOnly) {
        if (qd.length < 3) break;
        for (final e in c.phones) {
          if (e.digits.contains(qd)) {
            hit = e;
            break;
          }
        }
      } else if (q.length >= 2) {
        final sip = c.sip;
        for (final e in sip) {
          if (e.value.toLowerCase().contains(q)) {
            hit = e;
            break;
          }
        }
        if (hit == null && c.name.toLowerCase().contains(q) && c.entries.isNotEmpty) {
          hit = sip.isNotEmpty ? sip.first : c.entries.first;
        }
      }
      if (hit != null) out.add((c, hit));
      if (out.length >= max) break;
    }
    return out;
  }
}
