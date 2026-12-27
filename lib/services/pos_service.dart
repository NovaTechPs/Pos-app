import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

import 'api_client.dart';
import 'api_exception.dart';

class PosService {
  bool supportsGiftLines = false;

  /// False only when the server says this cashier may not sell under cost (`pos.sell_below_cost`);
  /// an older server that does not say keeps the earlier behaviour.
  bool canSellBelowCost = true;
  bool lastFetchOffline = false;
  bool supportsOfflineSales = false;
  Uri? _freshCatalogUri;
  String? _freshCatalogBody;
  String? _freshCatalogToken;
  static String get baseUrl => ApiConfig.baseUrl;

  /// How many invoices the device keeps for browsing without internet.
  static const archiveLimit = 300;

  /// Opens a saved invoice: the latest, the one [before] or [after] an id, or a [search].
  /// Without the server (no internet or «العمل بدون إنترنت») it is taken from the invoices
  /// kept on this device: those downloaded or opened online and the sales made here.
  /// [current] is the invoice on screen, which a local sale (no server id) needs to move on.
  Future<Map<String, dynamic>> fetchInvoice(
    int branchId, {
    int? before,
    int? after,
    String? search,
    Map<String, dynamic>? current,
  }) async {
    if (ApiClient.offline.value) {
      return _archivedInvoice(
        branchId,
        current: current,
        newer: after != null,
        search: search,
      );
    }
    final http.Response response;
    try {
      response = await ApiClient.get(
        Uri.parse('$baseUrl/pos/invoices').replace(
          queryParameters: {
            'branch_id': '$branchId',
            if (before != null) 'before': '$before',
            if (after != null) 'after': '$after',
            'search': ?search,
          },
        ),
      );
    } on http.ClientException {
      return _archivedInvoice(
        branchId,
        current: current,
        newer: after != null,
        search: search,
      );
    } on TimeoutException {
      return _archivedInvoice(
        branchId,
        current: current,
        newer: after != null,
        search: search,
      );
    }
    final data = await ApiException.decodeAsync(response);
    if (data['order'] is! Map) {
      throw const ApiException('لا توجد فاتورة مطابقة.');
    }
    final order = Map<String, dynamic>.from(data['order']);
    try {
      // Awaited, so two saves of the archive never overwrite each other.
      await _remember(branchId, [order]);
    } catch (_) {
      /* The invoice still opens; it is just not kept for offline. */
    }
    return order;
  }

  /// Keeps the branch's newest invoices on the device, for browsing them without internet.
  /// Returns how many were kept; an older server without the list keeps none.
  Future<int> downloadRecentInvoices(int branchId) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/invoices/recent')
          .replace(queryParameters: {'branch_id': '$branchId', 'limit': '200'}),
      timeout: const Duration(seconds: 60),
    );
    if (response.statusCode == 404) return 0;
    final data = await ApiException.decodeAsync(response);
    final orders = data['orders'];
    if (orders is! List) {
      throw const ApiException('تعذر قراءة الفواتير الأخيرة.');
    }
    final kept = [
      for (final order in orders)
        if (order is Map) Map<String, dynamic>.from(order),
    ];
    await _remember(branchId, kept);
    return kept.length;
  }

  Uri _archiveUri(int branchId) =>
      Uri.parse('$baseUrl/pos/invoices/archive')
          .replace(queryParameters: {'branch_id': '$branchId'});

  Future<List<Map<String, dynamic>>> _archive(int branchId) async {
    final saved = await ApiClient.offlineStore?.cached(_archiveUri(branchId));
    if (saved == null) return [];
    final orders = (jsonDecode(saved['body'] as String) as Map)['orders'];
    return [
      if (orders is List)
        for (final order in orders)
          if (order is Map) Map<String, dynamic>.from(order),
    ];
  }

  Future<void> _remember(
    int branchId,
    List<Map<String, dynamic>> orders,
  ) async {
    final store = ApiClient.offlineStore;
    if (store == null || orders.isEmpty) return;
    final byId = {
      for (final order in await _archive(branchId)) '${order['id']}': order,
    };
    for (final order in orders) {
      if (order['id'] != null) byId['${order['id']}'] = order;
    }
    final kept = byId.values.toList()
      ..sort(
        (a, b) => (_number(b['id']) ?? 0).compareTo(_number(a['id']) ?? 0),
      );
    await store.cache(
      _archiveUri(branchId),
      jsonEncode({'orders': kept.take(archiveLimit).toList()}),
    );
  }

  static num? _number(Object? value) =>
      value is num ? value : num.tryParse('${value ?? ''}');

  /// A sale made on this device, in the shape of a server invoice.
  static Map<String, dynamic>? _localSale(Map record, int branchId) {
    if (record['endpoint'] != 'pos/orders' || record['status'] == 'rejected') {
      return null;
    }
    final payload = record['payload'];
    if (payload is! Map || '${payload['branch_id']}' != '$branchId') {
      return null;
    }
    final order = Map<String, dynamic>.from(record['order'] as Map? ?? {});
    final lines = record['items'];
    // An unsent sale's order holds only what is sent to the server (no name or cost);
    // the cart lines kept with it have both. A synced sale has the server's own lines.
    final unsent =
        order['offline_pending'] == true ||
        '${order['id']}'.startsWith('local:');
    if (order['items'] is! List ||
        (order['items'] as List).isEmpty ||
        (unsent && lines is List && lines.isNotEmpty)) {
      if (lines is! List || lines.isEmpty) return null;
      order['items'] = [
        for (final line in lines)
          if (line is Map)
            {
              'product_id': line['product_id'],
              'name': line['name'],
              'unit': line['unit'],
              'quantity': line['quantity'],
              'unit_price':
                  (_number(line['price']) ?? 0) -
                  (_number(line['discount']) ?? 0),
              'is_gift': line['gift'] == true,
              'cost_price': line['cost_price'],
              'offer_quantity': line['offer_quantity'],
              'offer_price': line['offer_price'],
            },
      ];
    }
    order['created_at'] ??= record['created_at'];
    order['customer_id'] ??= payload['customer_id'];
    order['discount'] ??= payload['discount'];
    order['notes'] ??= payload['notes'];
    return order;
  }

  static String _key(Map order) => '${order['id'] ?? order['invoice_number']}';

  Future<Map<String, dynamic>> _archivedInvoice(
    int branchId, {
    Map<String, dynamic>? current,
    bool newer = false,
    String? search,
  }) async {
    final byKey = <String, Map<String, dynamic>>{};
    for (final order in await _archive(branchId)) {
      byKey[_key(order)] = order;
    }
    final records = await ApiClient.offlineStore?.operations() ?? const [];
    for (final record in records) {
      final sale = _localSale(record, branchId);
      // A synced sale is already in the archive under its server id.
      if (sale != null) byKey.putIfAbsent(_key(sale), () => sale);
    }
    DateTime time(Map order) =>
        DateTime.tryParse('${order['created_at']}')?.toUtc() ?? DateTime(2000);
    final timeline = byKey.values.toList()
      ..sort((a, b) {
        final byTime = time(a).compareTo(time(b));
        return byTime != 0
            ? byTime
            : (_number(a['id']) ?? 0).compareTo(_number(b['id']) ?? 0);
      });
    Map<String, dynamic> offlineCopy(Map<String, dynamic> order) => {
      ...order,
      // Changing or deleting an invoice needs the server.
      'editable_in_pos': false,
      'offline_copy': true,
    };
    final query = search?.trim().toLowerCase() ?? '';
    if (query.isNotEmpty) {
      final found = timeline.reversed
          .where(
            (order) =>
                '${order['invoice_number']}'.toLowerCase() == query ||
                '${order['id']}' == query,
          )
          .firstOrNull;
      if (found == null) {
        throw const ApiException(
          'لا توجد فاتورة بهذا الرقم محفوظة على هذا الجهاز.',
        );
      }
      return offlineCopy(found);
    }
    if (timeline.isEmpty) {
      throw const ApiException(
        'لا توجد فواتير محفوظة على هذا الجهاز بعد. جهّز العمل دون اتصال أثناء وجود الإنترنت.',
      );
    }
    if (current == null) return offlineCopy(timeline.last);
    var index = timeline.indexWhere((order) => _key(order) == _key(current));
    if (index < 0) {
      // Not kept here: move from its time.
      final at = time(current);
      index = newer
          ? timeline.lastIndexWhere((order) => !time(order).isAfter(at))
          : timeline.indexWhere((order) => !time(order).isBefore(at));
      if (index < 0) index = newer ? -1 : timeline.length;
    }
    final target = index + (newer ? 1 : -1);
    if (target < 0 || target >= timeline.length) {
      throw ApiException(
        'لا توجد فاتورة ${newer ? 'أحدث' : 'أقدم'} محفوظة على هذا الجهاز.',
      );
    }
    return offlineCopy(timeline[target]);
  }

  Future<void> deleteInvoice(int id) async {
    if (ApiClient.offline.value) {
      throw const ApiException('اتصل بالخادم لحذف فاتورة محفوظة.');
    }
    final response = await ApiClient.delete(
      Uri.parse('$baseUrl/pos/invoices/$id'),
    );
    ApiException.decode(response);
  }

  /// How long a refresh behind the screen waits for the whole catalog (several megabytes).
  static const catalogWait = Duration(seconds: 60);

  /// Downloads the products of the POS and of the sales invoices, so that working offline
  /// finds every item the server has now. What cannot be read keeps its earlier copy.
  static Future<void> keepCatalogForOffline(int branchId) => Future.wait([
    for (final path in ['pos/products', 'wholesale/products'])
      ApiClient.get(
        Uri.parse('$baseUrl/$path?branch_id=$branchId'),
        cacheForOffline: true,
        timeout: catalogWait,
      ).then<void>((_) {}, onError: (Object _) {}),
  ]);

  /// The branch's prices serve every customer, so the newest copy of the catalog is used: a
  /// customer's own copy may date from their last visit and miss the items added since.
  Future<void> _useNewestCopy(
    Uri uri,
    int branchId,
    int pricingBranchId,
  ) async {
    final store = ApiClient.offlineStore;
    if (store == null) return;
    var newest = uri;
    var newestAt = await store.savedAt(uri);
    for (final other in [
      _pricingSnapshot(branchId, pricingBranchId),
      if (pricingBranchId == branchId)
        Uri.parse('$baseUrl/pos/products?branch_id=$branchId'),
    ]) {
      final at = await store.savedAt(other);
      if (at != null && (newestAt == null || at.isAfter(newestAt))) {
        newest = other;
        newestAt = at;
      }
    }
    if (newest == uri) return;
    final copy = await store.cached(newest);
    if (copy == null) return;
    await store.cache(
      uri,
      copy['body'] as String,
      savedAt: copy['saved_at'] as String?,
    );
  }

  Future<List<dynamic>> fetchCategories(
    int branchId, {
    int? customerId,
    bool preferCache = false,
    int? pricingBranchId,
    Duration? savedCopyTimeout,
  }) async {
    _freshCatalogUri = null;
    _freshCatalogBody = null;
    final token = ApiClient.token;
    // A customer added without internet (negative number) has no prices of its own yet.
    if (customerId != null && customerId < 0) customerId = null;
    final query = {'branch_id': '$branchId'};
    if (customerId != null) query['customer_id'] = '$customerId';
    final uri = Uri.parse('$baseUrl/pos/products')
        .replace(queryParameters: query);
    if ((preferCache || ApiClient.offline.value) && pricingBranchId != null) {
      await _useNewestCopy(uri, branchId, pricingBranchId);
    }
    final response = await ApiClient.get(
      uri,
      cacheForOffline: true,
      preferCache: preferCache,
      savedCopyTimeout: savedCopyTimeout,
    );
    final data = await ApiException.decodeAsync(response);
    lastFetchOffline = response.headers['x-wasla-offline'] == 'true';
    supportsOfflineSales = data['offline_contract_version'] == 1;
    supportsGiftLines = data['pos_line_contract_version'] == 2;
    canSellBelowCost = data['can_sell_below_cost'] != false;
    if (data['categories'] is! List) {
      throw const ApiException('تعذر قراءة قائمة الأصناف.');
    }
    if (!lastFetchOffline && token == ApiClient.token) {
      _freshCatalogUri = uri;
      _freshCatalogBody = response.body;
      _freshCatalogToken = token;
    }
    return data['categories'];
  }

  Uri _pricingSnapshot(int branchId, int pricingBranchId) =>
      Uri.parse('$baseUrl/pos/offline-pricing').replace(
        queryParameters: {
          'branch_id': '$branchId',
          'pricing_branch_id': '$pricingBranchId',
        },
      );

  Future<void> prepareOfflineCustomerPricing(
    int branchId,
    List<dynamic> customers,
  ) async {
    final token = ApiClient.token;
    final store = ApiClient.offlineStore;
    if (store == null || token == null) return;
    // Dated as the branch catalog it repeats, so that neither counts as newer than the
    // other and the whole catalog is not copied again on the next start.
    Future<void> keep(Uri catalog, int pricingBranchId, String body) async =>
        store.cache(
          _pricingSnapshot(branchId, pricingBranchId),
          body,
          savedAt: (await store.savedAt(catalog))?.toIso8601String(),
        );
    // Every customer is priced at the selling branch, so one snapshot serves them all.
    final representatives = <int, int?>{branchId: null};
    for (final entry in representatives.entries) {
      if (ApiClient.token != token || ApiClient.sessionExpired.value) return;
      try {
        final query = {
          'branch_id': '$branchId',
          if (entry.value != null) 'customer_id': '${entry.value}',
        };
        final uri = Uri.parse('$baseUrl/pos/products')
            .replace(queryParameters: query);
        if (!lastFetchOffline &&
            _freshCatalogToken == token &&
            _freshCatalogUri == uri &&
            _freshCatalogBody != null) {
          await keep(uri, entry.key, _freshCatalogBody!);
          _freshCatalogBody = null;
          _freshCatalogUri = null;
          continue;
        }
        final response = await ApiClient.get(
          uri,
          cacheForOffline: true,
          savedCopyTimeout: catalogWait,
        );
        if (response.statusCode == 200 &&
            response.headers['x-wasla-offline'] != 'true' &&
            (await ApiException.decodeAsync(response))['categories'] is List &&
            ApiClient.token == token) {
          await keep(uri, entry.key, response.body);
        }
      } catch (_) {
        /* Other pricing branches can still be used. */
      }
    }
  }

  Future<List<dynamic>> fetchHeld(int branchId) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/held?branch_id=$branchId'),
      cacheForOffline: true,
      preferCache: ApiClient.offline.value,
    );
    final data = await ApiException.decodeAsync(response);
    if (data['orders'] is! List) {
      throw const ApiException('تعذر قراءة الفواتير المعلقة.');
    }
    return data['orders'];
  }
}
