import '../models/sale_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'management_service.dart';
import 'offline_action.dart';
import 'operation_id.dart';
import 'saved_copy.dart';
import 'stock_service.dart';
import 'sync_service.dart';

/// The deleted invoices, payroll and employee tasks pages. All open from their last copy
/// without internet. Tasks carried out or added, and bonuses and deductions, are then kept on
/// this device and sent, once, when it returns; whatever moves money or stock needs the server.
class OfficeService {
  const OfficeService();

  static const _tasks = 'employee-tasks';
  static const _adjustments = 'payroll/adjustments';

  static Uri _uri(String path, [Map<String, String> query = const {}]) {
    final uri = Uri.parse('${ApiConfig.baseUrl}/$path');
    return query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  /// Names one save, so the server applies it once however often it is retried. Made when its
  /// dialog opens, not when it is sent.
  static Map<String, dynamic> once() {
    final branch = SaleData.id(ApiClient.user?['branch_id']);
    return branch == null
        ? const {}
        : {'branch_id': branch, 'operation_uuid': OperationId.create()};
  }

  static Future<Map<String, dynamic>> _post(
    String path, [
    Map<String, dynamic> body = const {},
  ]) => ManagementService.change(() => ApiClient.post(_uri(path), body: body));

  static Future<Map<String, dynamic>> _put(
    String path,
    Map<String, dynamic> body,
  ) => ManagementService.change(() => ApiClient.put(_uri(path), body: body));

  static Future<Map<String, dynamic>> _delete(String path) =>
      ManagementService.change(() => ApiClient.delete(_uri(path)));

  // Deleted invoices -------------------------------------------------------

  Future<Map<String, dynamic>> deletedInvoices([
    Map<String, String> filters = const {},
  ]) => StockService.read(_uri('deleted-invoices', filters));

  Future<Map<String, dynamic>> deletedInvoice(String kind, int id) async =>
      Map<String, dynamic>.from(
        (await StockService.read(_uri('deleted-invoices/$kind/$id')))['invoice']
            as Map,
      );

  /// Saves the deleted invoice again: under its number, or as a new [copy].
  Future<Map<String, dynamic>> bringBack(
    String kind,
    int id,
    Map<String, dynamic> values, {
    required bool copy,
  }) => _post('deleted-invoices/$kind/$id', {
    ...values,
    'mode': copy ? 'copy' : 'restore',
  });

  // Payroll ----------------------------------------------------------------

  Future<Map<String, dynamic>> payrollEmployees() =>
      StockService.read(_uri('payroll/employees'));

  Future<Map<String, dynamic>> ledger(int employeeId, String month) =>
      StockService.read(
        _uri('payroll/ledger', {'employee_id': '$employeeId', 'month': month}),
      );

  Future<Map<String, dynamic>> periods() =>
      StockService.read(_uri('payroll/periods'));

  Future<Map<String, dynamic>> period(int id) =>
      StockService.read(_uri('payroll/periods/$id'));

  Future<Map<String, dynamic>> addPeriod(Map<String, dynamic> values) =>
      _post('payroll/periods', values);

  Future<Map<String, dynamic>> calculate(int period) =>
      _post('payroll/periods/$period/calculate');

  /// [net] is the total the manager saw: the server refuses if it has changed since.
  Future<Map<String, dynamic>> approve(int period, {required double net}) =>
      _post('payroll/periods/$period/approve', {'net': net});

  Future<Map<String, dynamic>> paySalary(
    int period,
    Map<String, dynamic> values,
  ) => _post('payroll/periods/$period/payments', values);

  /// Bonuses and deductions, the ones waiting on this device first.
  Future<Map<String, dynamic>> adjustments() async {
    final data = await StockService.read(_uri(_adjustments));
    return {
      ...data,
      'adjustments': [
        for (final record in (await SyncService.missingFrom(
          SavedCopy.savedAt(data),
        )).reversed)
          if (record['endpoint'] == _adjustments) record['order'],
        ...data['adjustments'] as List,
      ],
    };
  }

  /// Saves a bonus or a deduction; null when it was kept on this device.
  Future<Map<String, dynamic>?> addAdjustment(
    Map<String, dynamic> values, {
    required String employeeName,
  }) => OfflineAction.send(
    endpoint: _adjustments,
    resultKey: 'adjustment',
    payload: values,
    order: {...values, 'employee_name': employeeName},
    customerName: employeeName,
  );

  Future<void> deleteAdjustment(String kind, int id) =>
      _delete('$_adjustments/$kind/$id');

  /// Requests of [type] «leave» or «departure».
  Future<Map<String, dynamic>> requests(String type, int page) =>
      StockService.read(
        _uri('payroll/requests/$type', {'per_page': '50', 'page': '$page'}),
      );

  Future<Map<String, dynamic>> addRequest(
    String type,
    Map<String, dynamic> values,
  ) => _post('payroll/requests/$type', values);

  Future<Map<String, dynamic>> review(
    String type,
    int id, {
    required bool approve,
  }) => _post('payroll/requests/$type/$id', {'approve': approve});

  Future<Map<String, dynamic>> casualJobs() =>
      StockService.read(_uri('payroll/casual-jobs'));

  Future<Map<String, dynamic>> addCasualJob(Map<String, dynamic> values) =>
      _post('payroll/casual-jobs', values);

  Future<void> deleteCasualJob(int id) => _delete('payroll/casual-jobs/$id');

  // Employee tasks ---------------------------------------------------------

  /// A page of tasks with what was done on this device and has not been sent yet.
  Future<Map<String, dynamic>> tasks(
    int page, {
    Map<String, String> filters = const {},
  }) async {
    final data = await StockService.read(
      _uri(_tasks, {'per_page': '50', 'page': '$page', ...filters}),
    );
    final list = Map<String, dynamic>.from(data['tasks'] as Map);
    final rows = [
      for (final row in (list['data'] as List).whereType<Map>())
        Map<String, dynamic>.from(row),
    ];
    for (final record in await SyncService.missingFrom(
      SavedCopy.savedAt(data),
    )) {
      final path = '${record['endpoint']}'.split('/');
      if (path.first != _tasks) continue;
      final payload = record['payload'] as Map;
      if (path.length == 1) {
        if (page == 1) {
          rows.insert(0, Map<String, dynamic>.from(record['order'] as Map));
        }
        continue;
      }
      final row = rows
          .where((row) => SaleData.id(row['id']) == int.tryParse(path[1]))
          .firstOrNull;
      if (row == null) continue;
      row['waiting'] = record['status'] != 'confirmed';
      if (path[2] == 'status') {
        row['status'] = payload['status'];
        continue;
      }
      row['steps'] = [
        for (final step in (row['steps'] as List).whereType<Map>())
          SaleData.id(step['id']) == int.tryParse(path[3])
              ? {...step, 'done': payload['done']}
              : step,
      ];
      if (payload['done'] == true && row['status'] == 'pending') {
        row['status'] = 'in_progress';
      }
    }
    return {
      ...data,
      'tasks': {...list, 'data': rows},
    };
  }

  /// Saves a new task; null when it was kept on this device.
  Future<Map<String, dynamic>?> addTask(
    Map<String, dynamic> values, {
    required String employeeName,
  }) => OfflineAction.send(
    endpoint: _tasks,
    resultKey: 'task',
    payload: values,
    order: {
      ...values,
      'employee_name': employeeName,
      'status': 'pending',
      'steps': [
        for (final step in values['steps'] as List)
          {'title': step, 'done': false},
      ],
    },
    customerName: employeeName,
  );

  Future<void> updateTask(int id, Map<String, dynamic> values) =>
      _put('$_tasks/$id', values);

  Future<void> deleteTask(int id) => _delete('$_tasks/$id');

  /// Moves [task] to [status]; null when that was kept on this device.
  Future<Map<String, dynamic>?> setTaskStatus(Map task, String status) =>
      _carryOut(task, 'status', {'status': status});

  Future<Map<String, dynamic>?> setTaskStep(Map task, int step, bool done) =>
      _carryOut(task, 'steps/$step', {'done': done});

  /// Changes of one task are sent in the order they were made: it is finished after its steps.
  static Future<Map<String, dynamic>?> _carryOut(
    Map task,
    String change,
    Map<String, dynamic> payload,
  ) {
    final path = '$_tasks/${SaleData.id(task['id'])}/';
    return OfflineAction.send(
      endpoint: '$path$change',
      resultKey: 'task',
      payload: payload,
      order: {'title': task['title']},
      customerName: '${task['title'] ?? ''}',
      after: (record) => '${record['endpoint']}'.startsWith(path),
    );
  }

  Future<Map<String, dynamic>> recurringTasks() =>
      StockService.read(_uri('$_tasks/recurring'));

  Future<void> saveRecurring(Map<String, dynamic> values, {int? id}) =>
      id == null
      ? _post('$_tasks/recurring', values)
      : _put('$_tasks/recurring/$id', values);

  Future<void> activateRecurring(int id, bool active) =>
      _post('$_tasks/recurring/$id/active', {'active': active});

  Future<void> deleteRecurring(int id) => _delete('$_tasks/recurring/$id');

  /// Every page as it opens, for [ManagementService.keepForOffline].
  List<Future<Object?> Function()> firstPages() => [
    deletedInvoices,
    payrollEmployees,
    periods,
    adjustments,
    casualJobs,
    () => requests('leave', 1),
    () => requests('departure', 1),
    () => tasks(1),
    recurringTasks,
  ];
}
