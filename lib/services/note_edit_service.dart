import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';

/// A debit or credit note opened from a report or an account statement, and changed there: its
/// party, amount, date and notes (the server moves the balances by the change).
class NoteEditService {
  const NoteEditService();

  Uri _uri(int id) => Uri.parse('${ApiConfig.baseUrl}/account-notes/$id');

  Future<Map<String, dynamic>> fetch(int id) async {
    final data = ApiException.decode(await ApiClient.get(_uri(id)));
    return Map<String, dynamic>.from(data['note'] as Map);
  }

  /// The customers and suppliers a note can be moved to.
  Future<List<dynamic>> parties() async {
    final data = ApiException.decode(
      await ApiClient.get(
        Uri.parse('${ApiConfig.baseUrl}/account-notes/parties'),
      ),
    );
    return data['parties'] as List;
  }

  /// Saves the changes ([partyId] only when the note moves to another account); returns the server's message and the note as saved.
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String notes,
    int? partyId,
  }) async {
    final data = ApiException.decode(
      await ApiClient.put(
        _uri(id),
        headers: {'Content-Type': 'application/json'},
        body: {
          'party_id': ?partyId,
          'amount': amount,
          'note_date': date,
          'notes': notes,
        },
      ),
    );
    return (
      '${data['message'] ?? 'تم تعديل الإشعار.'}',
      Map<String, dynamic>.from(data['note'] as Map),
    );
  }
}
