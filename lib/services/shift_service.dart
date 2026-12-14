import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'operation_id.dart';
import 'sync_service.dart';

/// Opens and closes the cashier's shift. Without internet both are kept on
/// this device and sent in order with the documents made in between.
class ShiftService {
  bool lastFetchOffline = false;
  bool supportsOfflineSales = false;
  static String get baseUrl => ApiConfig.baseUrl;

  Future<Map<String, dynamic>?> fetchActiveShift(
    int branchId, {
    bool preferCache = false,
  }) async {
    Map<String, dynamic>? shift;
    Object? failure;
    var serverAt = DateTime.now().toUtc();
    try {
      final response = await ApiClient.get(
        Uri.parse('$baseUrl/shifts/active?branch_id=$branchId'),
        cacheForOffline: true,
        preferCache: preferCache,
      );
      final data = ApiException.decode(response);
      lastFetchOffline = response.headers['x-wasla-offline'] == 'true';
      supportsOfflineSales = data['offline_contract_version'] == 1;
      if (!data.containsKey('active_shift')) {
        throw const ApiException('تعذر التحقق من حالة الوردية.');
      }
      final active = data['active_shift'];
      shift = active == null ? null : Map<String, dynamic>.from(active);
      if (lastFetchOffline) {
        serverAt =
            DateTime.tryParse(ApiClient.cachedAt.value ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      }
    } on http.ClientException catch (error) {
      // No saved copy yet: a shift opened on this device still counts.
      failure = error;
      lastFetchOffline = true;
      serverAt = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    } on TimeoutException catch (error) {
      failure = error;
      lastFetchOffline = true;
      serverAt = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    // What this device opened or closed and the server has not seen yet, or
    // has seen since the saved copy was read, wins.
    final local = await SyncService.localShift(
      branchId,
      serverAt: serverAt,
      fresh: !lastFetchOffline,
    );
    if (local.known) {
      supportsOfflineSales = supportsOfflineSales || failure != null;
      return local.shift;
    }
    if (failure != null) throw failure;
    return shift;
  }

  Future<Map<String, dynamic>> openShift({
    required int branchId,
    required double openingCash,
    String? notes,
  }) async {
    final payload = <String, dynamic>{
      'branch_id': branchId,
      'opening_cash': openingCash,
      'notes': notes,
    };
    final uuid = OperationId.create();
    Future<Map<String, dynamic>> keep(String status) async {
      final shift = await SyncService.enqueueShiftOpen(
        store: ApiClient.offlineStore!,
        operationUuid: uuid,
        payload: payload,
        status: status,
      );
      return {
        'success': true,
        'queued': true,
        'shift': shift,
        'message':
            'فُتحت الوردية على الجهاز دون إنترنت، وستُرحّل قبل فواتيرها.',
      };
    }

    final canKeep =
        ApiClient.offlineStore != null && !ApiClient.sessionExpired.value;
    // A close still waiting to be sent goes first, so this open follows it.
    if (ApiClient.offline.value || await SyncService.hasUnsentShift()) {
      if (canKeep) {
        final result = await keep('queued');
        if (!ApiClient.offline.value) {
          unawaited(Future(SyncService.synchronizeAutomatically));
        }
        return result;
      }
      return {
        'success': false,
        'message': 'فتح وردية دون إنترنت يحتاج حساباً محفوظاً على الجهاز.',
      };
    }
    try {
      final response = await ApiClient.post(
        Uri.parse('$baseUrl/shifts/open'),
        body: {...payload, 'operation_uuid': uuid},
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 201) {
        await ApiClient.offlineStore?.forget(
          Uri.parse('$baseUrl/shifts/active?branch_id=$branchId'),
        );
        return {
          'success': true,
          'shift': data['shift'],
          'message': data['message'],
        };
      }
      return {
        'success': false,
        'message': data['message'] ?? 'فشل فتح الوردية',
      };
    } on http.ClientException {
      // It may have reached the server: the sync asks before sending it again.
      if (canKeep) return keep('uncertain');
      return {'success': false, 'message': 'تعذر الوصول إلى الخادم.'};
    } on TimeoutException {
      if (canKeep) return keep('uncertain');
      return {'success': false, 'message': 'لم يرد الخادم في الوقت المحدد.'};
    } catch (e) {
      return {'success': false, 'message': 'خطأ في الاتصال: $e'};
    }
  }

  Future<Map<String, dynamic>> closeShift({
    required int shiftId,
    required double actualCash,
    double? expectedCash,
    String? notes,
    int? branchId,
  }) async {
    final branch = branchId ?? SaleData.id(ApiClient.user?['branch_id']);
    final uuid = OperationId.create();
    final payload = <String, dynamic>{
      'branch_id': branch,
      'shift_id': shiftId,
      'actual_cash': actualCash,
      'notes': notes,
    };
    Future<Map<String, dynamic>> keep(String status) async {
      // The server works out the expected cash once the shift's documents reach it.
      await SyncService.enqueueShiftClose(
        store: ApiClient.offlineStore!,
        operationUuid: uuid,
        payload: payload,
        status: status,
      );
      return {
        'success': true,
        'queued': true,
        'message': 'أُغلقت الوردية على الجهاز دون إنترنت؛ تُرحّل بعد فواتيرها ويحسب الخادم النقدية المتوقعة والفرق.',
      };
    }

    final canKeep =
        ApiClient.offlineStore != null &&
        branch != null &&
        !ApiClient.sessionExpired.value;
    try {
      // Without internet, for a shift opened on this device, or while its
      // documents wait to be sent, the close is kept and sent after them.
      if (ApiClient.offline.value ||
          shiftId < 0 ||
          await SyncService.hasUnsentIn(shiftId) ||
          await SyncService.hasUnsentShift()) {
        if (!canKeep) {
          return {
            'success': false,
            'message':
                'إغلاق الوردية دون إنترنت يحتاج حساباً محفوظاً على الجهاز.',
          };
        }
        final result = await keep('queued');
        if (!ApiClient.offline.value) {
          unawaited(Future(SyncService.synchronizeAutomatically));
        }
        return result;
      }
      final response = await ApiClient.post(
        Uri.parse('$baseUrl/shifts/close'),
        body: {
          ...payload,
          'expected_cash': ?expectedCash,
          // Lets the sync ask the server about it if the answer is lost.
          if (branch != null) 'operation_uuid': uuid,
        },
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        await ApiClient.offlineStore?.forget(
          Uri.parse('$baseUrl/shifts/active?branch_id=$branch'),
        );
        return {
          'success': true,
          'shift': data['shift'],
          'message': data['message'],
        };
      } else {
        return {
          'success': false,
          'message': data['message'] ?? 'فشل إغلاق الوردية',
        };
      }
    } on http.ClientException {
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
