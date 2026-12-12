import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';

/// A saved receipt or payment voucher opened from a report or an account statement, and changed
/// there: its amount, date, payment method and notes (the server corrects the party's balance).
class VoucherEditService {
  const VoucherEditService();

  Uri _uri(int id) => Uri.parse('${ApiConfig.baseUrl}/vouchers/$id');

  Future<Map<String, dynamic>> fetch(int id) async {
    final data = ApiException.decode(await ApiClient.get(_uri(id)));
    return Map<String, dynamic>.from(data['voucher'] as Map);
  }

  /// Saves the changes; returns the server's message and the voucher as saved.
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String method,
    required String notes,
  }) async {
    final data = ApiException.decode(
      await ApiClient.put(
        _uri(id),
        headers: {'Content-Type': 'application/json'},
        body: {
          'amount': amount,
          'payment_date': date,
          'payment_method': method,
          'notes': notes,
        },
      ),
    );
    return (
      '${data['message'] ?? 'تم تحديث السند.'}',
      Map<String, dynamic>.from(data['voucher'] as Map),
    );
  }
}
