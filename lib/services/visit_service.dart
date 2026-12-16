import 'dart:async';

import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'offline_action.dart';
import 'saved_copy.dart';
import 'sync_service.dart';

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

  /// Whether the server could not be reached and the day's list was never opened here, so the
  /// list holds only what was added on this device.
  bool dayMissing = false;

  static const _record = 'customer-visits/record';

  static Uri _day(DateTime date) =>
      Uri.parse('$baseUrl/customer-visits')
          .replace(queryParameters: {'date': dateKey(date)});

  Future<List<Map<String, dynamic>>> fetch(DateTime date) async {
    Map<String, dynamic> page;
    try {
      page = await SavedCopy.read(_day(date));
      dayMissing = false;
    } on SavedCopyMissing {
      if (ApiClient.offlineStore == null) rethrow;
      page = {'visits': <Object?>[]};
      dayMissing = true;
    }
    final savedAt = SavedCopy.savedAt(page);
    savedPage = savedAt == null ? null : page;
    final visits = _visits(page);
    final missing = await SyncService.missingFrom(
      dayMissing ? DateTime(2000) : savedAt,
    );
    for (final record in missing) {
      final visit = record['order'];
      if (record['endpoint'] != _record ||
          visit is! Map ||
          (record['payload'] as Map?)?['date'] != dateKey(date)) {
        continue;
      }
      final customer = _customerId(visit);
      final index = visits.indexWhere((row) => _customerId(row) == customer);
      if (index < 0) {
        visits.add(Map<String, dynamic>.from(visit));
      } else if ((record['payload'] as Map).containsKey('outcome')) {
        visits[index] = {
          ...visits[index],
          'outcome': visit['outcome'],
          'notes': visit['notes'],
          if (visit['offline_pending'] == true) 'offline_pending': true,
        };
      }
    }
    return visits;
  }

  static int? _customerId(Map visit) =>
      SaleData.id((visit['customer'] as Map?)?['id']);

  /// Puts [customers] on the day's list; without internet they join it on this device.
  Future<List<Map<String, dynamic>>> addCustomers(
    DateTime date,
    List<Map<String, dynamic>> customers,
  ) async {
    final ids = [
      for (final customer in customers) SaleData.id(customer['id'])!,
    ];
    final waits =
        ApiClient.offline.value ||
        ids.any((id) => id < 0) ||
        (await _waiting()).isNotEmpty;
    if (!waits || ApiClient.offlineStore == null) {
      try {
        return await add(date, ids);
      } on Exception catch (error) {
        // Joining the list twice keeps one line, so it is safe to keep and send again.
        if (ApiClient.offlineStore == null ||
            (error is! http.ClientException && error is! TimeoutException)) {
          rethrow;
        }
        ApiClient.offline.value = true;
      }
    }
    for (final customer in customers) {
      await _send(date, {
        'id': null,
        'outcome': null,
        'notes': null,
        'customer': customer,
      }, addOnly: true);
    }
    return fetch(date);
  }

  /// Records what came of [visit]; returns it as it is now, marked `offline_pending` when the
  /// result was kept on this device.
  Future<Map<String, dynamic>> record(
    DateTime date,
    Map<String, dynamic> visit, {
    required String? outcome,
    required String notes,
  }) {
    final id = SaleData.id(visit['id']);
    return _send(
      date,
      {...visit, 'outcome': outcome, 'notes': notes},
      online: id == null
          ? null
          : () async => {
              'visit': await update(id, outcome: outcome, notes: notes),
            },
    );
  }

  static Future<List<Map<String, dynamic>>> _waiting() async => [
    for (final record in await SyncService.unsent())
      if (record['endpoint'] == _record) record,
  ];

  Future<Map<String, dynamic>> _send(
    DateTime date,
    Map<String, dynamic> visit, {
    bool addOnly = false,
    Future<Map<String, dynamic>> Function()? online,
  }) async {
    final customer = visit['customer'] as Map?;
    final answer = await OfflineAction.send(
      endpoint: _record,
      resultKey: 'visit',
      payload: {
        'date': dateKey(date),
        'party_id': _customerId(visit),
        if (!addOnly) ...{'outcome': visit['outcome'], 'notes': visit['notes']},
      },
      order: visit,
      customerName: customer?['name']?.toString(),
      after: (record) => record['endpoint'] == _record,
      online: online,
    );
    return answer == null
        ? {...visit, 'offline_pending': true}
        : Map<String, dynamic>.from(answer['visit'] as Map);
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
