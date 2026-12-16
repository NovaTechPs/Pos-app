import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'offline_store.dart';

/// The server cannot be reached and this device has no copy of the page.
class SavedCopyMissing extends ApiException {
  const SavedCopyMissing(super.message);
}

/// Pages that are only read (reports, statistics, statements, visits): each one opened online
/// is kept on the device, and shown again with its date when the server cannot be reached.
class SavedCopy {
  const SavedCopy._();

  /// Set on a page that came from the device: when it was read from the server (UTC).
  static const savedAtKey = 'offline_saved_at';

  /// Set with [savedAtKey] when the copy covers another period than the one asked for.
  static const otherPeriodKey = 'offline_other_period';

  /// Pages kept per account; the oldest is dropped first.
  static const limit = 150;

  static const _period = {'from', 'to'};

  static DateTime? savedAt(Map? page) =>
      DateTime.tryParse('${page?[savedAtKey] ?? ''}')?.toLocal();

  /// Reads [uri] from the server; without a connection, the copy kept on this device. A report
  /// never opened for the asked dates shows its latest copy with the same filters instead.
  /// An answer from the server, even a refusal, is never replaced by a saved copy.
  static Future<Map<String, dynamic>> read(Uri uri) async {
    final token = ApiClient.token;
    final store = ApiClient.sessionExpired.value
        ? null
        : ApiClient.offlineStore;
    // Already known offline: only a short wait before the saved copy.
    final short =
        ApiClient.offline.value && store != null && await store.hasCached(uri);
    try {
      final response = await ApiClient.get(
        uri,
        timeout: short ? ApiClient.savedCopyWait : null,
      );
      final data = await ApiException.decodeAsync(response);
      if (store != null && ApiClient.token == token) {
        await _keep(store, uri, utf8.decode(response.bodyBytes));
      }
      return data;
    } on http.ClientException {
      return _saved(store, uri);
    } on TimeoutException {
      return _saved(store, uri);
    }
  }

  /// Replaces the copy of [uri] after a change made online.
  static Future<void> keep(Uri uri, Map<String, dynamic> page) async {
    final store = ApiClient.offlineStore;
    if (store != null) await _keep(store, uri, jsonEncode(page));
  }

  static Future<Map<String, dynamic>> _saved(
    OfflineStore? store,
    Uri uri,
  ) async {
    if (store != null) {
      var found = uri;
      var copy = await store.cached(uri);
      if (copy == null && _firstPage(uri)) {
        final wanted = _withoutPeriod(uri);
        for (final kept in (await _index(store)).reversed) {
          final other = Uri.parse(kept);
          if (!_firstPage(other) || _withoutPeriod(other) != wanted) continue;
          copy = await store.cached(other);
          found = other;
          if (copy != null) break;
        }
      }
      if (copy != null) {
        return {
          ...Map<String, dynamic>.from(jsonDecode(copy['body'] as String)),
          savedAtKey: copy['saved_at'],
          if (found != uri) otherPeriodKey: true,
        };
      }
    }
    throw const SavedCopyMissing(
      'تعذر الوصول إلى الخادم، ولا توجد نسخة محفوظة من هذه الصفحة على هذا الجهاز. تُحفظ الصفحة عند فتحها أثناء الاتصال.',
    );
  }

  static bool _firstPage(Uri uri) =>
      (uri.queryParameters['page'] ?? '1') == '1';

  static String _withoutPeriod(Uri uri) {
    final rest =
        uri.queryParameters.entries
            .where((e) => !_period.contains(e.key) && e.key != 'page')
            .map((e) => '${e.key}=${e.value}')
            .toList()
          ..sort();
    return '${uri.replace(query: '')}${rest.join('&')}';
  }

  static Uri get _indexUri => Uri.parse('${ApiConfig.baseUrl}/saved-copies');

  static Future<List<String>> _index(OfflineStore store) async {
    final saved = await store.cached(_indexUri);
    if (saved == null) return [];
    final uris = (jsonDecode(saved['body'] as String) as Map)['uris'];
    return uris is List ? uris.map((uri) => '$uri').toList() : [];
  }

  static Future<void>? _writing;

  /// One write at a time, so pages read together all stay in the index.
  static Future<void> _keep(OfflineStore store, Uri uri, String body) async {
    while (_writing != null) {
      await _writing;
    }
    final write = _write(store, uri, body);
    _writing = write;
    try {
      await write;
    } finally {
      _writing = null;
    }
  }

  static Future<void> _write(OfflineStore store, Uri uri, String body) async {
    try {
      final uris = await _index(store)
        ..remove('$uri')
        ..add('$uri');
      while (uris.length > limit) {
        await store.forget(Uri.parse(uris.removeAt(0)));
      }
      await store.cache(uri, body);
      await store.cache(_indexUri, jsonEncode({'uris': uris}));
    } catch (_) {
      // The page read online still opens; it is just not kept.
    }
  }
}
