import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/purchase_screen.dart';
import 'package:waslapos_app/services/api_client.dart';

/// «فاتورة مشتريات» on Windows: saved online, kept on the device offline, browsed and edited.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  Map<String, dynamic>? sent;
  var serverUp = true;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  final saved = <String, dynamic>{
    'id': 5,
    'reference_number': 'P5',
    'invoice_date': '2026-12-01',
    'supplier_id': 7,
    'supplier_name': 'مورد الأواني',
    'total': 60,
    'paid_amount': 20,
    'notes': 'شحنة',
    'editable': true,
    'items': [
      {
        'product_id': 1,
        'name': 'إبريق شاي',
        'quantity': 10,
        'bonus': 2,
        'price': 6,
        'discount': 0,
      },
    ],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    sent = null;
    serverUp = true;
    ApiClient.client = MockClient((request) async {
      if (!serverUp) throw http.ClientException('no route');
      final path = request.url.path;
      if (path.endsWith('/wholesale/products')) {
        return json({
          'products': [
            {
              'id': 1,
              'name': 'إبريق شاي',
              'product_number': 'I100',
              'barcode': '729001',
              'price': 10,
              'cost_price': 6,
              'stock_quantity': 4,
              'min_wholesale_quantity': 1,
            },
          ],
        });
      }
      if (path.endsWith('/wholesale/parties')) {
        return json({
          'parties': [
            {'id': 9, 'name': 'زبون نقدي', 'type': 'customer'},
            {'id': 7, 'name': 'مورد الأواني', 'type': 'supplier'},
          ],
        });
      }
      if (path.endsWith('/pos/purchases') && request.method == 'POST') {
        sent = Map<String, dynamic>.from(jsonDecode(request.body));
        return json({
          'purchase': {
            ...saved,
            'id': sent!['purchase_id'] ?? 6,
            'reference_number': sent!['purchase_id'] != null ? 'P5' : 'P6',
          },
        }, sent!['purchase_id'] != null ? 200 : 201);
      }
      if (path.endsWith('/pos/purchases')) return json({'purchase': saved});
      if (path.endsWith('/shifts/active')) return json({'active_shift': null});
      return json({});
    });
  });
  tearDown(() {
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PurchaseScreen(user: user),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickSupplier(WidgetTester tester) async {
    await tester.tap(find.text('اختر المورد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مورد الأواني').last);
    await tester.pumpAndSettle();
  }

  Future<void> scan(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const Key('purchase-search')), code);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('a purchase is saved online at cost with bonus and payment', (
    tester,
  ) async {
    await open(tester);
    // Saving needs a supplier first.
    await tester.tap(find.byKey(const Key('purchase-save')));
    await tester.pumpAndSettle();
    expect(
      find.text('لا يمكن حفظ فاتورة المشتريات بدون اسم المورد.'),
      findsOne,
    );
    await pickSupplier(tester);
    // A scanned barcode adds the product at its cost price; a second scan adds one more.
    await scan(tester, '729001');
    await scan(tester, '729001');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('purchase-line-1-quantity')))
          .controller!
          .text,
      '2',
    );
    await tester.enterText(
      find.byKey(const Key('purchase-line-1-quantity')),
      '10',
    );
    await tester.enterText(find.byKey(const Key('purchase-line-1-bonus')), '2');
    await tester.enterText(
      find.byKey(const Key('purchase-line-1-discount')),
      '5',
    );
    await tester.enterText(find.byKey(const Key('purchase-paid')), '20');
    await tester.pumpAndSettle();
    // 10 × 6 − 5 = 55, and 35 stays owed to the supplier.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('purchase-الإجمالي'))).data,
      '55.00',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('purchase-المتبقي للمورد')))
          .data,
      '35.00',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(sent?['supplier_id'], 7);
    expect(sent?['branch_id'], 3);
    expect(sent?['paid_amount'], 20);
    expect(sent?['items'], [
      {'product_id': 1, 'quantity': 10, 'bonus': 2, 'price': 6, 'discount': 5},
    ]);
    expect(sent?['operation_uuid'], isNotEmpty);
    expect(sent?.containsKey('purchase_id'), isFalse);
    expect(find.textContaining('تم حفظ فاتورة المشتريات P6'), findsOne);
    // A new empty invoice is ready.
    expect(find.byKey(const Key('purchase-line-1-quantity')), findsNothing);
    expect(find.text('اختر المورد'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without internet the purchase waits on the device', (
    tester,
  ) async {
    await open(tester);
    await pickSupplier(tester);
    await scan(tester, '729001');
    serverUp = false;
    ApiClient.offline.value = true;
    await tester.tap(find.byKey(const Key('purchase-save')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('حُفظت فاتورة المشتريات على الجهاز دون إنترنت'),
      findsOne,
    );
    final queued = await ApiClient.offlineStore!.pendingOperations();
    expect(queued.single['endpoint'], 'pos/purchases');
    expect(queued.single['payload']['supplier_id'], 7);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved purchase opens read-only and «تعديل» edits it', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('السابقة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('فاتورة مشتريات محفوظة P5'), findsOne);
    expect(find.text('تعديل (F3)'), findsOne);
    final quantity = find.byKey(const Key('purchase-line-1-quantity'));
    expect(tester.widget<TextField>(quantity).enabled, isFalse);
    await tester.tap(find.byKey(const Key('purchase-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('تعديل فاتورة المشتريات #5'), findsOne);
    await tester.enterText(quantity, '4');
    await tester.tap(find.byKey(const Key('purchase-save')));
    await tester.pumpAndSettle();
    expect(sent?['purchase_id'], 5);
    expect(sent?['items'][0]['quantity'], 4);
    expect(find.textContaining('تم تعديل فاتورة المشتريات P5'), findsOne);
    expect(tester.takeException(), isNull);
  });
}
