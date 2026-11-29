import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';

class ProductMaintenanceService {
  Future<Map<String, dynamic>> save(
    String path,
    Map<String, dynamic> payload,
  ) async {
    if (ApiClient.offline.value) {
      throw const ApiException(
        'إضافة الأصناف وربط الباركود يتطلبان الاتصال بالخادم. السلة الحالية محفوظة.',
      );
    }
    final response = await ApiClient.post(
      Uri.parse('${ApiConfig.baseUrl}/$path'),
      body: payload,
    );
    if (response.statusCode == 405) {
      throw const ApiException(
        'يلزم تحديث API على الاستضافة لتفعيل إضافة الأصناف وربط الباركود.',
      );
    }
    final data = ApiException.decode(response);
    if (data['product'] is! Map || data['product']['id'] == null) {
      throw const ApiException(
        'لم يصل تأكيد الصنف من الخادم. حدّث الأصناف قبل إعادة المحاولة.',
      );
    }
    return Map<String, dynamic>.from(data['product']);
  }

  static const _onlineOnly = ApiException(
    'تعديل المنتج يتطلب الاتصال بالخادم. حاول مرة أخرى عند عودة الاتصال.',
  );

  /// The web «تعديل المنتج» form: the product, the branches this user may price,
  /// the current branch stock and the categories.
  Future<Map<String, dynamic>> loadEdit(int productId, int branchId) async {
    if (ApiClient.offline.value) throw _onlineOnly;
    final response = await ApiClient.get(
      Uri.parse('${ApiConfig.baseUrl}/pos/products/$productId/edit')
          .replace(queryParameters: {'branch_id': '$branchId'}),
    );
    _requireEndpoint(response.statusCode);
    final data = ApiException.decode(response);
    if (data['product'] is! Map || data['branches'] is! List) {
      throw const ApiException('وصل رد غير مكتمل لبيانات المنتج.');
    }
    return data;
  }

  /// Saves the form; the server keeps branches the user may not price as they are.
  Future<Map<String, dynamic>> update(
    int productId,
    Map<String, dynamic> payload,
  ) async {
    if (ApiClient.offline.value) throw _onlineOnly;
    final response = await ApiClient.put(
      Uri.parse('${ApiConfig.baseUrl}/pos/products/$productId'),
      body: payload,
    );
    _requireEndpoint(response.statusCode);
    final data = ApiException.decode(response);
    if (data['product'] is! Map) {
      throw const ApiException('لم يصل تأكيد حفظ المنتج من الخادم.');
    }
    return Map<String, dynamic>.from(data['product']);
  }

  static void _requireEndpoint(int status) {
    if (status == 404 || status == 405) {
      throw const ApiException(
        'يلزم تحديث API على الاستضافة لتفعيل تعديل المنتج من التطبيق.',
      );
    }
  }
}
