import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'checkout_service.dart';

class ReturnService {
  /// An invoice looked up once is kept on the device, so a return can be
  /// recorded for it later without internet.
  Future<Map<String, dynamic>?> findInvoice(String invoiceNumber) async {
    final http.Response response;
    try {
      response = await ApiClient.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/orders/invoice/${Uri.encodeComponent(invoiceNumber)}',
        ),
        cacheForOffline: true,
        preferCache: ApiClient.offline.value,
      );
    } on http.ClientException {
      throw const ApiException(
        'لا يوجد اتصال، وهذه الفاتورة لم تُفتح على هذا الجهاز من قبل. اتصل بالإنترنت للبحث عنها.',
      );
    }
    if (response.statusCode == 404) return null;
    final data = ApiException.decode(response);
    if (data['order'] is! Map) {
      throw const ApiException('تعذر قراءة بيانات الفاتورة.');
    }
    return Map<String, dynamic>.from(data['order']);
  }

  CheckoutService journal(int branchId) => CheckoutService(
    scope: [
      ApiConfig.baseUrl,
      ApiClient.user?['tenant_id'],
      ApiClient.user?['id'],
      branchId,
      'return',
    ].join('|'),
    resultKey: 'return_order',
    // Without internet the return is kept on the device and sent with the
    // other saved documents; the server books it on the shift open then.
    offlineEndpoint: 'orders/returns',
    requireOfflineShift: false,
    send: (payload) => ApiClient.post(
      Uri.parse('${ApiConfig.baseUrl}/orders/returns'),
      body: payload,
    ),
  );
}
