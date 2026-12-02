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
}
