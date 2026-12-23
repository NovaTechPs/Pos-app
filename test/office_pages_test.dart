import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/deleted_invoices_screen.dart';
import 'package:waslapos_app/screens/employee_tasks_screen.dart';
import 'package:waslapos_app/screens/payroll_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/office_service.dart';
import 'package:waslapos_app/services/sync_service.dart';

/// Deleted invoices, payroll and employee tasks, with and without internet.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  const service = OfficeService();
  var online = true;
  late List<(String, String, Map<String, dynamic>)> sent;
  late Map<String, Object> pages;

  /// Paths whose next change reaches the server while its answer is lost.
  late Set<String> lost;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Map<String, Object> task({bool manages = false}) => {
    'can_manage': manages,
    'summary': {'open': 1, 'overdue': 0, 'today': 1, 'completed_week': 2},
    'employees': manages
        ? [
            {'id': 4, 'name': 'سامي علي'},
          ]
        : [],
    'tasks': {
      'data': [
        {
          'id': 6,
          'employee_id': 4,
          'employee_name': 'سامي علي',
          'title': 'ترتيب المخزن',
          'priority': 'high',
          'status': 'pending',
          'due_date': '2099-01-01',
          'recurring': false,
          'steps': [
            {'id': 61, 'title': 'الرفوف', 'done': false},
            {'id': 62, 'title': 'الأرض', 'done': false},
          ],
        },
      ],
      'last_page': 1,
    },
  };

  Map<String, Object> period(String status) => {
    'period': {
      'id': 8,
      'title': 'تشرين الثاني',
      'start_date': '2026-11-01',
      'end_date': '2026-11-30',
      'status': status,
      'employees': 1,
      'net': 150,
      'paid': 0,
    },
    'payrolls': [
      {
        'id': 80,
        'employee_id': 4,
        'employee_name': 'سامي علي',
        'basic_salary': 0,
        'allowances': 200,
        'deductions': 50,
        'advance': 0,
        'net': 150,
        'paid': 0,
        'remaining': 150,
        'payment_status': 'unpaid',
        'items': [
          {'type': 'allowance', 'title': 'جرد ممتاز', 'amount': 200},
        ],
      },
    ],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    online = true;
    sent = [];
    lost = {};
    pages = {
      'deleted-invoices': {
        'kinds': {'sale': 'فاتورة مبيعات', 'pos_return': 'مرتجع نقطة بيع'},
        'invoices': [
          for (final kind in ['sale', 'pos_return'])
            {
              'kind': kind,
              'id': 5,
              'number': kind == 'sale' ? 'S-5' : 'R-5',
              'party': 'زبون السوق',
              'branch': 'الرئيسي',
              'date': '2026-12-01',
              'total': 32,
              'deleted_at': '2026-12-02 10:00',
            },
        ],
      },
      for (final kind in ['sale', 'pos_return'])
        'deleted-invoices/$kind/5': {
          'invoice': {
            'kind': kind,
            'id': 5,
            'party': 'زبون السوق',
            'date': '2026-12-01',
            'total': 32,
            'lines': [
              {
                'product_id': 7,
                'name': 'سكر',
                'quantity': 4,
                'bonus': 1,
                'price': 8,
                'total': 32,
              },
            ],
          },
        },
      'payroll/employees': {
        'employees': [
          {'id': 4, 'name': 'سامي علي'},
        ],
      },
      'payroll/periods': {
        'can': {'create': true, 'edit': true, 'pay': true},
        'periods': [period('processing')['period']],
      },
      'payroll/periods/8': period('processing'),
      'payroll/ledger': {
        'ledger': {
          'employee_name': 'سامي علي',
          'net_due': 150,
          'remaining': 137.5,
          'history': [
            {'id': 1, 'amount': 12.5, 'date': '2026-12-02', 'method': 'cash'},
          ],
        },
      },
      'payroll/adjustments': {
        'categories': {'damage': 'كسر أو إتلاف', 'other': 'خصم آخر'},
        'adjustments': [],
      },
      'payroll/requests/leave': {
        'requests': {
          'data': [
            {
              'id': 9,
              'employee_name': 'منى يوسف',
              'status': 'pending',
              'type': 'annual',
              'start_date': '2026-12-10',
              'end_date': '2026-12-11',
              'days': 2,
            },
          ],
          'last_page': 1,
        },
      },
      'payroll/requests/departure': {
        'requests': {'data': [], 'last_page': 1},
      },
      'payroll/casual-jobs': {'jobs': [], 'month_total': 0},
      'employee-tasks': task(),
      'employee-tasks/recurring': {'recurring': []},
    };
    ApiClient.client = MockClient((request) async {
      if (!online) throw http.ClientException('Failed host lookup');
      final path = request.url.path.split('/api/').last;
      if (path.startsWith('sale-operations/')) return json({}, 404);
      if (request.method == 'GET') {
        return json(pages[path] ?? {'theme': 'x'});
      }
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      sent.add((request.method, path, body));
      if (lost.remove(path)) throw http.ClientException('Connection reset');
      final saved = {...body, 'id': 77};
      return json({
        'message': 'تم على الخادم',
        'task': saved,
        'adjustment': saved,
      });
    });
  });
  tearDown(() {
    ApiClient.workOffline.value = false;
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  void goOffline() {
    online = false;
    ApiClient.offline.value = true;
  }

  Future<void> synchronize(WidgetTester tester) => tester.runAsync(() async {
    online = true;
    await SyncService.synchronize();
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    final input = find.byKey(Key('field-$field'));
    await tester.ensureVisible(input);
    await tester.enterText(input, text);
  }

  Future<void> choose(WidgetTester tester, String field, String text) async {
    await tap(tester, find.byKey(Key('field-$field')));
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  final save = find.byKey(const Key('record-save'));

  group('deleted invoices', () {
    testWidgets('one is restored once, even when the answer was lost', (
      tester,
    ) async {
      lost = {'deleted-invoices/sale/5'};
      await open(tester, const DeletedInvoicesScreen());
      await tap(tester, find.text('فاتورة مبيعات S-5'));
      expect(find.text('4 × 8.00 · بونص 1'), findsOneWidget);
      await tap(tester, find.byKey(const Key('deleted-restore')));
      await type(tester, 'paid', '12');
      await tap(tester, save);
      expect(find.textContaining('قبل وصول تأكيد الخادم'), findsOneWidget);
      await tap(tester, save);
      expect(find.text('تم على الخادم'), findsOneWidget);
      expect(find.byKey(const Key('deleted-restore')), findsNothing);
      expect(sent, hasLength(2));
      final body = sent.last.$3;
      // The same operation: the server answers it again instead of saving twice.
      expect(body, sent.first.$3);
      expect(body['operation_uuid'], isNotNull);
      expect(
        (body['mode'], body['date'], body['paid'], body['branch_id']),
        ('restore', '2026-12-01', 12, 3),
      );
    });

    testWidgets('a POS return comes back as it was', (tester) async {
      await open(tester, const DeletedInvoicesScreen());
      await tap(tester, find.text('مرتجع نقطة بيع R-5'));
      expect(find.text('نسخة جديدة'), findsNothing);
      await tap(tester, find.byKey(const Key('deleted-restore')));
      expect(find.byKey(const Key('field-paid')), findsNothing);
      await tap(tester, save);
      expect(sent.single.$3.keys, {'mode', 'branch_id', 'operation_uuid'});
    });

    testWidgets('are only shown offline', (tester) async {
      await tester.runAsync(() async {
        await service.deletedInvoices();
        await service.deletedInvoice('sale', 5);
      });
      ApiClient.workOffline.value = true;
      goOffline();
      await open(tester, const DeletedInvoicesScreen());
      await tap(tester, find.text('فاتورة مبيعات S-5'));
      await tap(tester, find.text('نسخة جديدة'));
      await tap(tester, save);
      expect(find.textContaining('يحتاج الاتصال بالخادم'), findsOneWidget);
      expect(sent, isEmpty);
      expect(await tester.runAsync(SyncService.unsent), isEmpty);
    });
  });

  group('tasks', () {
    testWidgets('an employee finishes one offline; it is sent in order', (
      tester,
    ) async {
      await open(tester, const EmployeeTasksScreen());
      expect(find.byKey(const Key('task-add')), findsNothing);
      goOffline();
      FilledButton finish() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'إنهاء'),
      );
      expect(finish().onPressed, isNull);
      await tap(tester, find.text('الرفوف'));
      expect(find.textContaining('قيد التنفيذ'), findsOneWidget);
      expect(finish().onPressed, isNull);
      await tap(tester, find.text('الأرض'));
      await tap(tester, find.text('إنهاء'));
      expect(find.textContaining('منجزة'), findsWidgets);
      expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
      await synchronize(tester);
      expect(
        [for (final call in sent) call.$2],
        [
          'employee-tasks/6/steps/61',
          'employee-tasks/6/steps/62',
          'employee-tasks/6/status',
        ],
      );
      expect(sent.first.$3['done'], true);
      expect(sent.last.$3['status'], 'completed');
      expect(sent.last.$3['offline_sold_at'], isNotNull);
    });

    testWidgets('a manager gives one offline', (tester) async {
      pages['employee-tasks'] = task(manages: true);
      await open(tester, const EmployeeTasksScreen());
      goOffline();
      await tap(tester, find.byKey(const Key('task-add')));
      await tap(tester, find.text('مهمة جديدة'));
      await choose(tester, 'employee_id', 'سامي علي');
      await type(tester, 'title', 'عد الصندوق');
      await type(tester, 'steps', 'الورق\n\n النقد ');
      await tap(tester, save);
      expect(find.text('عد الصندوق'), findsOneWidget);
      expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
      await synchronize(tester);
      final (_, path, body) = sent.single;
      expect(path, 'employee-tasks');
      expect((body['employee_id'], body['title']), (4, 'عد الصندوق'));
      expect(body['steps'], ['الورق', 'النقد']);
    });

    testWidgets('a weekly task asks for its days', (tester) async {
      pages['employee-tasks'] = task(manages: true);
      await open(tester, const EmployeeTasksScreen());
      await tap(tester, find.byKey(const Key('task-add')));
      await tap(tester, find.text('مهمة متكررة'));
      await choose(tester, 'employee_id', 'سامي علي');
      await type(tester, 'title', 'فتح المحل');
      expect(find.text('الخميس'), findsNothing);
      await choose(tester, 'frequency', 'أسبوعياً');
      await tap(tester, find.text('الخميس'));
      await tap(tester, find.text('السبت'));
      await tap(tester, save);
      final (method, path, body) = sent.single;
      expect((method, path), ('POST', 'employee-tasks/recurring'));
      expect(body['weekdays'], ['sat', 'thu']);
      expect(body['operation_uuid'], isNotNull);
    });
  });

  group('payroll', () {
    testWidgets('a reviewed period is approved with its total, then paid', (
      tester,
    ) async {
      await open(tester, const PayrollScreen());
      await tap(tester, find.text('تشرين الثاني'));
      await tap(tester, find.text('سامي علي'));
      expect(find.text('• جرد ممتاز'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'دفع'), findsNothing);
      await tap(tester, find.byKey(const Key('payroll-approve')));
      pages['payroll/periods/8'] = period('approved');
      await tap(tester, save);
      expect(sent.single.$2, 'payroll/periods/8/approve');
      expect(sent.single.$3['net'], 150);
      expect(find.byKey(const Key('payroll-approve')), findsNothing);
      await tap(tester, find.widgetWithText(FilledButton, 'دفع'));
      await type(tester, 'amount', '100');
      await tap(tester, save);
      final body = sent.last.$3;
      expect(sent.last.$2, 'payroll/periods/8/payments');
      expect((body['employee_id'], body['amount']), (4, 100));
      expect(body['operation_uuid'], isNotNull);
    });

    testWidgets('a deduction made offline is listed, then sent once', (
      tester,
    ) async {
      await tester.runAsync(service.payrollEmployees);
      await open(tester, const PayrollScreen());
      await tap(tester, find.text('المكافآت والخصومات'));
      goOffline();
      await tap(tester, find.text('مكافأة أو خصم'));
      expect(find.text('سبب الخصم'), findsNothing);
      await choose(tester, 'kind', 'خصم');
      await choose(tester, 'employee_id', 'سامي علي');
      await choose(tester, 'category', 'كسر أو إتلاف');
      await type(tester, 'amount', '50');
      await type(tester, 'reason', 'كسر رف');
      await tap(tester, save);
      expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
      expect(find.text('−50.00'), findsOneWidget);
      await synchronize(tester);
      final (_, path, body) = sent.single;
      expect(path, 'payroll/adjustments');
      expect(
        (body['kind'], body['category'], body['amount']),
        ('deduction', 'damage', 50),
      );
    });

    testWidgets('an account, a request and a departure', (tester) async {
      await open(tester, const PayrollScreen());
      await tap(tester, find.text('حساب موظف'));
      await tap(tester, find.byKey(const Key('ledger-employee')));
      await tester.tap(find.text('سامي علي').last);
      await tester.pumpAndSettle();
      expect(find.text('137.50'), findsOneWidget);
      await tap(tester, find.text('الإجازات والمغادرات'));
      await tap(tester, find.widgetWithText(FilledButton, 'اعتماد'));
      await tap(tester, save);
      expect(sent.single.$2, 'payroll/requests/leave/9');
      expect(sent.single.$3['approve'], true);
      await tap(tester, find.text('المغادرات'));
      await tap(tester, find.text('تسجيل مغادرة'));
      await choose(tester, 'employee_id', 'سامي علي');
      await type(tester, 'start_time', '9:30');
      await type(tester, 'end_time', '11');
      await tap(tester, save);
      expect(find.textContaining('نظام 24 ساعة'), findsOneWidget);
      await type(tester, 'end_time', '11:00');
      await tap(tester, save);
      final body = sent.last.$3;
      expect((body['start_time'], body['end_time']), ('09:30', '11:00'));
      expect((body['ends_next_day'], body['is_deductible']), (false, true));
    });

    testWidgets('paying needs the server', (tester) async {
      ApiClient.workOffline.value = true;
      goOffline();
      await expectLater(service.paySalary(8, const {}), throwsException);
      await expectLater(service.approve(8, net: 150), throwsException);
      await expectLater(service.addCasualJob(const {}), throwsException);
      expect(sent, isEmpty);
    });
  });

  testWidgets('the pages fit a phone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    pages['employee-tasks'] = task(manages: true);
    pages['payroll/periods/8'] = period('approved');
    for (final screen in const <Widget>[
      DeletedInvoicesScreen(),
      EmployeeTasksScreen(),
      PayrollScreen(),
      PayrollPeriodScreen(id: 8, can: {'edit': true, 'pay': true}),
    ]) {
      await open(tester, screen);
      expect(tester.takeException(), isNull);
    }
    await open(tester, PayrollScreen(key: UniqueKey()));
    for (final tab in [
      'حساب موظف',
      'المكافآت والخصومات',
      'الإجازات والمغادرات',
      'أعمال مؤقتة',
    ]) {
      await tap(tester, find.text(tab));
      expect(tester.takeException(), isNull);
    }
    await tap(tester, find.text('عمل مؤقت'));
    expect(tester.takeException(), isNull);
  });
}
