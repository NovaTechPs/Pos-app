import 'dart:convert';

import 'api_config.dart';

import 'api_client.dart';
import 'offline_action.dart';
import 'saved_copy.dart';
import 'sync_service.dart';

class EmployeeService {
  static String get baseUrl => ApiConfig.baseUrl;

  static const _clock = 'employee/attendance/clock';

  static String _two(int part) => part.toString().padLeft(2, '0');
  static String _day(DateTime at) =>
      '${at.year}-${_two(at.month)}-${_two(at.day)}';

  /// The employee and today's attendance, with what was recorded on this device and not sent.
  Future<Map<String, dynamic>> fetchProfile() async {
    final profile = await SavedCopy.read(
      Uri.parse('$baseUrl/employee/profile'),
    );
    final savedAt = SavedCopy.savedAt(profile);
    final today = _day(DateTime.now());
    var attendance = profile['today_attendance'] as Map?;
    // «Today» in a copy saved on an earlier day is not today.
    if (savedAt != null && _day(savedAt) != today) attendance = null;
    for (final record in await SyncService.missingFrom(savedAt)) {
      if (record['endpoint'] != _clock) continue;
      final made = DateTime.tryParse('${record['created_at']}')?.toLocal();
      final kept = record['order'];
      if (made == null || _day(made) != today || kept is! Map) continue;
      attendance = record['status'] == 'confirmed'
          ? kept
          : {...?attendance, ...kept};
    }
    return {
      ...profile,
      'today_attendance': attendance == null
          ? null
          : Map<String, dynamic>.from(attendance),
    };
  }

  Future<Map<String, dynamic>> clock({required String type}) async {
    final now = DateTime.now();
    final kept = {
      type: '${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}',
    };
    try {
      final data = await OfflineAction.send(
        endpoint: _clock,
        resultKey: 'attendance',
        payload: {'type': type},
        order: kept,
        // A departure never overtakes the arrival before it.
        after: (record) => record['endpoint'] == _clock,
      );
      return {
        'success': true,
        'message': data == null
            ? 'سُجّلت الحركة بوقتها على هذا الجهاز وستُرسل عند عودة الاتصال.'
            : data['message'] ?? 'تم تسجيل الحركة',
        'attendance': data == null ? kept : data['attendance'],
        'queued': data == null,
      };
    } catch (error) {
      return {'success': false, 'message': '$error'};
    }
  }

  Future<Map<String, dynamic>> scanAttendance({
    required String employeeCode,
  }) async {
    try {
      final response = await ApiClient.post(
        Uri.parse('$baseUrl/employee/attendance/scan'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'employee_code': employeeCode}),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        return {
          'success': true,
          'type': data['type'],
          'employee': data['employee'],
          'attendance': data['attendance'],
          'message': data['message'],
        };
      } else {
        return {
          'success': false,
          'message': data['message'] ?? 'فشل تسجيل الحضور',
        };
      }
    } catch (e) {
      return {'success': false, 'message': 'خطأ في الاتصال: $e'};
    }
  }

  /// Pay, advances and leaves, with the requests made on this device and not sent yet.
  Future<Map<String, dynamic>> fetchFinances() async {
    final finances = await SavedCopy.read(
      Uri.parse('$baseUrl/employee/finances'),
    );
    final missing = await SyncService.missingFrom(SavedCopy.savedAt(finances));
    List<Object?> withRequests(String name) {
      final rows = [...?finances[name] as List?];
      for (final record in missing) {
        final request = record['order'];
        if (record['endpoint'] == 'employee/$name' && request is Map) {
          rows.insert(0, request);
        }
      }
      return rows;
    }

    return {
      ...finances,
      'advances': withRequests('advances'),
      'leaves': withRequests('leaves'),
    };
  }

  Future<Map<String, dynamic>> submitRequest(
    String endpoint,
    Map<String, dynamic> payload,
  ) async {
    try {
      final data = await OfflineAction.send(
        endpoint: 'employee/$endpoint',
        resultKey: endpoint == 'leaves' ? 'leave' : 'advance',
        payload: payload,
        order: {...payload, 'status': 'بانتظار الترحيل'},
      );
      return {
        'success': true,
        'message': data == null
            ? 'حُفظ الطلب على هذا الجهاز وسيُرسل عند عودة الاتصال.'
            : data['message'] ?? 'تم إرسال الطلب',
      };
    } catch (error) {
      return {'success': false, 'message': '$error'};
    }
  }
}
