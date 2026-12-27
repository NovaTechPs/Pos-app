import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'barcode_service.dart';
import 'management_service.dart';
import 'offline_action.dart';
import 'offline_store.dart';
import 'pos_service.dart';
import 'saved_copy.dart';
import 'sync_service.dart';

/// Products, categories, offers, stocktakes, stock vouchers and the stock ledger. Everything is shown from the last copy without
/// internet; what is saved then is kept on this device and sent, once, when it returns.
class StockService {
  const StockService({this.loadCatalog});

  /// Replaces reading the branch's catalog (tests).
  final Future<List<dynamic>> Function(int branchId)? loadCatalog;

  static Uri _uri(String path, [Map<String, String> query = const {}]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}/$path');
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  /// Reads a page, or its last copy without internet.
  static Future<Map<String, dynamic>> read(Uri uri) async {
    try {
      return await SavedCopy.read(uri);
    } on ApiException catch (error) {
      if (error.statusCode == 404 || error.statusCode == 405) {
        throw const ApiException(
          'هذه الصفحة تحتاج تحديث النظام على الخادم أولاً.',
        );
      }
      rethrow;
    }
  }

  // Products ---------------------------------------------------------------

  /// The branch's products as flat rows, with what this device saved and has not sent yet:
  /// new products, edits, and the stock its unsent documents moved.
  Future<Map<String, dynamic>> products(int branchId) async {
    final service = PosService();
    final categories = await (loadCatalog ?? service.fetchCategories)(branchId);
    final savedAt = service.lastFetchOffline ? ApiClient.cachedAt.value : null;
    final names = {
      for (final category in categories.whereType<Map>())
        if ((SaleData.id(category['id']) ?? 0) > 0)
          SaleData.id(category['id'])!: '${category['name']}',
    };
    final rows = <int, Map<String, dynamic>>{
      for (final category in categories.whereType<Map>())
        for (final product
            in (category['products'] as List? ?? const []).whereType<Map>())
          SaleData.id(product['id']) ?? 0: _row(product, branchId, names),
    };
    final added = <Map<String, dynamic>>[];
    for (final record in await SyncService.missingFrom(
      savedAt == null ? null : DateTime.tryParse(savedAt),
    )) {
      final payload = record['payload'];
      if (payload is! Map || SaleData.id(payload['branch_id']) != branchId) {
        continue;
      }
      final endpoint = '${record['endpoint']}';
      final pending = record['status'] != 'confirmed';
      if (endpoint == 'pos/products') {
        final id = SaleData.id((record['order'] as Map?)?['id']);
        if (id != null && rows.containsKey(id)) continue;
        added.add({
          ..._applyEdit(const {}, payload, branchId, names),
          'barcodes': [
            if ('${payload['barcode'] ?? ''}'.isNotEmpty) payload['barcode'],
          ],
          'retail_price': payload['retail_price'],
          'wholesale_price': payload['wholesale_price'],
          'stock_quantity': payload['stock_quantity'],
          'id': id,
          'offline_pending': pending,
        });
      } else if (endpoint.startsWith('pos/products/')) {
        final id = SaleData.id(endpoint.split('/').last);
        if (rows[id] case final row?) {
          rows[id!] = {
            ..._applyEdit(row, payload, branchId, names),
            'offline_pending': pending,
          };
        }
      }
    }
    for (final entry in (await pendingStock(branchId)).entries) {
      final row = rows[entry.key];
      if (row == null) continue;
      row['stock_quantity'] = _round(
        (SaleData.number(row['stock_quantity']) ?? 0) + entry.value,
      );
    }
    return {
      'products': [...added.reversed, ...rows.values],
      'categories': [
        for (final entry in names.entries)
          {'id': entry.key, 'name': entry.value},
      ],
      SavedCopy.savedAtKey: ?savedAt,
    };
  }

  static Map<String, dynamic> _row(
    Map product,
    int branchId,
    Map<int, String> names,
  ) {
    Map? pivot;
    for (final branch
        in (product['branches'] as List? ?? const []).whereType<Map>()) {
      final prices = branch['pivot'];
      if (prices is Map &&
          SaleData.id(prices['branch_id'] ?? branch['id']) == branchId) {
        pivot = prices;
      }
    }
    final category = SaleData.id(product['category_id']);
    return {
      'id': SaleData.id(product['id']),
      'name': '${product['name'] ?? ''}',
      'product_number': product['product_number'],
      'category_id': category,
      'category_name': names[category],
      'barcodes': BarcodeService.codes(product).toList(),
      'cost_price': product['cost_price'],
      'show_in_website': product['show_in_website'] != false,
      'retail_price': SaleData.retailPrice(product, branchId),
      'wholesale_price': pivot?['wholesale_price'],
      'min_wholesale_quantity': pivot?['min_wholesale_quantity'],
      'alert_quantity': pivot?['alert_quantity'],
      'stock_quantity':
          product['stock_quantity'] ?? pivot?['stock_quantity'] ?? 0,
    };
  }

  static Map<String, dynamic> _applyEdit(
    Map<String, dynamic> row,
    Map payload,
    int branchId,
    Map<int, String> names,
  ) {
    final prices = (payload['branch_prices'] as Map?)?['$branchId'];
    return {
      ...row,
      for (final key in const [
        'name',
        'category_id',
        'cost_price',
        'barcodes',
        'show_in_website',
        'alert_quantity',
        'stock_quantity',
      ])
        if (payload.containsKey(key)) key: payload[key],
      if (prices is Map)
        for (final price in prices.entries) '${price.key}': price.value,
      if (payload.containsKey('category_id'))
        'category_name': names[SaleData.id(payload['category_id'])],
    };
  }

  /// The edit form of [row] for when the server cannot be reached. The server checks the
  /// permissions when the edit is sent; the stock is changed by a count, not here.
  static Map<String, dynamic> savedForm(
    Map<String, dynamic> row,
    int branchId,
    List<Object?> categories,
  ) => {
    'product': row,
    'branches': [
      {
        'id': branchId,
        'name': 'الفرع الحالي',
        'current': true,
        'editable': true,
        'retail_price': row['retail_price'] ?? 0,
        'wholesale_price': row['wholesale_price'] ?? 0,
        'min_wholesale_quantity':
            SaleData.number(row['min_wholesale_quantity'])?.toInt() ?? 1,
      },
    ],
    'stock_quantity': row['stock_quantity'],
    'alert_quantity': row['alert_quantity'],
    'can_adjust_stock': false,
    'categories': categories,
  };

  /// Adds a product; null when it was kept on this device.
  Future<Map<String, dynamic>?> addProduct(Map<String, dynamic> product) =>
      OfflineAction.send(
        endpoint: 'pos/products',
        resultKey: 'product',
        payload: product,
        order: {'name': product['name']},
        customerName: '${product['name']}',
      );

  Future<void> deleteProduct(int id) =>
      ManagementService.change(() => ApiClient.delete(_uri('products/$id')));

  // Categories -------------------------------------------------------------

  Future<Map<String, dynamic>> categories() async {
    final page = await read(_uri('categories'));
    final rows = [
      for (final row
          in (page['categories'] as List? ?? const []).whereType<Map>())
        Map<String, dynamic>.from(row),
    ];
    for (final record in await SyncService.missingFrom(
      SavedCopy.savedAt(page),
    )) {
      final endpoint = '${record['endpoint']}';
      if (endpoint != 'categories' && !endpoint.startsWith('categories/')) {
        continue;
      }
      final order = Map<String, dynamic>.from(record['order'] as Map);
      final id = SaleData.id(order['id']);
      final index = id == null
          ? -1
          : rows.indexWhere((row) => SaleData.id(row['id']) == id);
      if (index < 0) {
        rows.add(order);
      } else {
        rows[index] = {...rows[index], ...order};
      }
    }
    return {...page, 'categories': rows};
  }

  /// Adds a category, or changes the one with [id]; null when it was kept on this device.
  Future<Map<String, dynamic>?> saveCategory(
    Map<String, dynamic> category, {
    int? id,
  }) {
    final endpoint = id == null ? 'categories' : 'categories/$id';
    return OfflineAction.send(
      endpoint: endpoint,
      resultKey: 'category',
      payload: category,
      put: id != null,
      order: {...category, 'id': ?id},
      customerName: '${category['name']}',
      after: id == null ? null : (record) => record['endpoint'] == endpoint,
    );
  }

  Future<void> deleteCategory(int id) =>
      ManagementService.change(() => ApiClient.delete(_uri('categories/$id')));

  // Offers -----------------------------------------------------------------

  /// The branch's quantity offers, with those this device saved and has not sent yet.
  Future<Map<String, dynamic>> offers(int branchId) async {
    final data = await read(
      _uri('offers', {'branch_id': '$branchId', 'per_page': '500'}),
    );
    final rows = [
      for (final row
          in ((data['offers'] as Map)['data'] as List).whereType<Map>())
        Map<String, dynamic>.from(row),
    ];
    for (final record in await SyncService.missingFrom(
      SavedCopy.savedAt(data),
    )) {
      if (!'${record['endpoint']}'.startsWith('offers') ||
          SaleData.id((record['payload'] as Map)['branch_id']) != branchId) {
        continue;
      }
      final order = Map<String, dynamic>.from(record['order'] as Map);
      final id = SaleData.id(order['id']);
      final index = id == null
          ? -1
          : rows.indexWhere((row) => SaleData.id(row['id']) == id);
      if (index < 0) {
        rows.insert(0, order);
      } else {
        rows[index] = {...rows[index], ...order};
      }
    }
    return {...data, 'offers': rows};
  }

  /// Adds an offer, or changes [offer]; null when it was kept on this device.
  Future<Map<String, dynamic>?> saveOffer(
    Map<String, dynamic> values, {
    required Map<String, dynamic> product,
    Map<String, dynamic>? offer,
  }) {
    final id = SaleData.id(offer?['id']);
    final endpoint = id == null ? 'offers' : 'offers/$id';
    return OfflineAction.send(
      endpoint: endpoint,
      resultKey: 'offer',
      payload: {if (id == null) 'product_id': product['id'], ...values},
      put: id != null,
      order: {...?offer, ...values, 'product': product},
      customerName: '${product['name']}',
      after: id == null ? null : (record) => record['endpoint'] == endpoint,
    );
  }

  Future<void> deleteOffer(int branchId, int id) => ManagementService.change(
    () => ApiClient.delete(_uri('offers/$id', {'branch_id': '$branchId'})),
  );

  // Stock vouchers and movements --------------------------------------------

  /// The branch's stock in/out vouchers, the ones waiting on this device first.
  Future<Map<String, dynamic>> vouchers(
    int branchId,
    int page, {
    Map<String, String> filters = const {},
  }) async {
    final data = await read(
      _uri('stock/vouchers', {
        'branch_id': '$branchId',
        'per_page': '50',
        'page': '$page',
        ...filters,
      }),
    );
    final list = Map<String, dynamic>.from(data['vouchers'] as Map);
    if (page == 1) {
      // The filters apply to what the server has; what waits here is always shown.
      final waiting = await SyncService.missingFrom(SavedCopy.savedAt(data));
      list['data'] = [
        for (final record in waiting.reversed)
          if (record['endpoint'] == 'stock/vouchers' &&
              SaleData.id((record['payload'] as Map)['branch_id']) == branchId)
            {'created_at': record['created_at'], ...record['order'] as Map},
        ...list['data'] as List,
      ];
    }
    return {...data, 'vouchers': list};
  }

  /// Saves a new voucher; null when it was kept on this device. It goes after the documents
  /// still waiting here, whose stock it may need.
  Future<Map<String, dynamic>?> addVoucher(
    Map<String, dynamic> voucher, {
    required Map<int, String> names,
  }) => OfflineAction.send(
    endpoint: 'stock/vouchers',
    resultKey: 'voucher',
    payload: voucher,
    order: {
      ...voucher,
      'items': [
        for (final item in (voucher['items'] as List).cast<Map>())
          {
            ...item,
            'product': {'name': names[item['product_id']]},
          },
      ],
    },
    after: movesStock,
  );

  /// Changes or deletes a voucher the server has; it undoes what the voucher did to the stock.
  Future<void> updateVoucher(int id, Map<String, dynamic> voucher) =>
      ManagementService.change(
        () => ApiClient.put(_uri('stock/vouchers/$id'), body: voucher),
      );

  Future<void> deleteVoucher(int branchId, int id) => ManagementService.change(
    () => ApiClient.delete(
      _uri('stock/vouchers/$id', {'branch_id': '$branchId'}),
    ),
  );

  /// The branch's stock ledger as the server recorded it.
  Future<Map<String, dynamic>> movements(
    int branchId,
    int page, {
    required Map<String, String> filters,
  }) => read(
    _uri('stock/movements', {
      'branch_id': '$branchId',
      'per_page': '50',
      'page': '$page',
      ...filters,
    }),
  );

  /// The period a page opens on: this month until today.
  static Map<String, String> thisMonth() {
    final today = DateTime.now();
    return {'from': day(DateTime(today.year, today.month)), 'to': day(today)};
  }

  static String day(DateTime date) => date.toIso8601String().substring(0, 10);

  // Stocktakes -------------------------------------------------------------

  /// The branch's counts, the ones waiting on this device first.
  Future<Map<String, dynamic>> counts(int branchId, int page) async {
    final data = await read(
      _uri('stock/counts', {
        'branch_id': '$branchId',
        'per_page': '50',
        'page': '$page',
      }),
    );
    final list = Map<String, dynamic>.from(data['counts'] as Map);
    if (page == 1) {
      list['data'] = [
        for (final record in (await SyncService.missingFrom(
          SavedCopy.savedAt(data),
        )).reversed)
          if (record['endpoint'] == 'stock/counts' &&
              SaleData.id((record['payload'] as Map)['branch_id']) == branchId)
            {
              ...record['order'] as Map,
              'items_count':
                  ((record['payload'] as Map)['items'] as List).length,
              'created_at': record['created_at'],
            },
        ...list['data'] as List,
      ];
    }
    return {...data, 'counts': list};
  }

  Future<Map<String, dynamic>> count(int branchId, int id) =>
      read(_uri('stock/counts/$id', {'branch_id': '$branchId'}))
          .then((data) => Map<String, dynamic>.from(data['count'] as Map));

  /// Approves the counted [lines]; null when the count was kept on this device. It goes after
  /// the documents still waiting here, and tells the server what they moved before the count.
  Future<Map<String, dynamic>?> approveCount(
    int branchId,
    Map<int, double> lines, {
    String notes = '',
  }) async {
    // The server could not tell what these did before the count from what came after it.
    bool counted(Map<String, dynamic> record) {
      final items =
          (record['payload'] as Map)['items'] ??
          (record['order'] as Map?)?['items'];
      return items is List &&
          items.whereType<Map>().any(
            (item) => lines.containsKey(SaleData.id(item['product_id'])),
          );
    }

    final unclear = (await SyncService.unsent()).where(
      (record) =>
          (record['endpoint'] == 'stock/counts' ||
              record['status'] != 'queued' && movesStock(record)) &&
          counted(record),
    );
    if (unclear.isNotEmpty) {
      throw const ApiException(
        'توجد على الجهاز عملية سابقة لهذه الأصناف لم يؤكدها الخادم (جرد أو فاتورة). '
        'الجرد محفوظ؛ اعتمده بعد المزامنة.',
      );
    }
    final pending = await pendingStock(branchId);
    final payload = {
      'branch_id': branchId,
      'approve': true,
      if (notes.trim().isNotEmpty) 'notes': notes.trim(),
      'items': [
        for (final line in lines.entries)
          {
            'product_id': line.key,
            'counted_quantity': line.value,
            'pending_quantity': ?pending[line.key],
          },
      ],
    };
    return OfflineAction.send(
      endpoint: 'stock/counts',
      resultKey: 'count',
      payload: payload,
      order: {'status': 'approved', 'notes': notes.trim()},
      customerName: '${lines.length} صنف',
      after: movesStock,
    );
  }

  /// Approves or deletes a draft saved on the server by the web page.
  Future<void> approveDraft(int branchId, int id) => ManagementService.change(
    () => ApiClient.post(
      _uri('stock/counts/$id/approve'),
      body: {'branch_id': branchId},
    ),
  );

  Future<void> deleteDraft(int branchId, int id) => ManagementService.change(
    () =>
        ApiClient.delete(_uri('stock/counts/$id', {'branch_id': '$branchId'})),
  );

  static OfflineStore? _draftStore() {
    final store = ApiClient.offlineStore;
    return store == null ? null : OfflineStore('${store.scope}-stock-count');
  }

  /// The unfinished count on this device: its lines and notes, or null.
  Future<Map<String, dynamic>?> localDraft(int branchId) async {
    final draft = await _draftStore()?.draft(branchId);
    return (draft?['lines'] as List? ?? const []).isEmpty ? null : draft;
  }

  Future<void> saveLocalDraft(
    int branchId,
    List<Map<String, dynamic>> lines,
    String notes,
  ) async =>
      _draftStore()?.saveDraft(branchId, {'lines': lines, 'notes': notes});

  // Stock of what has not been sent -----------------------------------------

  static const _sales = {
    'pos/orders',
    'wholesale/orders',
    'pos/sales-invoices',
  };

  /// Whether a kept operation changes a branch's stock.
  static bool movesStock(Map<String, dynamic> record) {
    final endpoint = '${record['endpoint']}';
    return _sales.contains(endpoint) ||
        const {
          'orders/returns',
          'pos/purchases',
          'stock/counts',
          'stock/vouchers',
          'purchase-returns',
        }.contains(endpoint) ||
        (endpoint.startsWith('stock/transfers/'));
  }

  /// What the documents waiting on this device add to (or take from) [branchId]'s stock, by
  /// product.
  static Future<Map<int, double>> pendingStock(int branchId) async {
    final moved = <int, double>{};
    void add(Object? product, double? quantity) {
      final id = SaleData.id(product);
      if (id == null || quantity == null || quantity == 0) return;
      moved[id] = _round((moved[id] ?? 0) + quantity);
    }

    for (final record in await SyncService.unsent()) {
      if (!movesStock(record)) continue;
      final endpoint = '${record['endpoint']}';
      final payload = record['payload'] as Map;
      if (endpoint.startsWith('stock/transfers/')) {
        final transfer = record['order'] as Map;
        final cancelled = endpoint.endsWith('/cancel');
        // Cancelling a transfer that was never approved moves nothing.
        if (cancelled && transfer['was_completed'] != true) continue;
        final back = cancelled ? -1 : 1;
        final direction = SaleData.id(transfer['from_branch_id']) == branchId
            ? -back
            : SaleData.id(transfer['to_branch_id']) == branchId
            ? back
            : 0;
        for (final item
            in (transfer['items'] as List? ?? const []).whereType<Map>()) {
          add(
            item['product_id'],
            (SaleData.number(item['quantity']) ?? 0) * direction,
          );
        }
        continue;
      }
      // What a count changes is known only to the server.
      if (endpoint == 'stock/counts') continue;
      if (SaleData.id(payload['branch_id']) != branchId) continue;
      for (final item
          in (payload['items'] as List? ?? const []).whereType<Map>()) {
        final quantity =
            (SaleData.number(item['quantity']) ?? 0) +
            (SaleData.number(item['bonus']) ?? 0);
        // Goods returned damaged do not go back on the shelf.
        if (item['condition'] == 'damaged') continue;
        final leaves =
            _sales.contains(endpoint) ||
            endpoint == 'purchase-returns' ||
            endpoint == 'stock/vouchers' && payload['type'] == 'out';
        add(item['product_id'], leaves ? -quantity : quantity);
      }
    }
    return moved;
  }

  static double _round(double value) => double.parse(value.toStringAsFixed(3));
}
