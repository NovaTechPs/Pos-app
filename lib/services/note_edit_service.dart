import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';

/// A debit or credit note opened from a report or an account statement, and changed there: its
/// amount, date and notes (the server moves the party's balance by the change).
class NoteEditService {
  const NoteEditService();

  Uri _uri(int id) => Uri.parse('${ApiConfig.baseUrl}/account-notes/$id');

  Future<Map<String, dynamic>> fetch(int id) async {
    final data = ApiException.decode(await ApiClient.get(_uri(id)));
    return Map<String, dynamic>.from(data['note'] as Map);
  }

  /// Saves the changes; returns the server's message and the note as saved.
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String notes,
  }) async {
    final data = ApiException.decode(
      await ApiClient.put(
        _uri(id),
        headers: {'Content-Type': 'application/json'},
        body: {'amount': amount, 'note_date': date, 'notes': notes},
      ),
    );
    return (
      '${data['message'] ?? 'تم تعديل الإشعار.'}',
      Map<String, dynamic>.from(data['note'] as Map),
    );
  }
}
