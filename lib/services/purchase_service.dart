import 'dart:typed_data';

import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';

/// The «فاتورة مشتريات» API: one saved purchase invoice at a time, as on the web page.
class PurchaseService {
  static String get baseUrl => ApiConfig.baseUrl;

  static const latestOffline =
      'لا يوجد اتصال بالخادم؛ تظهر آخر فواتير المشتريات بعد عودة الاتصال والمزامنة.';

  /// The newest purchase invoice, the one before/after [before]/[after], or the one numbered [search].
  Future<Map<String, dynamic>> fetch(
    int branchId, {
    int? before,
    int? after,
    String? search,
  }) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/purchases').replace(
        queryParameters: {
          'branch_id': '$branchId',
          if (before != null) 'before': '$before',
          if (after != null) 'after': '$after',
          if (search != null && search.isNotEmpty) 'search': search,
        },
      ),
      cacheForOffline: true,
    );
    // A saved copy of «the newest invoice» can be days old: never show it as the newest.
    if (response.headers['x-wasla-offline'] == 'true' &&
        before == null &&
        after == null &&
        (search == null || search.isEmpty)) {
      throw const ApiException(latestOffline);
    }
    final data = await ApiException.decodeAsync(response);
    if (data['purchase'] is! Map) {
      throw const ApiException('لا توجد فاتورة مشتريات مطابقة.');
    }
    return Map<String, dynamic>.from(data['purchase']);
  }

  /// The web «استعلام» list: up to 100 invoices, newest first, matching [search].
  Future<List<Map<String, dynamic>>> search(int branchId, String search) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/purchases/search').replace(
        queryParameters: {
          'branch_id': '$branchId',
          if (search.trim().isNotEmpty) 'search': search.trim(),
        },
      ),
    );
    final data = await ApiException.decodeAsync(response);
    return [
      for (final purchase in data['purchases'] as List? ?? const [])
        Map<String, dynamic>.from(purchase as Map),
    ];
  }

  /// Deletes a saved invoice as the web «حذف» does; returns the server's message.
  Future<String> delete(int purchaseId) async {
    final response = await ApiClient.delete(
      Uri.parse('$baseUrl/pos/purchases/$purchaseId'),
    );
    final data = await ApiException.decodeAsync(response);
    return '${data['message'] ?? 'تم حذف فاتورة المشتريات.'}';
  }

  /// The PDF the web prints for this invoice, and the paper it was laid out on
  /// (`a4`, `80mm` or `58mm`); [thermal] asks for the store's thermal roll.
  Future<(Uint8List, String)> pdf(
    int purchaseId, {
    bool thermal = false,
  }) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/purchases/$purchaseId/pdf')
          .replace(queryParameters: {if (thermal) 'paper': '80mm'}),
      timeout: const Duration(seconds: 45),
    );
    if (response.statusCode != 200 ||
        !(response.headers['content-type'] ?? '').contains('pdf')) {
      await ApiException.decodeAsync(response);
      throw const ApiException('تعذر تحميل ملف الفاتورة للطباعة.');
    }
    return (response.bodyBytes, response.headers['x-print-paper'] ?? 'a4');
  }
}
