import 'dart:async';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'offline_action.dart';

class ProductMaintenanceService {
  const ProductMaintenanceService({this.savedForm});

  /// The form as this device knows it, used when the server cannot be reached. Without it,
  /// editing needs the connection.
  final Map<String, dynamic>? savedForm;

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
    if (ApiClient.offline.value) return savedForm ?? (throw _onlineOnly);
    final http.Response response;
    try {
      response = await ApiClient.get(
        Uri.parse('${ApiConfig.baseUrl}/pos/products/$productId/edit')
            .replace(queryParameters: {'branch_id': '$branchId'}),
      );
    } on http.ClientException {
      return savedForm ?? (throw _onlineOnly);
    } on TimeoutException {
      return savedForm ?? (throw _onlineOnly);
    }
    _requireEndpoint(response.statusCode);
    final data = ApiException.decode(response);
    if (data['product'] is! Map || data['branches'] is! List) {
      throw const ApiException('وصل رد غير مكتمل لبيانات المنتج.');
    }
    return data;
  }

  /// Saves the form; the server keeps branches the user may not price as they are. With a
  /// [savedForm], a save that cannot reach the server keeps [changes] on this device and
  /// returns the product marked `offline_pending`. A new stock quantity is never kept: sent
  /// later, it would undo the sales made meanwhile.
  Future<Map<String, dynamic>> update(
    int productId,
    Map<String, dynamic> payload, {
    Map<String, dynamic>? changes,
  }) async {
    if (savedForm != null &&
        changes != null &&
        !changes.containsKey('stock_quantity')) {
      final endpoint = 'pos/products/$productId';
      final order = {
        'id': productId,
        'name': payload['name'],
        'offline_pending': true,
      };
      try {
        final data = await OfflineAction.send(
          endpoint: endpoint,
          resultKey: 'product',
          payload: {...changes, 'changes_only': true},
          directPayload: payload,
          put: true,
          order: order,
          customerName: '${payload['name']}',
          after: (record) => record['endpoint'] == endpoint,
        );
        if (data == null) return order;
        return Map<String, dynamic>.from(data['product'] as Map);
      } on ApiException catch (error) {
        _requireEndpoint(error.statusCode ?? 0);
        rethrow;
      }
    }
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
