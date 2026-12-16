import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'offline_action.dart';
import 'sync_service.dart';

/// «الطلبيات»: orders taken for a customer's next visit. They wait for their goods
/// («بانتظار البضاعة») without moving stock or the customer's balance, and become a
/// sales invoice when they are prepared and sent. Saving goes through the screen's
/// offline queue; this service reads them and changes their status.
class CustomerOrderService {
  static String get baseUrl => ApiConfig.baseUrl;

  /// The orders with [status] (`open` by default: waiting, ready and being prepared),
  /// newest first, and how many are ready to prepare.
  Future<(List<Map<String, dynamic>>, int)> list({
    String status = 'open',
    String search = '',
  }) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/customer-orders').replace(
        queryParameters: {
          'status': status,
          if (search.trim().isNotEmpty) 'search': search.trim(),
        },
      ),
      cacheForOffline: true,
    );
    final readAt = response.headers['x-wasla-offline'] == 'true'
        ? DateTime.tryParse(ApiClient.cachedAt.value ?? '')
        : null;
    final data = await ApiException.decodeAsync(response);
    return (
      await _withChanges(
        [
          for (final order in data['orders'] as List? ?? const [])
            Map<String, dynamic>.from(order as Map),
        ],
        status,
        readAt,
        search: search.trim().isNotEmpty,
      ),
      int.tryParse('${data['ready_count'] ?? 0}') ?? 0,
    );
  }

  static const _open = {'new', 'waiting', 'ready', 'processing'};

  static bool _isStatus(Map record) =>
      RegExp(r'^pos/customer-orders/\d+/status$')
          .hasMatch('${record['endpoint']}');

  /// [orders] with the statuses changed on this device that the list does not show yet; an
  /// order moves to the tab of its new [status].
  static Future<List<Map<String, dynamic>>> _withChanges(
    List<Map<String, dynamic>> orders,
    String status,
    DateTime? readAt, {
    required bool search,
  }) async {
    final rows = [...orders];
    for (final record in await SyncService.missingFrom(readAt)) {
      final changed = record['order'];
      if (!_isStatus(record) || changed is! Map) continue;
      final index = rows.indexWhere(
        (row) => '${row['id']}' == '${changed['id']}',
      );
      final belongs =
          status == 'all' ||
          status == changed['status'] ||
          (status == 'open' && _open.contains(changed['status']));
      if (index >= 0 && !belongs) {
        rows.removeAt(index);
      } else if (index >= 0) {
        rows[index] = Map<String, dynamic>.from(changed);
      } else if (belongs && !search) {
        rows.add(Map<String, dynamic>.from(changed));
      }
    }
    return rows;
  }

  Future<Map<String, dynamic>> fetch(int id) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/customer-orders/$id'),
    );
    final data = await ApiException.decodeAsync(response);
    return Map<String, dynamic>.from(data['order'] as Map);
  }

  /// `processing` («قيد التجهيز»), `cancelled`, or `open` to wait for the goods again. Without
  /// internet the change is kept on this device and the order returned is `offline_pending`.
  Future<Map<String, dynamic>> setStatus(
    Map<String, dynamic> order,
    String status,
  ) async {
    final changed = {
      ...order,
      'status': status == 'open' ? 'waiting' : status,
      'status_label': switch (status) {
        'processing' => 'قيد التجهيز',
        'cancelled' => 'ملغاة',
        _ => 'بانتظار البضاعة',
      },
      // Editing and invoicing an order wait until the server has its new status.
      'editable': false,
      if (status == 'cancelled') 'convertible': false,
    };
    final endpoint = 'pos/customer-orders/${order['id']}/status';
    final data = await OfflineAction.send(
      endpoint: endpoint,
      resultKey: 'order',
      payload: {'status': status},
      order: changed,
      customerName: order['customer_name']?.toString(),
      after: (record) => record['endpoint'] == endpoint,
    );
    return data == null
        ? {...changed, 'offline_pending': true}
        : Map<String, dynamic>.from(data['order'] as Map);
  }
}
