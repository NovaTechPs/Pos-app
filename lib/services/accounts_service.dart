import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'management_service.dart';
import 'offline_action.dart';
import 'saved_copy.dart';
import 'stock_service.dart';
import 'sync_service.dart';

/// The accounts pages: purchase returns, debit and credit notes, the daily settlement and the
/// exchange rates. All open from their last copy without internet; new returns and notes are
/// then kept on this device and sent, once, when it returns.
class AccountsService {
  const AccountsService();

  static Uri _uri(String path, [Map<String, String> query = const {}]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}/$path');
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  /// A page of [key], the ones waiting on this device first.
  static Future<Map<String, dynamic>> _page(
    String path,
    String key,
    int page,
    Map<String, String> filters, {
    int? branchId,
  }) async {
    final data = await StockService.read(
      _uri(path, {
        if (branchId != null) 'branch_id': '$branchId',
        'per_page': '50',
        'page': '$page',
        ...filters,
      }),
    );
    final list = Map<String, dynamic>.from(data[key] as Map);
    if (page == 1) {
      // The filters apply to what the server has; what waits here is always shown.
      list['data'] = [
        for (final record in (await SyncService.missingFrom(
          SavedCopy.savedAt(data),
        )).reversed)
          if (record['endpoint'] == path &&
              (branchId == null ||
                  SaleData.id((record['payload'] as Map)['branch_id']) ==
                      branchId))
            record['order'],
        ...list['data'] as List,
      ];
    }
    return {...data, key: list};
  }

  // Purchase returns -------------------------------------------------------

  Future<Map<String, dynamic>> purchaseReturns(
    int branchId,
    int page, {
    Map<String, String> filters = const {},
  }) => _page('purchase-returns', 'returns', page, filters, branchId: branchId);

  /// What may still go back to [partyId] and at which price, without what waits on this
  /// device; null when neither the server nor this device knows. [except] is a return being
  /// edited.
  Future<Map<String, dynamic>?> returnable(
    int branchId,
    int partyId, {
    int? except,
  }) async {
    if (partyId < 0) return null;
    final Map<String, dynamic> data;
    try {
      data = await StockService.read(
        _uri('purchase-returns/returnable', {
          'branch_id': '$branchId',
          'party_id': '$partyId',
          if (except != null) 'except': '$except',
        }),
      );
    } on SavedCopyMissing {
      return null;
    }
    final remaining = <int, double>{};
    if (data['remaining'] case final Map rows) {
      for (final row in rows.entries) {
        remaining[SaleData.id(row.key)!] = SaleData.number(row.value) ?? 0;
      }
    }
    for (final record in await SyncService.unsent()) {
      final payload = record['payload'] as Map;
      if (record['endpoint'] != 'purchase-returns' ||
          SaleData.id(payload['party_id']) != partyId) {
        continue;
      }
      for (final item in (payload['items'] as List).cast<Map>()) {
        final id = SaleData.id(item['product_id'])!;
        remaining[id] =
            (remaining[id] ?? 0) -
            (SaleData.number(item['quantity']) ?? 0) -
            (SaleData.number(item['bonus']) ?? 0);
      }
    }
    return {
      'unlimited': data['unlimited'] == true,
      'show_tax': data['show_tax'] == true,
      'remaining': remaining,
      'costs': {
        if (data['costs'] case final Map rows)
          for (final row in rows.entries)
            SaleData.id(row.key)!: SaleData.number(row.value) ?? 0,
      },
    };
  }

  /// Saves a new return; null when it was kept on this device. It goes after the documents
  /// still waiting here, whose stock it may need. [shown] is what the list shows until then.
  Future<Map<String, dynamic>?> addPurchaseReturn(
    Map<String, dynamic> values, {
    required Map<String, dynamic> shown,
  }) => OfflineAction.send(
    endpoint: 'purchase-returns',
    resultKey: 'return',
    payload: values,
    order: {...values, ...shown},
    customerName: '${shown['party_name'] ?? ''}',
    after: StockService.movesStock,
  );

  Future<void> updatePurchaseReturn(int id, Map<String, dynamic> values) =>
      ManagementService.change(
        () => ApiClient.put(_uri('purchase-returns/$id'), body: values),
      );

  Future<void> deletePurchaseReturn(int branchId, int id) =>
      ManagementService.change(
        () => ApiClient.delete(
          _uri('purchase-returns/$id', {'branch_id': '$branchId'}),
        ),
      );

  // Debit and credit notes -------------------------------------------------

  Future<Map<String, dynamic>> notes(
    int page, {
    Map<String, String> filters = const {},
  }) => _page('account-notes', 'notes', page, filters);

  /// Saves a new note; null when it was kept on this device.
  Future<Map<String, dynamic>?> addNote(
    Map<String, dynamic> note, {
    required String partyName,
  }) => OfflineAction.send(
    endpoint: 'account-notes',
    resultKey: 'note',
    payload: note,
    order: {...note, 'party_name': partyName},
    customerName: partyName,
  );

  Future<void> deleteNote(int id) => ManagementService.change(
    () => ApiClient.delete(_uri('account-notes/$id')),
  );

  // Daily settlement -------------------------------------------------------

  Future<Map<String, dynamic>> settlement(int branchId, String date) =>
      StockService.read(
        _uri('daily-settlement', {'branch_id': '$branchId', 'date': date}),
      );

  /// Approves the day. Only the server knows every device's shifts, so this needs it, and the
  /// documents waiting on this device must reach it first: they are part of the day.
  Future<void> approveSettlement(
    int branchId,
    String date, {
    required double actualCash,
    required double expectedCash,
    required String notes,
  }) async {
    if ((await SyncService.unsent()).isNotEmpty) {
      throw const ApiException(
        'توجد على هذا الجهاز عمليات لم تُرسل بعد. زامنها أولاً ثم اعتمد اليومية.',
      );
    }
    await ManagementService.change(
      () => ApiClient.post(
        _uri('daily-settlement'),
        body: {
          'branch_id': branchId,
          'date': date,
          'actual_cash': actualCash,
          'expected_cash': expectedCash,
          if (notes.trim().isNotEmpty) 'notes': notes.trim(),
        },
      ),
    );
  }

  // Exchange rates ---------------------------------------------------------

  static final _rates = _uri('exchange-rates');

  Future<Map<String, dynamic>> rates() => StockService.read(_rates);

  Future<Map<String, dynamic>> saveRates(double jod, double usd) =>
      _changeRates(
        () => ManagementService.change(
          () => ApiClient.put(
            _rates,
            body: {'jod_to_ils': jod, 'usd_to_ils': usd},
          ),
        ),
      );

  /// Has the server fetch today's rates and save them.
  Future<Map<String, dynamic>> refreshRates() => _changeRates(
    () => ManagementService.change(
      () => ApiClient.post(_uri('exchange-rates/refresh'), body: {}),
    ),
  );

  static Future<Map<String, dynamic>> _changeRates(
    Future<Map<String, dynamic>> Function() change,
  ) async {
    final saved = await change();
    await SavedCopy.keep(_rates, saved);
    return saved;
  }

  /// Every page as it opens, for [ManagementService.keepForOffline].
  List<Future<Object?> Function()> firstPages(int? branchId) => [
    () => notes(1),
    rates,
    if (branchId != null) ...[
      () => purchaseReturns(branchId, 1),
      () => settlement(branchId, StockService.day(DateTime.now())),
    ],
  ];
}
