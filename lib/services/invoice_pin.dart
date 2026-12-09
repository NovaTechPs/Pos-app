import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';
import 'api_config.dart';

/// The 4-digit code the manager gives each employee, on the website's employee
/// form, for opening previous invoices.
///
/// The server sends only a salt and a hash, at login and on `/invoice-pin`; the
/// app keeps the last one in secure storage and checks the code itself, so it
/// works without internet. No code set: previous invoices open freely. Five
/// wrong tries lock it for a minute so someone holding the device cannot guess.
class InvoicePin {
  InvoicePin._();

  static FlutterSecureStorage storage = const FlutterSecureStorage();
  static const length = 4;
  static const maxAttempts = 5;
  static const lockout = Duration(minutes: 1);

  static final Map<String, int> _failures = {};
  static final Map<String, DateTime> _lockedUntil = {};

  /// Tests about browsing invoices, not about the code, skip asking for it.
  static bool skipForTests = false;

  /// Tests move the clock instead of waiting a minute.
  static DateTime Function() now = DateTime.now;

  static String _account(Map user) => '${user['tenant_id']}_${user['id']}';
  static String _key(Map user) => 'wasla_invoice_pin_${_account(user)}';

  /// The server's recipe: sha256("wasla-invoice-pin|salt|code").
  static String hash(String salt, String pin) =>
      sha256.convert(utf8.encode('wasla-invoice-pin|$salt|$pin')).toString();

  static bool valid(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);

  /// Keeps what the server sent: `{salt, hash}`, or null when there is no code.
  static Future<void> remember(Map user, Object? pin) async {
    if (pin is Map && pin['salt'] is String && pin['hash'] is String) {
      await storage.write(
        key: _key(user),
        value: jsonEncode({'salt': pin['salt'], 'hash': pin['hash']}),
      );
    } else {
      await storage.delete(key: _key(user));
    }
  }

  /// Picks up a code the manager set or changed since login. Offline, or when
  /// the server does not answer quickly, the saved one stays.
  static Future<void> refresh(Map user) async {
    if (ApiClient.offline.value) return;
    try {
      final response = await ApiClient.get(
        Uri.parse('${ApiConfig.baseUrl}/invoice-pin'),
        timeout: const Duration(seconds: 6),
      );
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body);
      if (data is Map && data.containsKey('invoice_pin')) {
        await remember(user, data['invoice_pin']);
      }
    } catch (_) {
      // The saved code still applies.
    }
  }

  static Future<Map?> _saved(Map user) async {
    final raw = await storage.read(key: _key(user));
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw);
      return data is Map ? data : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isSet(Map user) async => (await _saved(user)) != null;

  /// How long the code stays locked after too many wrong tries, or null.
  static Duration? lockedFor(Map user) {
    final until = _lockedUntil[_account(user)];
    if (until == null) return null;
    final left = until.difference(now());
    if (left <= Duration.zero) {
      _lockedUntil.remove(_account(user));
      return null;
    }
    return left;
  }

  /// Whether [pin] is the manager's code. Wrong tries count toward the lockout.
  static Future<bool> check(Map user, String pin) async {
    if (lockedFor(user) != null) return false;
    final saved = await _saved(user);
    if (saved != null && hash('${saved['salt']}', pin) == saved['hash']) {
      _failures.remove(_account(user));
      return true;
    }
    final failures = (_failures[_account(user)] ?? 0) + 1;
    if (failures >= maxAttempts) {
      _failures.remove(_account(user));
      _lockedUntil[_account(user)] = now().add(lockout);
    } else {
      _failures[_account(user)] = failures;
    }
    return false;
  }

  /// Tries left before the lockout.
  static int attemptsLeft(Map user) =>
      maxAttempts - (_failures[_account(user)] ?? 0);

  static void resetForTests() {
    _failures.clear();
    _lockedUntil.clear();
    now = DateTime.now;
  }
}
