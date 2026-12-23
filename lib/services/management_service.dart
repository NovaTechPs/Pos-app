import 'dart:async';

import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'accounts_service.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'offline_action.dart';
import 'office_service.dart';
import 'saved_copy.dart';
import 'stock_service.dart';
import 'sync_service.dart';

/// The store's management pages: suppliers, stock transfers, vouchers and employees.
///
/// Each page read online opens again without internet from its last copy. Stock transfers are
/// also kept on this device and sent later; the changes to suppliers, employees and advances
/// need the server.
class ManagementService {
  const ManagementService();

  static Uri _uri(String path, [Map<String, String?> query = const {}]) {
    final set = {
      for (final entry in query.entries)
        if (entry.value != null && entry.value!.isNotEmpty)
          entry.key: entry.value!,
    };
    final uri = Uri.parse('${ApiConfig.baseUrl}/$path');
    return set.isEmpty ? uri : uri.replace(queryParameters: set);
  }

  static Future<Map<String, dynamic>> _page(
    String path,
    int page, [
    Map<String, String?> query = const {},
  ]) =>
      SavedCopy.read(_uri(path, {...query, 'per_page': '50', 'page': '$page'}));

  Future<Map<String, dynamic>> suppliers() => SavedCopy.read(_uri('suppliers'));

  /// The branch's transfers, with what this device did to them and has not sent yet.
  Future<Map<String, dynamic>> transfers() async {
    final page = await SavedCopy.read(
      _uri('stock/transfers', {
        'branch_id': SaleData.id(ApiClient.user?['branch_id'])?.toString(),
      }),
    );
    final rows = [
      for (final row
          in (page['transfers'] as List? ?? const []).whereType<Map>())
        Map<String, dynamic>.from(row),
    ];
    for (final record in await SyncService.missingFrom(
      SavedCopy.savedAt(page),
    )) {
      if (!'${record['endpoint']}'.startsWith('stock/transfers')) continue;
      final order = Map<String, dynamic>.from(record['order'] as Map);
      final id = SaleData.id(order['id']);
      final index = id == null
          ? -1
          : rows.indexWhere((row) => SaleData.id(row['id']) == id);
      if (index < 0) {
        rows.insert(0, order);
      } else {
        rows[index] = order;
      }
    }
    return {...page, 'transfers': rows};
  }

  Future<Map<String, dynamic>> branches() => SavedCopy.read(_uri('branches'));

  Future<Map<String, dynamic>> vouchers(
    int page, {
    String? type,
    String? from,
    String? to,
  }) => _page('vouchers', page, {'type': type, 'from': from, 'to': to});

  Future<Map<String, dynamic>> employees(int page) => _page('employees', page);

  Future<Map<String, dynamic>> attendance(int page) =>
      _page('employee/attendance', page);

  Future<Map<String, dynamic>> advances(int page) =>
      _page('employee/advances/requests', page);

  /// Reads each page once so it opens without internet. A page the account may not see, or
  /// that fails, does not stop the others.
  Future<void> keepForOffline() => Future.wait([
    for (final read in <Future<Object?> Function()>[
      suppliers,
      transfers,
      branches,
      () => vouchers(1),
      () => employees(1),
      () => attendance(1),
      () => advances(1),
      const StockService().categories,
      ...const OfficeService().firstPages(),
      ...const AccountsService().firstPages(
        SaleData.id(ApiClient.user?['branch_id']),
      ),
      if (SaleData.id(ApiClient.user?['branch_id']) case final branch?) ...[
        () => const StockService().counts(branch, 1),
        () => const StockService().offers(branch),
        () => const StockService().vouchers(branch, 1),
        () => const StockService().movements(
          branch,
          1,
          filters: StockService.thisMonth(),
        ),
      ],
    ])
      () async {
        try {
          await read();
        } catch (_) {
          /* Its earlier copy, if any, stays. */
        }
      }(),
  ]);

  Future<Map<String, dynamic>> addSupplier(Map<String, dynamic> supplier) =>
      change(() => ApiClient.post(_uri('suppliers'), body: supplier));

  /// Requests a transfer; null when it was kept on this device. [names] is what the list
  /// shows until the server answers.
  Future<Map<String, dynamic>?> addTransfer(
    Map<String, dynamic> transfer, {
    Map<String, dynamic> names = const {},
  }) => OfflineAction.send(
    endpoint: 'stock/transfers',
    resultKey: 'transfer',
    payload: transfer,
    order: {
      ...transfer,
      'status': 'pending',
      'transfer_date': DateTime.now().toUtc().toIso8601String(),
      ...names,
    },
  );

  /// Approves or cancels [transfer]; null when it was kept on this device. It never overtakes
  /// the documents still waiting here, whose stock it may need.
  Future<Map<String, dynamic>?> answerTransfer(
    Map<String, dynamic> transfer, {
    required bool approve,
  }) => OfflineAction.send(
    endpoint:
        'stock/transfers/${SaleData.id(transfer['id'])}/${approve ? 'approve' : 'cancel'}',
    resultKey: 'transfer',
    payload: {
      'branch_id':
          SaleData.id(ApiClient.user?['branch_id']) ??
          SaleData.id(transfer['from_branch_id']),
    },
    order: {
      ...transfer,
      'status': approve ? 'completed' : 'cancelled',
      // Only cancelling an approved transfer brings its stock back.
      'was_completed': transfer['status'] == 'completed',
    },
    customerName: '${transfer['transfer_number'] ?? ''}',
    after: StockService.movesStock,
  );

  /// Adds an employee, or changes the one with [id].
  Future<Map<String, dynamic>> saveEmployee(
    Map<String, dynamic> employee, {
    int? id,
  }) => change(
    () => id == null
        ? ApiClient.post(_uri('employees'), body: employee)
        : ApiClient.patch(_uri('employees/$id'), body: employee),
  );

  Future<Map<String, dynamic>> answerAdvance(int id, {required bool accept}) =>
      change(
        () => ApiClient.patch(
          _uri('employee/advances/$id'),
          body: {'status': accept ? 'active' : 'rejected'},
        ),
      );

  Future<Map<String, dynamic>> payAdvance(
    int id, {
    required double amount,
    required String method,
  }) => change(
    () => ApiClient.post(
      _uri('employee/advances/$id/pay'),
      body: {'amount': amount, 'payment_method': method},
    ),
  );

  /// Sends a change that only the server can make.
  static Future<Map<String, dynamic>> change(
    Future<http.Response> Function() send,
  ) async {
    if (ApiClient.workOffline.value) {
      throw const ApiException(
        'هذا التغيير يحتاج الاتصال بالخادم. حوّل الزر في الأعلى إلى «أونلاين» ثم أعد المحاولة.',
      );
    }
    try {
      return await ApiException.decodeAsync(await send());
    } on Exception catch (error) {
      if (error is! http.ClientException && error is! TimeoutException) rethrow;
      // The answer was lost, not necessarily the change.
      throw const ApiException(
        'انقطع الاتصال قبل وصول تأكيد الخادم. حدّث القائمة وتأكد أن التغيير لم يُحفظ قبل إعادته.',
      );
    }
  }
}
