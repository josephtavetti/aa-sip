import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/account.dart';
import '../models/call.dart';

/// Persists accounts (prefs), passwords (Keychain / Keystore) and history.
class AccountStore {
  static const _kAccounts = 'accounts_v1';
  static const _kHistory = 'call_history_v1';
  static const _kDnd = 'dnd_v1';
  static const _kTheme = 'theme_v1';
  static const _maxHistory = 200;

  // macOS: the default "data protection" keychain needs a keychain-access-
  // groups entitlement, which only works with an Apple Developer signing
  // identity. The login keychain works for ad-hoc signed test builds too.
  final _secure = const FlutterSecureStorage(
    mOptions: MacOsOptions(useDataProtectionKeyChain: false),
  );

  Future<List<SipAccount>> loadAccounts() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_kAccounts);
    return s == null ? [] : SipAccount.listFromJson(s);
  }

  Future<void> saveAccounts(List<SipAccount> accounts) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kAccounts, SipAccount.listToJson(accounts));
  }

  Future<String?> loadPassword(String accountId) =>
      _secure.read(key: 'pw_$accountId');

  Future<void> savePassword(String accountId, String password) =>
      _secure.write(key: 'pw_$accountId', value: password);

  Future<void> deletePassword(String accountId) =>
      _secure.delete(key: 'pw_$accountId');

  Future<List<CallRecord>> loadHistory() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_kHistory);
    return s == null ? [] : CallRecord.listFromJson(s);
  }

  Future<void> saveHistory(List<CallRecord> history) async {
    final p = await SharedPreferences.getInstance();
    final trimmed =
        history.length > _maxHistory ? history.sublist(0, _maxHistory) : history;
    await p.setString(_kHistory, CallRecord.listToJson(trimmed));
  }

  Future<bool> loadDnd() async =>
      (await SharedPreferences.getInstance()).getBool(_kDnd) ?? false;

  Future<void> saveDnd(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kDnd, v);

  /// 'system', 'light' or 'dark'.
  Future<String> loadTheme() async =>
      (await SharedPreferences.getInstance()).getString(_kTheme) ?? 'system';

  Future<void> saveTheme(String v) async =>
      (await SharedPreferences.getInstance()).setString(_kTheme, v);
}
