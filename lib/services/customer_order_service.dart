import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';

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
    final data = await ApiException.decodeAsync(response);
    return (
      [
        for (final order in data['orders'] as List? ?? const [])
          Map<String, dynamic>.from(order as Map),
      ],
      int.tryParse('${data['ready_count'] ?? 0}') ?? 0,
    );
  }

  Future<Map<String, dynamic>> fetch(int id) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/customer-orders/$id'),
    );
    final data = await ApiException.decodeAsync(response);
    return Map<String, dynamic>.from(data['order'] as Map);
  }

  /// `processing` («قيد التجهيز»), `cancelled`, or `open` to wait for the goods again.
  Future<Map<String, dynamic>> setStatus(int id, String status) async {
    final response = await ApiClient.post(
      Uri.parse('$baseUrl/pos/customer-orders/$id/status'),
      body: {'status': status},
    );
    final data = await ApiException.decodeAsync(response);
    return Map<String, dynamic>.from(data['order'] as Map);
  }
}
