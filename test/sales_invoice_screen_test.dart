import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/services/invoice_pin.dart';
import 'package:waslapos_app/screens/sales_invoice_screen.dart';
import 'package:waslapos_app/services/api_client.dart';

/// «فاتورة مبيعات» on Windows: the web sales invoice, saved online, kept on the device
/// offline, browsed, edited, settled, printed and deleted.
void main() {
  // The employee's code has its own tests (invoice_pin_test.dart).
  setUpAll(() => InvoicePin.skipForTests = true);
  tearDownAll(() => InvoicePin.skipForTests = false);
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  Map<String, dynamic>? sent;
  Map<String, dynamic>? settled;
  var serverUp = true;
  var canViewCost = true;
  final requests = <http.Request>[];
  final printed = <String>[];

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  final saved = <String, dynamic>{
    'id': 5,
    'type': 'wholesale',
    'invoice_number': 'A3-5',
    'invoice_date': '2026-12-01',
    'customer_id': 9,
    'customer_name': 'زبون التاجر',
    'customer_balance': 50,
    'discount': 0,
    'tax_percent': 16,
    'total': 60,
    'paid_amount': 20,
    'notes': 'توصيل',
    'editable': true,
    'deletable': true,
    'created_device': 'Windows · الكاشير 1',
    'receipts': [
      {
        'id': 31,
        'voucher_number': 'RCV-1',
        'amount': 20,
        'payment_method': 'cash',
        'payment_date': '2026-12-01',
      },
    ],
    'items': [
      {
        'product_id': 1,
        'name': 'إبريق شاي',
        'product_number': 'I100',
        'quantity': 6,
        'bonus': 1,
        'price': 10,
        'discount': 0,
        'total': 60,
        'cost': 6,
        'stock': 14,
      },
    ],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    sent = null;
    settled = null;
    serverUp = true;
    canViewCost = true;
    requests.clear();
    printed.clear();
    ApiClient.client = MockClient((request) async {
      if (!serverUp) throw http.ClientException('no route');
      requests.add(request);
      final path = request.url.path;
      if (path.endsWith('/pos/sales-invoices/setup')) {
        return json({
          'show_tax': true,
          'tax_percent': 16,
          'can_view_cost': canViewCost,
          'can_create_receipt': true,
        });
      }
      if (path.endsWith('/pos/sales-invoices/search')) {
        return json({
          'invoices': [
            {
              'id': 5,
              'invoice_number': 'A3-5',
              'invoice_date': '2026-12-01',
              'customer_name': 'زبون التاجر',
              'branch_name': 'الرئيسي',
              'type': 'wholesale',
              'total': 60,
            },
          ],
        });
      }
      if (path.endsWith('/pos/sales-invoices/5/pdf')) {
        return http.Response.bytes(
          utf8.encode('%PDF-1.4'),
          200,
          headers: {
            'content-type': 'application/pdf',
            'x-print-paper': request.url.queryParameters['paper'] ?? 'a4',
          },
        );
      }
      if (path.endsWith('/pos/sales-invoices/5/receipts')) {
        settled = Map<String, dynamic>.from(jsonDecode(request.body));
        return json({
          'invoice': {...saved, 'paid_amount': 60},
        });
      }
      if (path.endsWith('/pos/sales-invoices/5') &&
          request.method == 'DELETE') {
        return json({
          'message': request.url.queryParameters['delete_receipts'] == '1'
              ? 'تم حذف فاتورة المبيعات A3-5 وإرجاع مخزونها وتعديل رصيد الزبون.'
              : 'تم حذف فاتورة المبيعات A3-5 وإرجاع مخزونها، وبقيت سندات القبض كسندات عادية غير مرتبطة بفاتورة.',
        });
      }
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
            {'id': 7, 'name': 'مورد الأواني', 'type': 'supplier'},
            {
              'id': 9,
              'name': 'زبون التاجر',
              'type': 'customer',
              'current_balance': 125.5,
            },
          ],
        });
      }
      if (path.endsWith('/pos/sales-invoices') && request.method == 'POST') {
        sent = Map<String, dynamic>.from(jsonDecode(request.body));
        return json({
          'invoice': {
            ...saved,
            'id': sent!['order_id'] ?? 6,
            'invoice_number': sent!['order_id'] != null ? 'A3-5' : 'A3-6',
          },
        }, sent!['order_id'] != null ? 200 : 201);
      }
      if (path.endsWith('/pos/sales-invoices')) return json({'invoice': saved});
      if (path.endsWith('/shifts/active')) return json({'active_shift': null});
      return json({});
    });
  });
  tearDown(() {
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: SalesInvoiceScreen(
            user: user,
            printPdf: (Uint8List bytes, String paper) async =>
                printed.add(paper),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickCustomer(WidgetTester tester) async {
    await tester.tap(find.text('اختر الزبون'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('زبون التاجر').last);
    await tester.pumpAndSettle();
  }

  /// Scans a barcode into «الرقم أو الباركود», then adds the entry row as it stands.
  Future<void> scan(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const Key('sales-code')), code);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sales-entry-add')));
    await tester.pumpAndSettle();
  }

  String field(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

  String amount(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey('sales-$key'))).data!;

  testWidgets('a line with bonus is priced, taxed and saved like the web', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('فاتورة جديدة'), findsOne);
    await tester.tap(find.byKey(const Key('sales-save')));
    await tester.pumpAndSettle();
    expect(find.text('لا يمكن حفظ فاتورة المبيعات بدون اسم الزبون.'), findsOne);
    await pickCustomer(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('sales-customer-balance'))).data,
      '125.50',
    );
    // A name typed in the entry row lists products; Enter picks one at its price.
    await tester.enterText(find.byKey(const Key('sales-search')), 'إبريق');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sales-product-1')), findsOne);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field(tester, 'sales-entry-price'), '10.00');
    await tester.enterText(find.byKey(const Key('sales-entry-quantity')), '10');
    await tester.enterText(find.byKey(const Key('sales-entry-bonus')), '2');
    await tester.pumpAndSettle();
    expect(field(tester, 'sales-entry-total'), '100.00');
    await tester.tap(find.byKey(const Key('sales-entry-add')));
    await tester.pumpAndSettle();
    expect(field(tester, 'sales-line-1-quantity'), '10');
    expect(field(tester, 'sales-line-1-total'), '100.00');
    // 100 − 5 = 95, the 16% tax included in it; 12 units at 6 cost 72.
    await tester.enterText(find.byKey(const Key('sales-discount')), '5');
    await tester.pumpAndSettle();
    expect(amount(tester, 'إجمالي قبل الخصم'), '100.00');
    expect(amount(tester, 'الخصم الإجمالي'), '5.00');
    expect(amount(tester, 'قيمة الضريبة المضمنة'), '13.10');
    expect(amount(tester, 'التكلفة'), '72.00');
    expect(amount(tester, 'الربح'), '9.90');
    expect(amount(tester, 'الإجمالي'), '95.00');
    expect(amount(tester, 'الرصيد بعد الفاتورة'), '220.50');
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(sent?['customer_id'], 9);
    expect(sent?['branch_id'], 3);
    expect(sent?['discount'], 5);
    expect(sent?['tax_percent'], 16);
    expect(sent?['paid_amount'], 0);
    expect(sent?['items'], [
      {
        'product_id': 1,
        'quantity': 10,
        'bonus': 2,
        'price': 10,
        'cost': 6,
        'discount': 0,
      },
    ]);
    expect(sent?['operation_uuid'], isNotEmpty);
    expect(sent?.containsKey('order_id'), isFalse);
    expect(find.textContaining('تم حفظ فاتورة المبيعات A3-6'), findsOne);
    expect(find.byKey(const Key('sales-line-1-quantity')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a typed line total is kept and sent as the line total', (
    tester,
  ) async {
    await open(tester);
    await pickCustomer(tester);
    await scan(tester, '729001');
    await tester.enterText(find.byKey(const Key('sales-line-1-total')), '8');
    await tester.pumpAndSettle();
    expect(amount(tester, 'الإجمالي'), '8.00');
    await tester.tap(find.byKey(const Key('sales-save')));
    await tester.pumpAndSettle();
    expect(sent?['items'][0]['price'], 10);
    expect(sent?['items'][0]['total'], 8);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the cost permission the cost and profit stay hidden', (
    tester,
  ) async {
    canViewCost = false;
    await open(tester);
    expect(find.text('التكلفة'), findsNothing);
    expect(find.byKey(const Key('sales-cost')), findsNothing);
    await pickCustomer(tester);
    await scan(tester, '729001');
    expect(field(tester, 'sales-line-1-price'), '10');
    expect(tester.takeException(), isNull);
  });

  testWidgets('«حفظ وتسديد» saves the invoice with its receipt voucher', (
    tester,
  ) async {
    await open(tester);
    await pickCustomer(tester);
    await scan(tester, '729001');
    await tester.tap(find.byKey(const Key('sales-save-settle')));
    await tester.pumpAndSettle();
    expect(field(tester, 'sales-settle-amount'), '10.00');
    await tester.enterText(find.byKey(const Key('sales-settle-amount')), '4');
    await tester.tap(find.byKey(const Key('sales-settle-save')));
    await tester.pumpAndSettle();
    expect(sent?['paid_amount'], 4);
    expect(sent?['payment_method'], 'cash');
    expect(find.textContaining('تم حفظ فاتورة المبيعات A3-6'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without internet the sales invoice waits on the device', (
    tester,
  ) async {
    await open(tester);
    await pickCustomer(tester);
    await scan(tester, '729001');
    serverUp = false;
    ApiClient.offline.value = true;
    await tester.tap(find.byKey(const Key('sales-save')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('حُفظت فاتورة المبيعات على الجهاز دون إنترنت'),
      findsOne,
    );
    final queued = await ApiClient.offlineStore!.pendingOperations();
    expect(queued.single['endpoint'], 'pos/sales-invoices');
    expect(queued.single['payload']['customer_id'], 9);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved invoice opens read-only, «تعديل» edits it', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('sales-previous')));
    await tester.pumpAndSettle();
    expect(find.text('محفوظة'), findsOne);
    expect(find.text('A3-5'), findsWidgets);
    expect(find.text('أُنشئت من: Windows · الكاشير 1'), findsOne);
    expect(find.text('سندات القبض (1)'), findsOne);
    // The balance the server has now; the saved invoice does not move it again.
    expect(amount(tester, 'الرصيد بعد الفاتورة'), '50.00');
    final quantity = find.byKey(const Key('sales-line-1-quantity'));
    expect(tester.widget<TextField>(quantity).enabled, isFalse);
    await tester.tap(find.byKey(const Key('sales-edit')));
    await tester.pumpAndSettle();
    expect(find.text('تعديل فاتورة'), findsOne);
    await tester.enterText(quantity, '4');
    await tester.pumpAndSettle();
    // 40 now, 20 received: 20 owed instead of 40.
    expect(amount(tester, 'الرصيد بعد الفاتورة'), '30.00');
    await tester.tap(find.byKey(const Key('sales-save')));
    await tester.pumpAndSettle();
    expect(sent?['order_id'], 5);
    expect(sent?['items'][0]['quantity'], 4);
    expect(find.textContaining('تم تعديل فاتورة المبيعات A3-5'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«سندات القبض» adds a receipt to a saved invoice', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('sales-previous')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sales-receipts')));
    await tester.pumpAndSettle();
    expect(find.text('تعديل سند القبض RCV-1'), findsOne);
    // What is still owed: 60 − 20.
    expect(field(tester, 'sales-settle-amount'), '40.00');
    await tester.tap(find.byKey(const Key('sales-settle-save')));
    await tester.pumpAndSettle();
    expect(settled?['amount'], 40);
    expect(settled?.containsKey('payment_id'), isFalse);
    expect(find.text('تم حفظ سند القبض وربطه بفاتورة المبيعات.'), findsOne);
    // Changing the existing receipt sends its id.
    await tester.tap(find.byKey(const Key('sales-receipts')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sales-receipt-31')));
    await tester.pumpAndSettle();
    expect(field(tester, 'sales-settle-amount'), '20.00');
    await tester.enterText(find.byKey(const Key('sales-settle-amount')), '25');
    await tester.tap(find.byKey(const Key('sales-settle-save')));
    await tester.pumpAndSettle();
    expect(settled?['payment_id'], 31);
    expect(settled?['amount'], 25);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«استعلام» lists saved invoices and opens the one picked', (
    tester,
  ) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pumpAndSettle();
    expect(find.text('استعلام عن فواتير المبيعات السابقة'), findsOne);
    expect(find.text('A3-5 · زبون التاجر'), findsOne);
    await tester.tap(find.byKey(const ValueKey('sales-invoice-result-5')));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['id'], '5');
    expect(find.text('محفوظة'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a saved invoice prints the web PDF and is deleted keeping receipts',
    (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('sales-previous')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      await tester.pumpAndSettle();
      expect(printed, ['a4']);
      await tester.tap(find.byKey(const Key('sales-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('طباعة حرارية (حجم نقطة البيع)'));
      await tester.pumpAndSettle();
      expect(printed, ['a4', '80mm']);

      await tester.tap(find.byKey(const Key('sales-delete')));
      await tester.pumpAndSettle();
      expect(find.textContaining('هل تريد حذف سندات القبض أيضاً؟'), findsOne);
      await tester.tap(find.byKey(const Key('sales-delete-keep-receipts')));
      await tester.pumpAndSettle();
      final deleted = requests.lastWhere(
        (request) => request.method == 'DELETE',
      );
      expect(deleted.url.path, endsWith('/pos/sales-invoices/5'));
      expect(deleted.url.queryParameters['delete_receipts'], isNull);
      expect(find.textContaining('وبقيت سندات القبض'), findsOne);
      expect(find.text('فاتورة جديدة'), findsOne);
      expect(tester.takeException(), isNull);
    },
  );
}
