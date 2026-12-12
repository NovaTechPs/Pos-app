import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/purchase_screen.dart';
import 'package:waslapos_app/screens/sales_invoice_screen.dart';
import 'package:waslapos_app/services/api_client.dart';

/// A report or statement row opens its invoice ready for editing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  Map<String, dynamic>? sent;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  const line = {
    'product_id': 1,
    'name': 'إبريق شاي',
    'quantity': 4,
    'bonus': 0,
    'price': 9,
    'discount': 0,
    'stock': 10,
  };
  const invoice = <String, dynamic>{
    'id': 7,
    'invoice_number': 'W-7',
    'type': 'wholesale',
    'invoice_date': '2026-12-01',
    'customer_id': 9,
    'total': 36,
    'paid_amount': 0,
    'tax_percent': 0,
    'notes': '',
    'editable': true,
    'items': [line],
  };
  const purchase = <String, dynamic>{
    'id': 5,
    'reference_number': 'P5',
    'invoice_date': '2026-12-01',
    'supplier_id': 8,
    'total': 36,
    'paid_amount': 0,
    'notes': '',
    'editable': true,
    'items': [line],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    sent = null;
    ApiClient.client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/wholesale/products')) {
        return json({
          'products': [
            {
              'id': 1,
              'name': 'إبريق شاي',
              'product_number': 'I100',
              'price': 9,
              'cost_price': 6,
              'stock_quantity': 10,
              'min_wholesale_quantity': 1,
            },
          ],
        });
      }
      if (path.endsWith('/wholesale/parties')) {
        return json({
          'parties': [
            {'id': 9, 'name': 'محل النور', 'type': 'customer'},
            {'id': 8, 'name': 'مورد الأواني', 'type': 'supplier'},
          ],
        });
      }
      if (path.endsWith('/pos/sales-invoices/setup')) {
        return json({'show_tax': false, 'tax_percent': 0});
      }
      if (request.method == 'POST') {
        sent = Map<String, dynamic>.from(jsonDecode(request.body));
        return path.endsWith('/pos/purchases')
            ? json({'purchase': purchase})
            : json({'invoice': invoice});
      }
      if (path.endsWith('/shifts/active')) return json({'active_shift': null});
      return json({});
    });
  });
  tearDown(() => ApiClient.client.close());

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(textDirection: TextDirection.rtl, child: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a sales invoice opens in edit mode and saves over itself', (
    tester,
  ) async {
    await show(
      tester,
      const SalesInvoiceScreen(user: user, openInvoice: invoice),
    );
    expect(
      find.textContaining('تعديل فاتورة المبيعات W-7'),
      findsAtLeastNWidgets(1),
    );
    // Already editing: no «تعديل» button left to press.
    expect(find.byKey(const Key('sales-edit')), findsNothing);
    await tester.tap(find.byKey(const Key('sales-save')));
    await tester.pumpAndSettle();
    expect(sent, isNotNull);
    expect(sent!.values, contains(7));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an invoice that cannot be edited stays open to read', (
    tester,
  ) async {
    await show(
      tester,
      SalesInvoiceScreen(
        user: user,
        openInvoice: {...invoice, 'editable': false},
      ),
    );
    expect(find.byKey(const Key('sales-edit')), findsOneWidget);
    expect(find.textContaining('لا يمكن تعديل هذه الفاتورة'), findsOneWidget);
  });

  testWidgets('a purchase invoice opens in edit mode', (tester) async {
    await show(
      tester,
      const PurchaseScreen(user: user, openPurchase: purchase),
    );
    expect(
      find.textContaining('تعديل فاتورة المشتريات P5'),
      findsAtLeastNWidgets(1),
    );
    expect(tester.takeException(), isNull);
  });
}
