import 'dart:async';

import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'customer_service.dart';
import 'saved_copy.dart';

/// The web «مركز التقارير» through the API: the same reports, filters and totals.
class ReportCenterService {
  const ReportCenterService();

  Uri _uri(String path, [Map<String, String>? query]) => Uri.parse(
    '${ApiConfig.baseUrl}/reports$path',
  ).replace(queryParameters: query == null || query.isEmpty ? null : query);

  /// Groups of reports this user may open, the branches, and whether profit is visible.
  Future<Map<String, dynamic>> index() => SavedCopy.read(_uri(''));

  /// One page of [report] for [filters] (see [ReportFilters.query]).
  Future<Map<String, dynamic>> show(
    String report,
    Map<String, String> filters, {
    int page = 1,
  }) => SavedCopy.read(
    _uri('/${Uri.encodeComponent(report)}', {
      ...filters,
      if (page > 1) 'page': '$page',
    }),
  );

  /// The invoice, return, voucher or note behind a statement row: its title,
  /// date, party, notes, lines and totals, read-only.
  Future<Map<String, dynamic>> statementDocument(Map document) =>
      SavedCopy.read(
        _uri('/statement/document', {
          'source_order': '${document['source_order']}',
          'source_id': '${document['source_id']}',
        }),
      );

  Future<List<Map<String, dynamic>>> parties(
    String search, {
    String type = 'all',
  }) async {
    final http.Response response;
    try {
      response = await ApiClient.get(
        _uri('/parties', {
          if (search.trim().isNotEmpty) 'search': search.trim(),
          'type': type,
        }),
        timeout: ApiClient.offline.value ? ApiClient.savedCopyWait : null,
      );
    } on http.ClientException {
      return _savedParties(search, type);
    } on TimeoutException {
      return _savedParties(search, type);
    }
    return _list(ApiException.decode(response)['parties']);
  }

  /// Without internet: the customers and suppliers kept on this device, except those added
  /// here and not sent yet (the server has no reports for them).
  static Future<List<Map<String, dynamic>>> _savedParties(
    String search,
    String type,
  ) async {
    final customers = CustomerService();
    List<dynamic> rows;
    try {
      rows = await customers.fetchWholesaleParties();
    } catch (_) {
      rows = await customers.fetchCustomers(preferCache: true);
    }
    final text = search.trim().toLowerCase();
    return _list(rows).where((party) {
      if ((SaleData.id(party['id']) ?? 0) <= 0) return false;
      if (type == 'customer' && party['type'] == 'supplier') return false;
      return text.isEmpty ||
          [
            'name',
            'phone',
            'code',
          ].any((key) => '${party[key] ?? ''}'.toLowerCase().contains(text));
    }).toList();
  }

  Future<List<Map<String, dynamic>>> products(String search) async {
    if (search.trim().isEmpty) return const [];
    final data = await SavedCopy.read(
      _uri('/products', {'search': search.trim()}),
    );
    return _list(data['products']);
  }

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : const [];
}
