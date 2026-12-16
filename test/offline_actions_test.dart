import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/models/offline_balance.dart';
import 'package:waslapos_app/screens/customer_visits_screen.dart';
import 'package:waslapos_app/screens/sync_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/customer_order_service.dart';
import 'package:waslapos_app/services/customer_service.dart';
import 'package:waslapos_app/services/employee_service.dart';
import 'package:waslapos_app/services/sales_invoice_service.dart';
import 'package:waslapos_app/services/sync_service.dart';
import 'package:waslapos_app/services/visit_service.dart';

/// Visits, order statuses, receipts on saved invoices, attendance and employee requests are
/// kept on the device without internet, shown as made, and sent once, in order.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  final day = DateTime(2026, 12, 16);

  var online = true;
  late List<(String, Map<String, dynamic>)> sent;
  late Map<String, http.Response Function(Map<String, dynamic> body)> posts;
  late Map<String, Object> pages;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    online = true;
    sent = [];
    posts = {};
    pages = {};
    ApiClient.client = MockClient((request) async {
      if (!online) throw http.ClientException('Failed host lookup');
      final path = request.url.path.split('/api/').last;
      if (path.startsWith('sale-operations/')) return json({}, 404);
      if (request.method != 'GET') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add((path, body));
        return posts[path]!(body);
      }
      return json(pages[path] ?? {'theme': 'blue'});
    });
  });
  tearDown(() {
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  void goOffline() {
    online = false;
    ApiClient.offline.value = true;
  }

  Future<void> sync() async {
    online = true;
    await SyncService.synchronize();
  }

  Map<String, dynamic> visit(int id, int customer, [String? outcome]) => {
    'id': id,
    'outcome': outcome,
    'notes': null,
    'customer': {'id': customer, 'name': 'زبون $customer'},
  };

  test(
    'visits are recorded and added without internet, then sent in order',
    () async {
      pages['customer-visits'] = {
        'visits': [visit(1, 7)],
      };
      posts['customer-visits/record'] = (body) => json({
        'visit': visit(
          body['party_id'] as int,
          body['party_id'] as int,
          body['outcome'] as String?,
        ),
      });
      final service = VisitService();
      final first = (await service.fetch(day)).single;

      goOffline();
      final saved = await service.record(
        day,
        first,
        outcome: 'sale',
        notes: 'تم',
      );
      expect(saved['offline_pending'], isTrue);
      var list = await service.addCustomers(day, [
        {'id': 8, 'name': 'زبون 8'},
      ]);
      expect(list.map((row) => row['outcome']), ['sale', null]);
      await service.record(day, list.last, outcome: 'order', notes: 'غداً');
      // Opening the page again still shows what was recorded.
      list = await VisitService().fetch(day);
      expect(list.map((row) => row['outcome']), ['sale', 'order']);

      await sync();
      expect(sent.map((call) => call.$2['party_id']), [7, 8, 8]);
      expect(sent.map((call) => call.$2['outcome']), ['sale', null, 'order']);
      expect(sent[1].$2.containsKey('outcome'), isFalse);
      expect(
        sent.every(
          (call) =>
              call.$2['date'] == '2026-12-16' &&
              call.$2['branch_id'] == 3 &&
              call.$2['offline_sold_at'] != null,
        ),
        isTrue,
      );
      expect(await SyncService.pendingRecords(), isEmpty);

      // Offline again with the older copy: the results already sent are still shown.
      goOffline();
      list = await VisitService().fetch(day);
      expect(list.map((row) => row['outcome']), ['sale', 'order']);
      expect(list.any((row) => row['offline_pending'] == true), isFalse);
    },
  );

  test(
    'a visit to a customer added without internet waits for its number',
    () async {
      posts['customers'] = (body) => json({
        'customer': {'id': 90, 'name': body['name']},
      }, 201);
      posts['customer-visits/record'] = (body) =>
          json({'visit': visit(5, body['party_id'] as int)});
      goOffline();
      final added = await CustomerService().createCustomer(name: 'جديد');
      final customer = Map<String, dynamic>.from(added['customer'] as Map);
      await VisitService().addCustomers(day, [customer]);

      await sync();
      expect(sent.map((call) => call.$1), [
        'customers',
        'customer-visits/record',
      ]);
      expect(sent.last.$2['party_id'], 90);
    },
  );

  test('a visit result online still goes straight to the server', () async {
    posts['customer-visits/1'] = (body) =>
        json({'visit': visit(1, 7, body['outcome'] as String?)});
    final saved = await VisitService().record(
      day,
      visit(1, 7),
      outcome: 'sale',
      notes: '',
    );
    expect(saved['outcome'], 'sale');
    expect(sent.single.$1, 'customer-visits/1');
    expect(await SyncService.pendingRecords(), isEmpty);
  });

  test(
    'an order status changed without internet moves its tab and is sent once',
    () async {
      final order = {
        'id': 4,
        'reference': 'ORD-4',
        'status': 'waiting',
        'customer_name': 'زبون',
        'editable': true,
      };
      pages['pos/customer-orders'] = {
        'orders': [order],
        'ready_count': 0,
      };
      posts['pos/customer-orders/4/status'] = (body) => json({
        'order': {...order, 'status': body['status']},
      });
      final service = CustomerOrderService();
      await service.list();
      await service.list(status: 'processing');

      goOffline();
      final changed = await service.setStatus(order, 'processing');
      expect(changed['offline_pending'], isTrue);
      expect((await service.list()).$1.single['status'], 'processing');
      await service.setStatus(changed, 'cancelled');
      expect((await service.list()).$1, isEmpty);

      await sync();
      expect(sent.map((call) => call.$2['status']), [
        'processing',
        'cancelled',
      ]);
      expect(await SyncService.pendingRecords(), isEmpty);
    },
  );

  group('a receipt on a saved invoice', () {
    final invoice = <String, dynamic>{
      'id': 5,
      'invoice_number': 'A1-5',
      'customer_id': 9,
      'customer_name': 'زبون',
      'total': 100,
      'paid_amount': 40,
      'receipts': [
        {'id': 1, 'amount': 40},
      ],
    };
    const path = 'pos/sales-invoices/5/receipts';

    test('is kept without internet, shown on the invoice, and sent once', () async {
      pages['pos/sales-invoices'] = {'invoice': invoice};
      posts[path] = (body) => json({
        'invoice': {...invoice, 'paid_amount': 70},
      });
      final service = SalesInvoiceService();
      await service.fetch(3, id: 5);

      goOffline();
      final saved = await service.settle(invoice, amount: 30, method: 'cash');
      expect(saved['paid_amount'], 70);
      expect(saved['receipts'], hasLength(2));
      final opened = await service.fetch(3, id: 5);
      expect(opened['paid_amount'], 70);
      // A sale printed meanwhile counts the receipt in the customer's balance.
      final printed = OfflineBalance.fill(
        {'id': 'local:x', 'customer_id': 9, 'total': 10, 'paid_amount': 0},
        known: 60,
        pending: await SyncService.pendingRecords(),
      );
      expect(printed['previous_balance'], 30);

      await sync();
      await SyncService.synchronize();
      expect(sent.single.$1, path);
      expect(sent.single.$2['amount'], 30);
      expect((await service.fetch(3, id: 5))['offline_pending'], isNull);
    });

    test('changing one needs the server and keeps nothing', () async {
      goOffline();
      await expectLater(
        SalesInvoiceService().settle(
          invoice,
          amount: 30,
          method: 'cash',
          paymentId: 1,
        ),
        throwsA(isA<Exception>()),
      );
      expect(await SyncService.pendingRecords(), isEmpty);
    });

    test('a connection lost while saving keeps one operation ID', () async {
      posts[path] = (_) => throw http.ClientException('Connection reset');
      await SalesInvoiceService().settle(invoice, amount: 30, method: 'cash');
      posts[path] = (_) => json({'invoice': invoice});
      await sync();
      expect(sent, hasLength(2));
      expect(sent[0].$2['operation_uuid'], isNotNull);
      expect(sent[1].$2['operation_uuid'], sent[0].$2['operation_uuid']);
    });
  });

  group('the employee', () {
    test('clocks in and out without internet at their own times', () async {
      pages['employee/profile'] = {
        'employee': {'id': 2},
        'today_attendance': null,
      };
      posts['employee/attendance/clock'] = (_) => json({
        'attendance': {'id': 6, 'check_in': '08:00:00'},
      });
      final service = EmployeeService();
      await service.fetchProfile();

      goOffline();
      expect((await service.clock(type: 'check_in'))['queued'], isTrue);
      var today = (await service.fetchProfile())['today_attendance'] as Map;
      expect(today['check_in'], isNotNull);
      expect(today['check_out'], isNull);
      // Back online, the departure still waits behind the arrival.
      online = true;
      ApiClient.offline.value = false;
      await service.clock(type: 'check_out');
      await pumpEventQueue();
      await SyncService.synchronize();
      expect(sent.map((call) => call.$2['type']), ['check_in', 'check_out']);
      expect(sent.every((call) => call.$2['offline_sold_at'] != null), isTrue);
      today = (await service.fetchProfile())['today_attendance'] as Map? ?? {};
      expect(today['offline_pending'], isNull);
    });

    test('a refused arrival does not hold back what follows it', () async {
      posts['employee/attendance/clock'] = (_) =>
          json({'message': 'لديك جلسة حضور مفتوحة بالفعل.'}, 409);
      posts['employee/leaves'] = (_) => json({
        'leave': {'id': 3},
      }, 201);
      goOffline();
      final service = EmployeeService();
      await service.clock(type: 'check_in');
      await service.submitRequest('leaves', {
        'type': 'sick',
        'start_date': '2026-12-16',
        'end_date': '2026-12-16',
      });
      await sync();
      expect(sent.map((call) => call.$1), [
        'employee/attendance/clock',
        'employee/leaves',
      ]);
      expect((await SyncService.pendingRecords()).single['status'], 'rejected');
    });

    test('a request kept without internet shows in the list', () async {
      pages['employee/finances'] = {
        'payroll': <Object>[],
        'advances': <Object>[],
        'leaves': <Object>[],
      };
      final service = EmployeeService();
      await service.fetchFinances();
      goOffline();
      final result = await service.submitRequest('advances', {'amount': '100'});
      expect(result['success'], isTrue);
      final rows = (await service.fetchFinances())['advances'] as List;
      expect(rows.single['status'], 'بانتظار الترحيل');
    });
  });

  testWidgets('the visits screen and the sync log show what is kept', (
    tester,
  ) async {
    pages['customer-visits'] = {
      'visits': [visit(1, 7)],
    };
    final today = DateTime.now();
    await VisitService().fetch(today);
    goOffline();
    await tester.pumpWidget(
      const MaterialApp(home: CustomerVisitsScreen(user: user)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('بيع'));
    await tester.pumpAndSettle();
    expect(find.text('تمت زيارة 1 من 1'), findsOneWidget);
    expect(find.textContaining('بانتظار الترحيل'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: SyncScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('زيارة زبون زبون 7'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('زيارة زبون زبون 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
