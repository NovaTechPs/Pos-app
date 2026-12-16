import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'offline_store.dart';

/// Durable account-scoped operations. Uncertain writes are only queried.
class SyncService {
  static final busy = ValueNotifier<bool>(false);
  static final revision = ValueNotifier<int>(0);
  static bool _checkoutActive = false;
  static bool _automaticActive = false;

  /// The session whose refused invoices were already sent again in this app run.
  static String? _retriedRejectedFor;
  @visibleForTesting
  static void resetRejectedRetry() => _retriedRejectedFor = null;
  static final lastError = ValueNotifier<String?>(null);
  static String? _errorToken;
  static String? get currentError =>
      _errorToken == ApiClient.token ? lastError.value : null;

  static Future<void> synchronizeAutomatically() async {
    if (_automaticActive ||
        ApiClient.workOffline.value ||
        busy.value ||
        _checkoutActive ||
        ApiClient.token == null ||
        ApiClient.sessionExpired.value) {
      return;
    }
    _automaticActive = true;
    final token = ApiClient.token;
    try {
      // Once per app run, invoices the server refused are sent again: a refusal may
      // come from a rule the server has since dropped (an updated server accepts offline
      // sales at their own prices). The operation ID makes a resend safe.
      if (_retriedRejectedFor != token) {
        _retriedRejectedFor = token;
        for (final record in await pendingRecords()) {
          final uuid = record['payload']?['operation_uuid'];
          if (record['status'] == 'rejected' && uuid is String) {
            await retryRejected(uuid);
          }
        }
      }
      final pending = await pendingRecords();
      if (token != ApiClient.token || busy.value || _checkoutActive) return;
      if (pending.any(
        (record) =>
            const {'queued', 'sending', 'uncertain'}.contains(record['status']),
      )) {
        await _synchronize(pending);
      }
    } catch (error) {
      if (token == ApiClient.token) {
        _errorToken = token;
        lastError.value = _errorMessage(error);
      }
    } finally {
      _automaticActive = false;
    }
  }

  static String _errorMessage(Object error) {
    if (error is StateError) return error.message.toString();
    if (error is http.ClientException || error is TimeoutException) {
      return 'تعذر الوصول إلى API على ${Uri.parse(ApiConfig.baseUrl).host}. ستُعاد محاولة المزامنة تلقائياً؛ لا تُرسل الفواتير غير المؤكدة مرة ثانية.';
    }
    return 'تعذرت المزامنة: $error';
  }

  static bool beginCheckout() {
    if (busy.value || _checkoutActive) return false;
    _checkoutActive = true;
    return true;
  }

  static void endCheckout() => _checkoutActive = false;

  /// The cashier's «ترحيل»: sends every saved document now, even while
  /// «العمل بدون إنترنت» is on (that choice only stops automatic sending).
  static Future<void> synchronize() => ApiClient.workOffline.value
      ? ApiClient.whilePosting(_synchronize)
      : _synchronize();

  static Future<void> _synchronize([
    List<Map<String, dynamic>>? snapshot,
  ]) async {
    if (busy.value) return;
    if (_checkoutActive) {
      throw StateError('انتظر اكتمال حفظ الفاتورة قبل المزامنة.');
    }
    final store = ApiClient.offlineStore;
    final token = ApiClient.token;
    if (store == null || token == null || ApiClient.sessionExpired.value) {
      throw StateError('سجّل الدخول بالحساب الذي حفظ العمليات أولاً.');
    }
    busy.value = true;
    _errorToken = token;
    lastError.value = null;
    var contactedServer = false;
    try {
      final customers = await localIds();
      for (var record in snapshot ?? await store.pendingOperations()) {
        if (ApiClient.token != token || ApiClient.sessionExpired.value) break;
        if (const {
          'confirmed',
          'rejected',
          'verified_saved',
        }.contains(record['status'])) {
          continue;
        }
        final uuid = record['payload']['operation_uuid'];
        final resultKey = '${record['result_key'] ?? 'order'}';
        if (record['status'] != 'queued') {
          final check = await ApiClient.get(
            Uri.parse('${ApiConfig.baseUrl}/sale-operations/$uuid'),
          );
          if (check.statusCode == 200) {
            contactedServer = true;
            final data = jsonDecode(check.body);
            if (data['status'] == 'confirmed' &&
                data['result']?[resultKey] is Map) {
              await store.saveOperation({
                ...record,
                'status': 'confirmed',
                'order': data['result'][resultKey],
                'message': null,
              });
              final localId = _localIdOf(record);
              final serverId = SaleData.id(data['result'][resultKey]['id']);
              if (localId != null && serverId != null) {
                customers[localId] = serverId;
              }
              continue;
            }
          }
          // 404: the server holds no result for this ID, so nothing was saved
          // (a waking server answers 503 or times out). Resending is safe:
          // the server keeps one result per operation ID and replays it.
          if (check.statusCode != 404) {
            final message =
                'توجد عملية لم يتأكد حفظها على الخادم بعد؛ ستُعاد محاولة التحقق منها تلقائياً.';
            await store.saveOperation({...record, 'message': message});
            lastError.value = message;
            continue;
          }
          contactedServer = true;
        }
        if (record['offline_shift_id'] == null &&
            record['requires_shift'] != false) {
          throw StateError('عملية محلية بلا وردية معتمدة؛ تحتاج مراجعة.');
        }
        if (ApiClient.token != token || ApiClient.sessionExpired.value) break;
        // A customer added or a shift opened without internet goes first; its
        // documents then carry the number the server gave it.
        final local = unresolvedLocalId({
          ...?record['payload'] as Map?,
          'record_shift': record['offline_shift_id'],
        }, customers);
        if (local != null) {
          final added = await _localOperation(store, local);
          final shift = added?['local_shift_id'] != null;
          // Refused, gone, or settled by hand without the server's number:
          // this document cannot name it, so it waits for review.
          if (added == null ||
              const {'rejected', 'verified_saved'}.contains(added['status'])) {
            final message = shift
                ? 'لم تُفتح الوردية المحلية على الخادم (${added?['message'] ?? ''})؛ هذا المستند يحتاج مراجعة.'
                : 'لم يُحفظ الزبون الجديد «${added?['order']?['name'] ?? ''}» على الخادم؛ أضفه من جديد واختره في هذا المستند.';
            await store.saveOperation({
              ...record,
              'status': 'rejected',
              'message': message,
              'rejected_at': DateTime.now().toUtc().toIso8601String(),
            });
            lastError.value = message;
            continue;
          }
          final message = shift
              ? 'ينتظر ترحيل فتح الوردية أولاً.'
              : 'ينتظر ترحيل الزبون الجديد أولاً.';
          await store.saveOperation({...record, 'message': message});
          lastError.value = message;
          break;
        }
        final resolved = withLocalIds(record, customers);
        if (!identical(resolved, record)) {
          record = resolved;
          await store.saveOperation(record);
        }
        record = {...record, 'status': 'sending'};
        await store.saveOperation(record);
        // The sale already happened: the server keeps this time and the
        // original shift, even if that shift closed before the sync.
        final response = await ApiClient.post(
          Uri.parse('${ApiConfig.baseUrl}/${record['endpoint']}'),
          body: {
            ...Map<String, dynamic>.from(record['payload']),
            'offline_sold_at':
                record['payload']['offline_sold_at'] ?? record['created_at'],
          },
        );
        contactedServer = true;
        dynamic data;
        try {
          data = jsonDecode(response.body);
        } catch (_) {
          data = null;
        }
        if ((response.statusCode == 200 || response.statusCode == 201) &&
            data is Map &&
            data[resultKey] is Map &&
            data[resultKey]['id'] != null) {
          await store.saveOperation({
            ...record,
            'status': 'confirmed',
            'order': data[resultKey],
            'message': null,
          });
          final localId = _localIdOf(record);
          final serverId = SaleData.id(data[resultKey]['id']);
          if (localId != null && serverId != null) {
            customers[localId] = serverId;
          }
        } else {
          // A shift opened on this device while one was already open on the
          // server (from another device): its documents join that shift.
          if (record['endpoint'] == 'shifts/open' &&
              response.statusCode == 409) {
            final open = await _serverOpenShift(record['payload']);
            final localId = _localIdOf(record);
            final serverId = SaleData.id(open?['id']);
            if (open != null && localId != null && serverId != null) {
              await store.saveOperation({
                ...record,
                'status': 'confirmed',
                'order': open,
                'message': 'كانت لديك وردية مفتوحة على الخادم؛ رُبطت بها فواتير هذه الوردية.',
              });
              customers[localId] = serverId;
              continue;
            }
          }
          // A close for a shift the server already closed, or a check-in for
          // someone already in, changes nothing: it must not hold back the
          // documents behind it.
          final settledShift =
              const {
                'shifts/close',
                'employee/attendance/clock',
              }.contains(record['endpoint']) &&
              response.statusCode == 409;
          final rejected =
              settledShift ||
              (response.statusCode >= 400 &&
                  response.statusCode < 500 &&
                  !const {408, 409}.contains(response.statusCode));
          final errors = data is Map ? data['errors'] : null;
          final first = errors is Map && errors.isNotEmpty
              ? errors.values.first
              : null;
          final detail = first is List && first.isNotEmpty
              ? first.first
              : first;
          final message =
              (detail ??
                      (data is Map ? data['message'] : null) ??
                      'لم يصل تأكيد صالح')
                  .toString();
          await store.saveOperation({
            ...record,
            'status': rejected ? 'rejected' : 'uncertain',
            'message': message,
            if (rejected)
              'rejected_at': DateTime.now().toUtc().toIso8601String(),
          });
          lastError.value = message;
          // One invoice the server refused must not hold back the others behind it;
          // an unclear answer (server error) stops here and is checked again later.
          if (rejected) continue;
          break;
        }
      }
      if (!contactedServer) {
        final response = await ApiClient.get(
          Uri.parse('${ApiConfig.baseUrl}/theme'),
        );
        if (response.statusCode != 200) {
          throw StateError('تعذر الاتصال بالخادم أو انتهت صلاحية الجلسة.');
        }
      }
      ApiClient.offline.value = false;
      ApiClient.cachedAt.value = null;
    } catch (error) {
      if (token == ApiClient.token) lastError.value = _errorMessage(error);
      rethrow;
    } finally {
      revision.value++;
      busy.value = false;
    }
  }

  static Future<List<Map<String, dynamic>>> records() async =>
      await ApiClient.offlineStore?.operations() ?? [];

  static Future<List<Map<String, dynamic>>> pendingRecords() async =>
      await ApiClient.offlineStore?.pendingOperations() ?? [];

  /// Puts an invoice the server refused back in the queue, keeping its
  /// operation ID: the server records only successful saves, so it is sent
  /// once more and can never be saved twice.
  static Future<void> retryRejected(String uuid) async {
    final store = ApiClient.offlineStore;
    final record = await store?.operation(uuid);
    if (store == null || record == null || record['status'] != 'rejected') {
      return;
    }
    await store.saveOperation({...record, 'status': 'queued', 'message': null});
    revision.value++;
  }

  /// Used only after an explicit cashier check against the server ledger.
  static Future<void> resolveAfterVerification(
    String uuid, {
    required bool wasSaved,
  }) async {
    if (!beginCheckout()) throw StateError('انتظر اكتمال العملية الحالية.');
    try {
      final store = ApiClient.offlineStore;
      final record = await store?.operation(uuid);
      if (store == null || record == null) {
        throw StateError('تعذر العثور على العملية في هذا الحساب.');
      }
      if (!const {
        'sending',
        'uncertain',
        'rejected',
      }.contains(record['status'])) {
        return;
      }
      await store.saveOperation({
        ...record,
        'status': wasSaved ? 'verified_saved' : 'rejected',
        'message': wasSaved
            ? 'تحقق الكاشير يدويًا من حفظها على الخادم'
            : 'تحقق الكاشير يدويًا من عدم حفظها؛ لم يُعد إرسالها',
      });
      revision.value++;
    } finally {
      endCheckout();
    }
  }

  /// Invoice total from its lines when the payload does not carry one; a receipt uses its amount.
  static Object? _localTotal(Map payload) {
    final items = payload['items'];
    if (items is! List) return payload['amount'];
    var total = 0.0;
    for (final item in items) {
      if (item is Map) {
        total +=
            (num.tryParse('${item['quantity']}') ?? 0) *
            (num.tryParse('${item['price']}') ?? 0);
      }
    }
    total -= num.tryParse('${payload['discount_amount'] ?? 0}') ?? 0;
    return double.parse(total.toStringAsFixed(2));
  }

  static Future<Map<String, dynamic>> enqueue({
    required OfflineStore store,
    required Map<String, dynamic> record,
    required String endpoint,
    required Object? shiftId,
    String resultKey = 'order',
    bool requiresShift = true,
  }) async {
    final uuid = record['payload']['operation_uuid'] as String;
    final payload = record['payload'] as Map;
    final number = await store.nextOfflineInvoiceNumber();
    final total = payload['total_amount'] ?? _localTotal(payload);
    final order = <String, dynamic>{
      ...payload,
      'id': 'local:$uuid',
      'invoice_number': number,
      if (resultKey == 'voucher') 'voucher_number': number,
      'created_at': record['created_at'],
      'status': 'queued',
      'offline_pending': true,
      'total': total,
      'paid_amount': payload['paid_amount'] ?? total,
      // Printed before the server replies, so the receipt still shows who it is for.
      if (record['customer_name'] != null)
        'customer_name': record['customer_name'],
    };
    final queued = {
      ...record,
      'status': 'queued',
      'order': order,
      'endpoint': endpoint,
      'offline_shift_id': shiftId,
      'result_key': resultKey,
      'requires_shift': requiresShift,
      // Kept after sync replaces the order with the server's copy.
      'local_number': number,
    };
    await store.saveOperation(queued);
    revision.value++;
    return queued;
  }

  /// The keys of a document that name a customer, supplier or shift, which
  /// may still hold a temporary number from this device.
  static const _localKeys = [
    'customer_id',
    'party_id',
    'supplier_id',
    'offline_shift_id',
    'shift_id',
    'record_shift',
  ];

  static int? _localIdOf(Map record) =>
      SaleData.id(record['local_customer_id'] ?? record['local_shift_id']);

  /// The server's number for each customer added, or shift opened, on this
  /// device and already sent.
  static Future<Map<int, int>> localIds() async {
    final ids = <int, int>{};
    for (final record in await records()) {
      final local = _localIdOf(record);
      final order = record['order'];
      final server = order is Map ? SaleData.id(order['id']) : null;
      if (record['status'] == 'confirmed' &&
          local != null &&
          server != null &&
          server > 0) {
        ids[local] = server;
      }
    }
    return ids;
  }

  /// The temporary number of a customer or shift [payload] names that the
  /// server has not received yet.
  static int? unresolvedLocalId(Object? payload, Map<int, int> ids) {
    if (payload is! Map) return null;
    for (final key in _localKeys) {
      final id = SaleData.id(payload[key]);
      if (id != null && id < 0 && !ids.containsKey(id)) return id;
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _localOperation(
    OfflineStore store,
    int localId,
  ) async {
    for (final record in await store.operations()) {
      if (_localIdOf(record) == localId) return record;
    }
    return null;
  }

  /// [record] with every temporary customer or shift number in its document
  /// replaced by the server's; the same map when there is none.
  static Map<String, dynamic> withLocalIds(
    Map<String, dynamic> record,
    Map<int, int> ids,
  ) {
    Map<String, dynamic>? swap(Object? value) {
      if (value is! Map) return null;
      Map<String, dynamic>? changed;
      for (final key in _localKeys) {
        final id = SaleData.id(value[key]);
        final server = id == null ? null : ids[id];
        if (server != null) {
          (changed ??= Map<String, dynamic>.from(value))[key] = server;
        }
      }
      return changed;
    }

    final payload = swap(record['payload']);
    final shift = SaleData.id(record['offline_shift_id']);
    final serverShift = shift == null ? null : ids[shift];
    if (payload == null && serverShift == null) return record;
    return {
      ...record,
      'payload': payload ?? record['payload'],
      if (record['order'] is Map)
        'order': swap(record['order']) ?? record['order'],
      'offline_shift_id': serverShift ?? record['offline_shift_id'],
    };
  }

  /// Keeps a customer added without internet on this device, to be sent before
  /// the documents made for it. Returns the customer as the screens show it,
  /// with its temporary negative number.
  static Future<Map<String, dynamic>> enqueueCustomer({
    required OfflineStore store,
    required String operationUuid,
    required Map<String, dynamic> payload,
    String status = 'queued',
  }) async {
    final localId = -DateTime.now().microsecondsSinceEpoch;
    final customer = <String, dynamic>{
      'id': localId,
      'name': payload['name'],
      'phone': payload['phone'],
      'type': 'customer',
      'current_balance': 0,
      'offline_pending': true,
    };
    await store.saveOperation({
      'status': status,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'payload': {...payload, 'operation_uuid': operationUuid},
      'order': customer,
      'endpoint': 'customers',
      'result_key': 'customer',
      'requires_shift': false,
      'offline_shift_id': null,
      'local_customer_id': localId,
      'customer_name': payload['name'],
    });
    revision.value++;
    return customer;
  }

  /// Customers added on this device: those still waiting to be sent, and the
  /// server's copy of those sent since the saved list was read.
  static Future<List<Map<String, dynamic>>> addedCustomers() async {
    final added = <Map<String, dynamic>>[];
    for (final record in await records()) {
      if (record['local_customer_id'] == null ||
          record['status'] == 'rejected' ||
          record['order'] is! Map) {
        continue;
      }
      added.add(Map<String, dynamic>.from(record['order'] as Map));
    }
    return added;
  }

  /// Keeps a change that is not a document of its own (see [OfflineAction]).
  static Future<void> enqueueAction({
    required OfflineStore store,
    required String operationUuid,
    required String endpoint,
    required String resultKey,
    required Map<String, dynamic> payload,
    required Map<String, dynamic> order,
    String? customerName,
    String status = 'queued',
  }) async {
    await store.saveOperation({
      'status': status,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'payload': {...payload, 'operation_uuid': operationUuid},
      'order': {...order, 'offline_pending': true},
      'endpoint': endpoint,
      'result_key': resultKey,
      'requires_shift': false,
      'offline_shift_id': null,
      'customer_name': ?customerName,
    });
    revision.value++;
  }

  /// The operations still to be sent, oldest first.
  static Future<List<Map<String, dynamic>>> unsent() async =>
      _oldestFirst((record) => _unsent.contains(record['status']));

  /// The operations a page read from the server at [readAt] does not show yet: those still to
  /// be sent and, for a saved copy, those sent after it was saved. [readAt] is null for an
  /// answer that has just come from the server.
  static Future<List<Map<String, dynamic>>> missingFrom(
    DateTime? readAt,
  ) async => _oldestFirst((record) {
    if (_unsent.contains(record['status'])) return true;
    final made = DateTime.tryParse('${record['created_at']}');
    return record['status'] == 'confirmed' &&
        readAt != null &&
        made != null &&
        made.isAfter(readAt);
  });

  static Future<List<Map<String, dynamic>>> _oldestFirst(
    bool Function(Map<String, dynamic> record) test,
  ) async =>
      (await records()).where(test).toList()
        ..sort((a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'));

  static const _shiftEndpoints = {'shifts/open', 'shifts/close'};

  static Future<Map<String, dynamic>?> _serverOpenShift(Object? payload) async {
    final branch = payload is Map ? payload['branch_id'] : null;
    try {
      final response = await ApiClient.get(
        Uri.parse('${ApiConfig.baseUrl}/shifts/active?branch_id=$branch'),
      );
      if (response.statusCode != 200) return null;
      final shift = jsonDecode(response.body)['active_shift'];
      return shift is Map ? Map<String, dynamic>.from(shift) : null;
    } catch (_) {
      return null;
    }
  }

  static const _unsent = {'queued', 'sending', 'uncertain'};

  /// Keeps a shift opened without internet; returns it as the screens show it,
  /// with a temporary negative number its sales carry until it is sent.
  static Future<Map<String, dynamic>> enqueueShiftOpen({
    required OfflineStore store,
    required String operationUuid,
    required Map<String, dynamic> payload,
    String status = 'queued',
  }) async {
    final localId = -DateTime.now().microsecondsSinceEpoch;
    final now = DateTime.now().toUtc().toIso8601String();
    final shift = <String, dynamic>{
      'id': localId,
      'branch_id': payload['branch_id'],
      'opening_cash': payload['opening_cash'],
      'notes': payload['notes'],
      'status': 'open',
      'opened_at': now,
      'offline_pending': true,
    };
    await store.saveOperation({
      'status': status,
      'created_at': now,
      'payload': {...payload, 'operation_uuid': operationUuid},
      'order': shift,
      'endpoint': 'shifts/open',
      'result_key': 'shift',
      'requires_shift': false,
      'offline_shift_id': null,
      'local_shift_id': localId,
    });
    revision.value++;
    return shift;
  }

  /// Keeps a shift's close; it is sent after every document made in it.
  static Future<void> enqueueShiftClose({
    required OfflineStore store,
    required String operationUuid,
    required Map<String, dynamic> payload,
    String status = 'queued',
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await store.saveOperation({
      'status': status,
      'created_at': now,
      'payload': {...payload, 'operation_uuid': operationUuid},
      'order': {
        'id': payload['shift_id'],
        'status': 'closed',
        'closed_at': now,
        'actual_cash': payload['actual_cash'],
        'offline_pending': true,
      },
      'endpoint': 'shifts/close',
      'result_key': 'shift',
      'requires_shift': false,
      'offline_shift_id': null,
    });
    revision.value++;
  }

  /// Whether a shift opened or closed on this device is still to be sent.
  static Future<bool> hasUnsentShift() async => (await records()).any(
    (record) =>
        _shiftEndpoints.contains(record['endpoint']) &&
        _unsent.contains(record['status']),
  );

  /// Whether documents made in [shiftId] are still to be sent.
  static Future<bool> hasUnsentIn(Object? shiftId) async {
    final id = SaleData.id(shiftId);
    return (await records()).any(
      (record) =>
          _unsent.contains(record['status']) &&
          record['endpoint'] != 'shifts/close' &&
          (SaleData.id(record['offline_shift_id']) == id ||
              _localIdOf(record) == id),
    );
  }

  /// The branch's shift as this device last opened or closed it, when that is
  /// newer than what the server said ([serverAt], null for a fresh answer):
  /// `(known: true, shift: null)` after a close. `known` is false otherwise.
  static Future<({bool known, Map<String, dynamic>? shift})> localShift(
    int branchId, {
    DateTime? serverAt,
    bool fresh = false,
  }) async {
    Map<String, dynamic>? latest;
    for (final record in await records()) {
      if (!_shiftEndpoints.contains(record['endpoint']) ||
          const {'rejected', 'verified_saved'}.contains(record['status']) ||
          SaleData.id((record['payload'] as Map?)?['branch_id']) != branchId) {
        continue;
      }
      if (latest == null ||
          '${record['created_at']}'.compareTo('${latest['created_at']}') > 0) {
        latest = record;
      }
    }
    if (latest == null) return (known: false, shift: null);
    final unsent = _unsent.contains(latest['status']);
    final made = DateTime.tryParse('${latest['created_at']}');
    final newer =
        !fresh &&
        (serverAt == null || (made != null && made.isAfter(serverAt)));
    if (!unsent && !newer) return (known: false, shift: null);
    if (latest['endpoint'] == 'shifts/close') return (known: true, shift: null);
    final shift = latest['order'];
    return (
      known: true,
      shift: shift is Map ? Map<String, dynamic>.from(shift) : null,
    );
  }
}
