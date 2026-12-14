import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'operation_id.dart';
import 'sync_service.dart';

class CustomerService {
  bool lastFetchOffline = false;
  static String get baseUrl => ApiConfig.baseUrl;

  Future<List<dynamic>> fetchCustomers({bool preferCache = false}) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/customers'),
      cacheForOffline: true,
      preferCache: preferCache,
    );
    final data = await ApiException.decodeAsync(response);
    lastFetchOffline = response.headers['x-wasla-offline'] == 'true';
    if (data['customers'] is! List) {
      throw const ApiException('تعذر قراءة العملاء.');
    }
    return _withAdded(data['customers'] as List);
  }

  /// [rows] and the customers added on this device that they do not hold yet
  /// (still waiting to be sent, or sent since the list was saved).
  static Future<List<dynamic>> _withAdded(List<dynamic> rows) async {
    final List<Map<String, dynamic>> added;
    try {
      added = await SyncService.addedCustomers();
    } catch (_) {
      return rows;
    }
    final ids = {for (final row in rows) SaleData.id((row as Map)['id'])};
    return [...rows, ...added.where((row) => ids.add(SaleData.id(row['id'])))];
  }

  Future<List<dynamic>> fetchWholesaleParties() async {
    final endpoint = Uri.parse('$baseUrl/wholesale/parties');
    Uri? next = endpoint;
    final visited = <String>{};
    final parties = <dynamic>[];
    final ids = <String>{};
    lastFetchOffline = false;
    while (next != null) {
      if (next.origin != endpoint.origin ||
          next.path != endpoint.path ||
          !visited.add(next.toString())) {
        throw const ApiException('تعذر تحميل بقية الزبائن والموردين.');
      }
      final response = await ApiClient.get(
        next,
        cacheForOffline: true,
        preferCache: ApiClient.offline.value,
        savedCopyTimeout: ApiClient.savedCopyWait,
      );
      final data = await ApiException.decodeAsync(response);
      lastFetchOffline |= response.headers['x-wasla-offline'] == 'true';
      final payload = data['parties'];
      final rows = payload is Map ? payload['data'] : payload;
      if (rows is! List ||
          rows.any((row) => row is! Map || row['id'] == null)) {
        throw const ApiException('تعذر قراءة الزبائن والموردين.');
      }
      for (final row in rows) {
        if (ids.add('${row['id']}')) parties.add(row);
      }
      final page = payload is Map ? payload : data;
      final meta = page['meta'] is Map ? page['meta'] as Map : page;
      final links = page['links'];
      final nextUrl =
          page['next_page_url'] ?? (links is Map ? links['next'] : null);
      final current = int.tryParse('${meta['current_page']}');
      final last = int.tryParse('${meta['last_page']}');
      if (nextUrl is String && nextUrl.isNotEmpty) {
        next = next.resolve(nextUrl);
      } else if (current != null && last != null && current < last) {
        next = next.replace(
          queryParameters: {...next.queryParameters, 'page': '${current + 1}'},
        );
      } else {
        next = null;
      }
    }
    return _withAdded(parties);
  }

  /// Adds a customer. Without internet it is kept on this device with a
  /// temporary number and sent before the documents made for it.
  Future<Map<String, dynamic>> createCustomer({
    required String name,
    String? phone,
    String? email,
    String? taxNumber,
    String? address,
    int? branchId,
  }) async {
    final branch = branchId ?? SaleData.id(ApiClient.user?['branch_id']);
    final payload = <String, dynamic>{
      'branch_id': branch,
      'name': name,
      'phone': phone,
      'email': email,
      'tax_number': taxNumber,
      'address': address,
    };
    final uuid = OperationId.create();
    final store = ApiClient.offlineStore;
    Future<Map<String, dynamic>> keep(String status) async {
      final customer = await SyncService.enqueueCustomer(
        store: store!,
        operationUuid: uuid,
        payload: payload,
        status: status,
      );
      return {
        'success': true,
        'queued': true,
        'customer': customer,
        'message': 'حُفظ الزبون على الجهاز دون إنترنت، وسيُرحّل قبل فواتيره.',
      };
    }

    final canKeep =
        store != null && branch != null && !ApiClient.sessionExpired.value;
    if (ApiClient.offline.value) {
      if (canKeep) return keep('queued');
      return {
        'success': false,
        'message': 'إضافة زبون دون إنترنت تحتاج حساباً محفوظاً على الجهاز.',
      };
    }
    try {
      final response = await ApiClient.post(
        Uri.parse('$baseUrl/customers'),
        body: {...payload, if (branch != null) 'operation_uuid': uuid},
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        return {
          'success': true,
          'customer': data['customer'],
          'message': data['message'],
        };
      }
      return {
        'success': false,
        'message': data['message'] ?? 'فشل إضافة العميل',
      };
    } on http.ClientException {
      // The connection dropped: it may or may not have reached the server, so
      // the sync asks the server about this operation before sending it again.
      if (canKeep) return keep('uncertain');
      return {'success': false, 'message': 'تعذر الوصول إلى الخادم.'};
    } on TimeoutException {
      if (canKeep) return keep('uncertain');
      return {'success': false, 'message': 'لم يرد الخادم في الوقت المحدد.'};
    } catch (e) {
      return {'success': false, 'message': 'خطأ في الاتصال: $e'};
    }
  }
}
