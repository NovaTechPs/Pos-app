import 'dart:typed_data';

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'offline_action.dart';
import 'sync_service.dart';

/// The «فاتورة مبيعات» API on Windows: the web page's sales invoices, one at a time.
class SalesInvoiceService {
  static String get baseUrl => ApiConfig.baseUrl;

  static const latestOffline =
      'لا يوجد اتصال بالخادم؛ تظهر آخر فواتير المبيعات بعد عودة الاتصال والمزامنة.';

  /// What this user sees on the screen: tax fields, cost and profit, receipts.
  Future<Map<String, dynamic>> setup(int branchId) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/sales-invoices/setup')
          .replace(queryParameters: {'branch_id': '$branchId'}),
      cacheForOffline: true,
      preferCache: ApiClient.offline.value,
      savedCopyTimeout: ApiClient.savedCopyWait,
    );
    return Map<String, dynamic>.from(await ApiException.decodeAsync(response));
  }

  /// The newest invoice, the one before/after [before]/[after], the one with [id],
  /// or the one numbered [search].
  Future<Map<String, dynamic>> fetch(
    int branchId, {
    int? id,
    int? before,
    int? after,
    String? search,
  }) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/sales-invoices').replace(
        queryParameters: {
          'branch_id': '$branchId',
          if (id != null) 'id': '$id',
          if (before != null) 'before': '$before',
          if (after != null) 'after': '$after',
          if (search != null && search.isNotEmpty) 'search': search,
        },
      ),
      cacheForOffline: true,
    );
    // A saved copy of «the newest invoice» can be days old: never show it as the newest.
    if (response.headers['x-wasla-offline'] == 'true' &&
        id == null &&
        before == null &&
        after == null &&
        (search == null || search.isEmpty)) {
      throw const ApiException(latestOffline);
    }
    final data = await ApiException.decodeAsync(response);
    if (data['invoice'] is! Map) {
      throw const ApiException('لا توجد فاتورة مبيعات مطابقة.');
    }
    return _withReceipts(
      Map<String, dynamic>.from(data['invoice']),
      response.headers['x-wasla-offline'] == 'true'
          ? DateTime.tryParse(ApiClient.cachedAt.value ?? '')
          : null,
    );
  }

  static String _receiptsOf(Object? orderId) =>
      'pos/sales-invoices/$orderId/receipts';

  /// [invoice] with the receipts made on this device that it does not show yet.
  static Future<Map<String, dynamic>> _withReceipts(
    Map<String, dynamic> invoice,
    DateTime? readAt,
  ) async {
    var shown = invoice;
    for (final record in await SyncService.missingFrom(readAt)) {
      if (record['endpoint'] != _receiptsOf(invoice['id'])) continue;
      final order = record['order'];
      shown = record['status'] == 'confirmed' && order is Map
          ? Map<String, dynamic>.from(order)
          : _withReceipt(shown, record['payload'] as Map);
    }
    return shown;
  }

  /// The invoice with a receipt still to be sent. The customer's balance stays the server's
  /// last one, as for every other document waiting on this device.
  static Map<String, dynamic> _withReceipt(
    Map<String, dynamic> invoice,
    Map receipt,
  ) {
    double number(Object? value) => SaleData.number(value) ?? 0;
    final total = number(invoice['total']);
    final paid = number(invoice['paid_amount']) + number(receipt['amount']);
    return {
      ...invoice,
      'paid_amount': paid > total ? total : paid,
      'receipts': [
        ...?invoice['receipts'] as List?,
        {
          'amount': receipt['amount'],
          'payment_method': receipt['payment_method'],
          'notes': receipt['notes'],
          'offline_pending': true,
        },
      ],
      'offline_pending': true,
    };
  }

  /// The web «استعلام» list: up to 100 invoices, newest first, matching [search].
  Future<List<Map<String, dynamic>>> search(int branchId, String search) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/sales-invoices/search').replace(
        queryParameters: {
          'branch_id': '$branchId',
          if (search.trim().isNotEmpty) 'search': search.trim(),
        },
      ),
    );
    final data = await ApiException.decodeAsync(response);
    return [
      for (final invoice in data['invoices'] as List? ?? const [])
        Map<String, dynamic>.from(invoice as Map),
    ];
  }

  /// «المحذوفات»: the deleted sales invoices the user may bring back, newest first.
  Future<List<Map<String, dynamic>>> deleted(String search) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/sales-invoices/deleted').replace(
        queryParameters: {
          if (search.trim().isNotEmpty) 'search': search.trim(),
        },
      ),
    );
    final data = await ApiException.decodeAsync(response);
    return [
      for (final invoice in data['invoices'] as List? ?? const [])
        Map<String, dynamic>.from(invoice as Map),
    ];
  }

  /// A deleted invoice with its lines, to restore it or copy it into a new invoice.
  Future<Map<String, dynamic>> deletedInvoice(int orderId) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/sales-invoices/deleted/$orderId'),
    );
    final data = await ApiException.decodeAsync(response);
    return Map<String, dynamic>.from(data['invoice'] as Map);
  }

  /// «حركة الصنف»: the product's sales, returns and purchases in the branch.
  Future<Map<String, dynamic>> movement(int productId, int branchId) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/products/$productId/movement')
          .replace(queryParameters: {'branch_id': '$branchId'}),
    );
    return Map<String, dynamic>.from(await ApiException.decodeAsync(response));
  }

  /// A receipt voucher on a saved invoice, or [paymentId]'s receipt changed;
  /// returns the invoice as it is now. Without internet a new receipt is kept on this device
  /// and the invoice returned is `offline_pending`; changing a receipt needs the server.
  Future<Map<String, dynamic>> settle(
    Map<String, dynamic> invoice, {
    required double amount,
    required String method,
    String? notes,
    int? paymentId,
  }) async {
    final endpoint = _receiptsOf(invoice['id']);
    final payload = <String, dynamic>{
      'amount': double.parse(amount.toStringAsFixed(2)),
      'payment_method': method,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'payment_id': ?paymentId,
    };
    if (paymentId != null) {
      if (ApiClient.offline.value) {
        throw const ApiException('تعديل سند قبض محفوظ يحتاج اتصالاً بالخادم.');
      }
      final response = await ApiClient.post(
        Uri.parse('$baseUrl/$endpoint'),
        body: payload,
      );
      final data = await ApiException.decodeAsync(response);
      return Map<String, dynamic>.from(data['invoice'] as Map);
    }
    final data = await OfflineAction.send(
      endpoint: endpoint,
      resultKey: 'invoice',
      payload: payload,
      order: {
        'type': 'receipt',
        'invoice_number': invoice['invoice_number'],
        'customer_id': invoice['customer_id'],
        'amount': payload['amount'],
      },
      customerName: invoice['customer_name']?.toString(),
      after: (record) => record['endpoint'] == endpoint,
    );
    return data == null
        ? _withReceipt(invoice, payload)
        : Map<String, dynamic>.from(data['invoice'] as Map);
  }

  /// Deletes a saved invoice as the web «حذف» does; returns the server's message.
  Future<String> delete(int orderId, {required bool deleteReceipts}) async {
    final response = await ApiClient.delete(
      Uri.parse(
        '$baseUrl/pos/sales-invoices/$orderId',
      ).replace(queryParameters: {if (deleteReceipts) 'delete_receipts': '1'}),
    );
    final data = await ApiException.decodeAsync(response);
    return '${data['message'] ?? 'تم حذف فاتورة المبيعات.'}';
  }

  /// The PDF the web prints for this invoice, and the paper it was laid out on
  /// (`a4`, `80mm` or `58mm`); [thermal] asks for the store's thermal roll.
  Future<(Uint8List, String)> pdf(int orderId, {bool thermal = false}) async {
    final response = await ApiClient.get(
      Uri.parse('$baseUrl/pos/sales-invoices/$orderId/pdf')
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
