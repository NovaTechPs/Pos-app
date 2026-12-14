import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/payment_voucher_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/sync_service.dart';
import 'package:waslapos_app/widgets/customer_picker.dart';

void main() {
  const user = {'id': 1, 'tenant_id': 1, 'branch_id': 4, 'name': 'كاشير'};
  late List<Map<String, dynamic>> sent;
  // A server from before the voucher sent the supplier back.
  var oldServer = false;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token', session: {'user': user});
    sent = [];
    oldServer = false;
    ApiClient.client = MockClient((request) async {
      if (request.url.path.endsWith('/wholesale/parties')) {
        return http.Response(
          jsonEncode({
            'parties': [
              {'id': 3, 'name': 'زبون', 'type': 'customer'},
              {
                'id': 7,
                'name': 'مورد الخضار',
                'type': 'supplier',
                'current_balance': 500,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      // The reachability check before a voucher is sent.
      if (request.url.path.endsWith('/shifts/active')) {
        return http.Response(jsonEncode({'shift': null}), 200);
      }
      expect(request.url.path, endsWith('/vouchers/payments'));
      final body = Map<String, dynamic>.from(jsonDecode(request.body));
      // Each voucher carries an ID so a resend never saves it twice.
      expect(body.remove('operation_uuid'), isA<String>());
      sent.add(body);
      return http.Response(
        jsonEncode({
          'voucher': {
            'id': 9,
            'voucher_number': 'PAY-1',
            'type': 'payment',
            'amount': '${body['amount']}',
            'party_id': body['supplier_id'],
            'expense_category': body['expense_category'],
            if (body['supplier_id'] != null && !oldServer)
              'party': {
                'id': 7,
                'name': 'مورد الخضار',
                'type': 'supplier',
                'current_balance': '380.00',
              },
          },
        }),
        201,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
  });

  Future<void> open(WidgetTester tester, {bool expense = false}) async {
    // Tall enough that a message at the bottom does not cover the save buttons.
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentVoucherScreen(user: user, expense: expense),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('payment-voucher-save')));
    await tester.tap(find.byKey(const Key('payment-voucher-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('«سند صرف» records an expense of a chosen type with no account', (
    tester,
  ) async {
    await open(tester, expense: true);
    expect(find.text('سند صرف'), findsOneWidget);
    await save(tester);
    expect(find.text('اختر نوع المصروف'), findsOneWidget);
    expect(sent, isEmpty);

    await tester.tap(find.text('نوع المصروف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('كهرباء').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('payment-voucher-amount')),
      '75',
    );
    await save(tester);

    expect(sent.single, {
      'branch_id': 4,
      'expense_category': 'كهرباء',
      'amount': 75,
      'payment_method': 'cash',
      'payment_date': sent.single['payment_date'],
    });
    expect(find.textContaining('تم حفظ سند صرف PAY-1'), findsOneWidget);
    expect(find.textContaining('طباعة آخر سند PAY-1'), findsOneWidget);
  });

  testWidgets('«سند دفع» pays a supplier and shows its balance after', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('سند دفع'), findsOneWidget);
    final picker = tester.widget<CustomerPicker>(find.byType(CustomerPicker));
    expect(
      picker.customers.map((row) => (row as Map)['type']).first,
      'supplier',
      reason: 'suppliers are listed first',
    );
    await save(tester);
    expect(find.text('اختر المورد'), findsOneWidget);

    picker.onChanged(7);
    await tester.pumpAndSettle();
    expect(find.text('رصيد المورد: 500.00'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('payment-voucher-amount')),
      '120',
    );
    await save(tester);

    expect(sent.single['supplier_id'], 7);
    expect(sent.single.containsKey('expense_category'), isFalse);
    expect(sent.single['amount'], 120);
    // The form is cleared for the next voucher; the list keeps the new balance.
    tester.widget<CustomerPicker>(find.byType(CustomerPicker)).onChanged(7);
    await tester.pumpAndSettle();
    expect(find.text('رصيد المورد: 380.00'), findsOneWidget);
  });

  testWidgets('a payment above what is owed: the balance goes into credit', (
    tester,
  ) async {
    oldServer = true;
    await open(tester);
    tester.widget<CustomerPicker>(find.byType(CustomerPicker)).onChanged(7);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('payment-voucher-amount')),
      '650',
    );
    await save(tester);
    // Worked out on the device when the server does not send it: 500 - 650.
    tester.widget<CustomerPicker>(find.byType(CustomerPicker)).onChanged(7);
    await tester.pumpAndSettle();
    expect(find.text('رصيد المورد: -150.00'), findsOneWidget);
  });

  testWidgets(
    'working offline keeps the voucher on the device and «ترحيل» sends it',
    (tester) async {
      await open(tester, expense: true);
      await ApiClient.setWorkOffline(true);
      addTearDown(() => ApiClient.setWorkOffline(false));
      await tester.tap(find.text('نوع المصروف'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إيجار').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('payment-voucher-amount')),
        '10',
      );
      await save(tester);
      expect(sent, isEmpty);
      expect(find.textContaining('على الجهاز دون إنترنت'), findsOneWidget);
      final queued = await SyncService.pendingRecords();
      expect(queued.single['endpoint'], 'vouchers/payments');
      expect(queued.single['payload']['expense_category'], 'إيجار');

      // «ترحيل» sends it even though «العمل بدون إنترنت» stays on.
      await tester.runAsync(SyncService.synchronize);
      expect(ApiClient.workOffline.value, isTrue);
      expect(sent.single['expense_category'], 'إيجار');
      expect((await SyncService.records()).single['status'], 'confirmed');
    },
  );
}
