import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'saved_copy.dart';

/// The sales rep's daily customer list: customers to visit, each checked off
/// with what came of the visit (a sale, a collection only, or an order) and a note.
class VisitService {
  static String get baseUrl => ApiConfig.baseUrl;

  /// What a visit can end with, keyed as the server stores it.
  static const outcomes = {
    'sale': 'بيع',
    'collection': 'تحصيل فقط',
    'order': 'يوجد طلبية',
  };

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// The last list read, when it was the copy on this device; null when the server answered.
  Map<String, dynamic>? savedPage;

  static Uri _day(DateTime date) =>
      Uri.parse('$baseUrl/customer-visits')
          .replace(queryParameters: {'date': dateKey(date)});

  Future<List<Map<String, dynamic>>> fetch(DateTime date) async {
    final page = await SavedCopy.read(_day(date));
    savedPage = SavedCopy.savedAt(page) == null ? null : page;
    return _visits(page);
  }

  /// Keeps the day's list as it is now on the device, after a change saved on the server.
  Future<void> keep(DateTime date, List<Map<String, dynamic>> visits) =>
      SavedCopy.keep(_day(date), {'visits': visits});

  Future<List<Map<String, dynamic>>> add(
    DateTime date,
    List<int> customerIds,
  ) async {
    final response = await ApiClient.post(
      Uri.parse('$baseUrl/customer-visits'),
      body: {'date': dateKey(date), 'party_ids': customerIds},
    );
    return _visits(ApiException.decode(response));
  }

  Future<Map<String, dynamic>> update(
    int visitId, {
    required String? outcome,
    required String notes,
  }) async {
    final data = ApiException.decode(
      await ApiClient.patch(
        Uri.parse('$baseUrl/customer-visits/$visitId'),
        body: {'outcome': outcome, 'notes': notes},
      ),
    );
    if (data['visit'] is! Map) {
      throw const ApiException('تعذر قراءة الزيارة.');
    }
    return Map<String, dynamic>.from(data['visit']);
  }

  Future<void> remove(int visitId) async {
    ApiException.decode(
      await ApiClient.delete(Uri.parse('$baseUrl/customer-visits/$visitId')),
    );
  }

  List<Map<String, dynamic>> _visits(Map<String, dynamic> data) {
    if (data['visits'] is! List) {
      throw const ApiException('تعذر قراءة قائمة الزيارات.');
    }
    return (data['visits'] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }
}
