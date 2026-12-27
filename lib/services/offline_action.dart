import 'dart:async';

import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'operation_id.dart';
import 'sync_service.dart';

/// A small change (a visit's result, an order's status, a receipt on an invoice, attendance)
/// sent to the server at once, or kept on this device and sent later when it cannot be reached.
class OfflineAction {
  const OfflineAction._();

  /// Returns the server's answer, or null when the change was kept on this device.
  ///
  /// [order] is what the screens and the sync log show until the server answers. [after] names
  /// the kept operations this one must not overtake: while one waits, this one waits behind it.
  /// [online] replaces the direct request; it must be safe to repeat through [endpoint].
  /// [put] sends a PUT; kept, it goes with the other operations as a POST naming that method.
  /// [directPayload] is what the direct request carries when the kept one says less, or more.
  static Future<Map<String, dynamic>?> send({
    required String endpoint,
    required String resultKey,
    required Map<String, dynamic> payload,
    required Map<String, dynamic> order,
    String? customerName,
    bool Function(Map<String, dynamic> record)? after,
    Future<Map<String, dynamic>> Function()? online,
    bool put = false,
    Map<String, dynamic>? directPayload,
  }) async {
    final branch =
        SaleData.id(payload['branch_id']) ??
        SaleData.id(ApiClient.user?['branch_id']);
    final store = ApiClient.offlineStore;
    final canKeep =
        store != null && branch != null && !ApiClient.sessionExpired.value;
    final uuid = OperationId.create();
    final body = {...payload, 'branch_id': ?branch};
    Future<void> keep(String status) => SyncService.enqueueAction(
      store: store!,
      operationUuid: uuid,
      endpoint: endpoint,
      resultKey: resultKey,
      payload: {...body, if (put) '_method': 'PUT'},
      order: order,
      customerName: customerName,
      status: status,
    );

    if (canKeep) {
      final waits =
          SyncService.unresolvedLocalId(body, const {}) != null ||
          (after != null && (await SyncService.unsent()).any(after));
      if (ApiClient.offline.value || waits) {
        await keep('queued');
        if (!ApiClient.offline.value) {
          unawaited(Future(SyncService.synchronizeAutomatically));
        }
        return null;
      }
    }
    try {
      if (online != null) return await online();
      return await ApiException.decodeAsync(
        await (put ? ApiClient.put : ApiClient.post)(
          Uri.parse('${ApiConfig.baseUrl}/$endpoint'),
          body: {
            ...directPayload ?? payload,
            'branch_id': ?branch,
            if (canKeep) 'operation_uuid': uuid,
          },
        ),
      );
    } on Exception catch (error) {
      if (error is! http.ClientException && error is! TimeoutException) rethrow;
      if (!canKeep) {
        throw const ApiException('تعذر الوصول إلى الخادم؛ لم يُحفظ التغيير.');
      }
      // It may have reached the server: the sync asks about it before sending it again.
      await keep('uncertain');
      return null;
    }
  }
}
