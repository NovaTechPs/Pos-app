import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/employees_screen.dart';
import 'package:waslapos_app/screens/parties_screen.dart';
import 'package:waslapos_app/screens/stock_transfers_screen.dart';
import 'package:waslapos_app/screens/vouchers_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/api_config.dart';
import 'package:waslapos_app/services/management_service.dart';
import 'package:waslapos_app/services/saved_copy.dart';
import 'package:waslapos_app/widgets/work_offline_toggle.dart';

/// The web's management pages in the app, and the «أونلاين / أوفلاين» switch.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  late List<http.Request> sent;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  Map<String, Object> paged(List<Object> rows, {int last = 1}) => {
    'data': rows,
    'last_page': last,
  };

  http.Response answer(http.Request request) {
    final page = request.url.queryParameters['page'];
    final path = request.url.path.split('/api/').last;
    if (request.method != 'GET') {
      return json({'message': 'تم'}, request.method == 'POST' ? 201 : 200);
    }
    return switch (path) {
      'customers' || 'suppliers' => json({
        path: [
          {
            'id': 1,
            'name': 'أحمد',
            'type': 'customer',
            'current_balance': '50',
          },
          {
            'id': 2,
            'name': 'شركة',
            'type': 'supplier',
            'current_balance': '-20',
          },
          {'id': 3, 'name': 'مشترك', 'type': 'both', 'current_balance': 0},
        ],
      }),
      'parties/1/statement' => json({
        'party': {'id': 1, 'name': 'أحمد'},
        'current_balance': 50,
        'transactions': [
          {'id': 9, 'date': '2026-12-01', 'type': 'فاتورة بيع', 'amount': 50},
        ],
      }),
      'branches' => json({
        'branches': [
          {'id': 3, 'name': 'الرئيسي'},
          {'id': 4, 'name': 'الثاني'},
        ],
      }),
      'stock/transfers' => json({
        'transfers': [
          {
            'id': 1,
            'transfer_number': 'TRF-1',
            'status': 'pending',
            'from_branch': {'name': 'الرئيسي'},
            'to_branch': {'name': 'الثاني'},
            'items': <Object>[],
          },
        ],
      }),
      'vouchers' => json({
        'vouchers': paged([
          {
            'id': int.parse(page!),
            'type': 'receipt',
            'voucher_number': 'R-$page',
            'amount': '10.00',
          },
        ], last: 2),
      }),
      'employees' => json({'employees': paged([])}),
      'employee/attendance' => json({'attendance': paged([])}),
      'employee/advances/requests' => json({
        'advances': paged([
          {
            'id': 7,
            'status': 'active',
            'amount': '100.00',
            'paid_amount': '40.00',
            'employee': {'first_name': 'سامي', 'last_name': 'علي'},
          },
        ]),
      }),
      _ => json({}),
    };
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    sent = [];
    ApiClient.client = MockClient((request) async {
      sent.add(request);
      return answer(request);
    });
  });
  tearDown(() {
    ApiClient.workOffline.value = false;
    ApiClient.offline.value = false;
    WorkOfflineToggle.switching.value = false;
    ApiClient.client.close();
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  test('going offline keeps the management pages for opening later', () async {
    await WorkOfflineToggle.set(true);
    expect(ApiClient.workOffline.value, isTrue);
    expect(WorkOfflineToggle.switching.value, isFalse);
    const service = ManagementService();
    sent.clear();
    for (final read in [
      service.suppliers,
      service.transfers,
      () => service.vouchers(1),
      () => service.advances(1),
    ]) {
      expect(SavedCopy.savedAt(await read()), isNotNull);
    }
    expect(sent, isEmpty);
  });

  test('going offline downloads the products of both sale screens', () async {
    await WorkOfflineToggle.set(true);
    for (final path in ['pos/products', 'wholesale/products']) {
      expect(
        await ApiClient.offlineStore!.hasCached(
          Uri.parse('${ApiConfig.baseUrl}/$path?branch_id=3'),
        ),
        isTrue,
        reason: path,
      );
    }
  });

  test(
    'a change says it needs the server, and a lost answer says to check',
    () async {
      const service = ManagementService();
      ApiClient.client = MockClient(
        (_) async => throw http.ClientException('reset'),
      );
      await expectLater(
        service.addSupplier({'name': 'س'}),
        throwsA(
          predicate((error) => '$error'.contains('تأكد أن التغيير لم يُحفظ')),
        ),
      );
      await ApiClient.setWorkOffline(true);
      await expectLater(
        service.addSupplier({'name': 'س'}),
        throwsA(predicate((error) => '$error'.contains('أونلاين'))),
      );
    },
  );

  testWidgets('a second tap waits while the switch is still changing', (
    tester,
  ) async {
    final gate = Completer<void>();
    ApiClient.client = MockClient((request) async {
      await gate.future;
      return answer(request);
    });
    await open(tester, const Scaffold(body: WorkOfflineToggle()));
    final toggle = find.byKey(const Key('work-offline-toggle'));
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(tester.widget<Switch>(toggle).onChanged, isNotNull);
  });

  testWidgets('a lost connection is not shown as online', (tester) async {
    ApiClient.offline.value = true;
    await open(tester, const Scaffold(body: WorkOfflineToggle()));
    expect(find.text('لا اتصال'), findsOneWidget);
    expect(find.text('أونلاين'), findsNothing);
  });

  testWidgets('customers and suppliers each list their own accounts', (
    tester,
  ) async {
    await open(tester, const PartiesScreen(user: user));
    expect(find.text('أحمد'), findsOneWidget);
    expect(find.text('مشترك'), findsOneWidget);
    expect(find.text('شركة'), findsNothing);
    expect(find.text('عليه 50.00'), findsOneWidget);
    await tester.tap(find.text('أحمد'));
    await tester.pumpAndSettle();
    expect(find.text('فاتورة بيع'), findsOneWidget);
    expect(find.text('الرصيد الحالي'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await open(tester, const PartiesScreen(user: user, suppliers: true));
    expect(find.text('شركة'), findsOneWidget);
    expect(find.text('أحمد'), findsNothing);
    await tester.tap(find.text('إضافة مورد'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record-save')));
    await tester.pumpAndSettle();
    expect(find.text('حقل مطلوب'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('field-name')), 'مورد جديد');
    await tester.tap(find.byKey(const Key('record-save')));
    await tester.pumpAndSettle();
    final post = sent.singleWhere((request) => request.method == 'POST');
    expect(post.url.path, endsWith('/suppliers'));
    expect(jsonDecode(post.body)['name'], 'مورد جديد');
  });

  testWidgets('vouchers load page by page and by type', (tester) async {
    await open(tester, const VouchersScreen());
    expect(find.textContaining('R-1'), findsOneWidget);
    await tester.tap(find.text('عرض المزيد'));
    await tester.pumpAndSettle();
    expect(find.textContaining('R-2'), findsOneWidget);
    expect(find.text('عرض المزيد'), findsNothing);
    await tester.tap(find.text('قبض'));
    await tester.pumpAndSettle();
    expect(sent.last.url.queryParameters['type'], 'receipt');
    expect(find.textContaining('R-2'), findsNothing);
  });

  testWidgets(
    'a transfer request sends its branches, products and quantities',
    (tester) async {
      await open(
        tester,
        StockTransfersScreen(
          user: user,
          loadCategories: (branch) async => [
            {
              'id': 1,
              'products': [
                {
                  'id': 11,
                  'name': 'قهوة',
                  'stock_quantity': branch == 3 ? 8 : 0,
                },
              ],
            },
          ],
        ),
      );
      expect(find.text('بانتظار الاعتماد'), findsOneWidget);
      await tester.tap(find.text('تحويل جديد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلى فرع'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الثاني').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('transfer-search')), 'قهوة');
      await tester.pumpAndSettle();
      expect(find.text('المتوفر 8'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('transfer-product-11')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('field-quantity')), '2.5');
      await tester.tap(find.byKey(const Key('record-save')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('transfer-save')));
      await tester.tap(find.byKey(const Key('transfer-save')));
      await tester.pumpAndSettle();
      final post = sent.singleWhere((request) => request.method == 'POST');
      expect(jsonDecode(post.body), {
        'branch_id': 3,
        // The server saves a repeated request once by it.
        'operation_uuid': isNotEmpty,
        'from_branch_id': 3,
        'to_branch_id': 4,
        'items': [
          {'product_id': 11, 'quantity': 2.5},
        ],
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an advance cannot be paid above what is left of it', (
    tester,
  ) async {
    await open(tester, const EmployeesScreen(user: user));
    await tester.tap(find.text('السلف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('صرف'));
    await tester.pumpAndSettle();
    final amount = find.byKey(const Key('field-amount'));
    await tester.enterText(amount, '61');
    await tester.tap(find.byKey(const Key('record-save')));
    await tester.pumpAndSettle();
    expect(find.text('الحد الأقصى 60.00'), findsOneWidget);
    expect(sent.where((request) => request.method == 'POST'), isEmpty);
    await tester.enterText(amount, '60');
    await tester.tap(find.byKey(const Key('record-save')));
    await tester.pumpAndSettle();
    final post = sent.singleWhere((request) => request.method == 'POST');
    expect(post.url.path, endsWith('/employee/advances/7/pay'));
    expect(jsonDecode(post.body), {'amount': 60.0, 'payment_method': 'cash'});
  });

  testWidgets('a new employee is saved in the manager branch', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, const EmployeesScreen(user: user));
    await tester.tap(find.text('إضافة موظف'));
    await tester.pumpAndSettle();
    for (final entry in {
      'employee_code': 'E1',
      'first_name': 'سامي',
      'last_name': 'علي',
    }.entries) {
      await tester.enterText(
        find.byKey(Key('field-${entry.key}')),
        entry.value,
      );
    }
    await tester.tap(find.byKey(const Key('record-save')));
    await tester.pumpAndSettle();
    final body = jsonDecode(
      sent.singleWhere((request) => request.method == 'POST').body,
    );
    expect(body['branch_id'], 3);
    expect(body['basic_salary'], 0);
    expect(body['employment_type'], 'full_time');
  });
}
