import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/customer_orders_screen.dart';
import 'package:waslapos_app/services/api_client.dart';

/// «الطلبيات»: orders taken for a customer's next visit, waiting for their goods
/// without moving stock, then turned into a sales invoice.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  Map<String, dynamic>? sentOrder;
  Map<String, dynamic>? sentInvoice;
  String? sentStatus;
  var serverUp = true;
  late List<Map<String, dynamic>> listed;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  final ready = <String, dynamic>{
    'id': 12,
    'reference': 'ORD-261209-ABCDE',
    'source': 'staff',
    'status': 'ready',
    'status_label': 'جاهزة للتجهيز',
    'customer_id': 9,
    'customer_name': 'زبون التاجر',
    'visit_date': '2026-12-15',
    'notes': 'لون أزرق',
    'total': 27,
    'short_lines': 0,
    'editable': true,
    'convertible': true,
    'items': [
      {
        'product_id': 1,
        'name': 'إبريق شاي',
        'product_number': 'I100',
        'quantity': 3,
        'price': 9,
        'total': 27,
        'available': 4,
        'short': 0,
      },
    ],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    sentOrder = null;
    sentInvoice = null;
    sentStatus = null;
    serverUp = true;
    listed = [ready];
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
            },
          ],
        });
      }
      if (path.endsWith('/wholesale/parties')) {
        return json({
          'parties': [
            {'id': 7, 'name': 'مورد الأواني', 'type': 'supplier'},
            {'id': 9, 'name': 'زبون التاجر', 'type': 'customer'},
          ],
        });
      }
      if (path.endsWith('/pos/customer-orders') && request.method == 'POST') {
        sentOrder = Map<String, dynamic>.from(jsonDecode(request.body));
        return json({
          'order': {
            ...ready,
            'status': 'waiting',
            'status_label': 'بانتظار البضاعة',
          },
        }, 201);
      }
      if (path.endsWith('/pos/customer-orders')) {
        return json({'orders': listed, 'ready_count': 1});
      }
      if (path.endsWith('/pos/customer-orders/12/status')) {
        sentStatus = '${jsonDecode(request.body)['status']}';
        return json({
          'order': {...ready, 'status': sentStatus},
        });
      }
      if (path.endsWith('/pos/sales-invoices/setup')) {
        return json({'show_tax': true, 'tax_percent': 16});
      }
      if (path.endsWith('/pos/sales-invoices') && request.method == 'POST') {
        sentInvoice = Map<String, dynamic>.from(jsonDecode(request.body));
        return json({
          'invoice': {
            'id': 40,
            'invoice_number': 'A3-40',
            'type': 'wholesale',
            'total': 27,
            'items': const [],
          },
        }, 201);
      }
      if (path.endsWith('/shifts/active')) return json({'active_shift': null});
      return json({});
    });
  });
  tearDown(() {
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> takeOrder(WidgetTester tester) async {
    await tester.tap(find.text('اختر الزبون'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('زبون التاجر').last);
    await tester.pumpAndSettle();
    expect(find.text('مورد الأواني'), findsNothing);
    await tester.enterText(find.byKey(const Key('order-search')), 'إبريق');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('order-product-1')));
    await tester.pumpAndSettle();
    // More than the 4 in stock: the line is short, the order still saves.
    await tester.enterText(
      find.byKey(const ValueKey('order-line-1-quantity')),
      '6',
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a new order is saved without stock, waiting for its goods', (
    tester,
  ) async {
    await show(tester, const CustomerOrderEditor(user: user));
    await takeOrder(tester);
    expect(find.text('المخزون 4 — ناقص 2'), findsOne);
    expect(
      tester.widget<Text>(find.byKey(const Key('order-total'))).data,
      '60.00',
    );
    await tester.tap(find.byKey(const Key('order-save')));
    await tester.pumpAndSettle();
    expect(sentOrder?['customer_id'], 9);
    expect(sentOrder?['branch_id'], 3);
    expect(sentOrder?['items'], [
      {'product_id': 1, 'quantity': 6, 'price': 10},
    ]);
    expect(sentOrder?['operation_uuid'], isNotNull);
    expect(
      find.text('تم حفظ الطلبية ORD-261209-ABCDE بانتظار البضاعة.'),
      findsOne,
    );
    // The editor is ready for the next order.
    expect(find.text('اختر الزبون'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without internet the order waits on the device', (tester) async {
    await show(tester, const CustomerOrderEditor(user: user));
    await takeOrder(tester);
    serverUp = false;
    ApiClient.offline.value = true;
    await tester.tap(find.byKey(const Key('order-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('حُفظت الطلبية على الجهاز'), findsOne);
    final queued = await ApiClient.offlineStore!.pendingOperations();
    expect(queued.single['endpoint'], 'pos/customer-orders');
    expect(queued.single['payload']['customer_id'], 9);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ready order is turned into a sales invoice that closes it', (
    tester,
  ) async {
    await show(tester, const CustomerOrdersScreen(user: user));
    expect(find.text('1 جاهزة للتجهيز'), findsOne);
    expect(find.text('زبون التاجر'), findsOne);
    await tester.tap(find.byKey(const ValueKey('order-12')));
    await tester.pumpAndSettle();
    expect(find.text('متوفر'), findsOne);
    await tester.tap(find.byKey(const Key('order-convert')));
    await tester.pumpAndSettle();
    expect(
      find.text('تحويل الطلبية ORD-261209-ABCDE لفاتورة مبيعات'),
      findsOne,
    );
    final quantity = find.byKey(const ValueKey('sales-line-1-quantity'));
    expect(tester.widget<TextField>(quantity).controller!.text, '3');
    await tester.tap(find.byKey(const Key('sales-save')));
    await tester.pumpAndSettle();
    expect(sentInvoice?['customer_order_id'], 12);
    expect(sentInvoice?['customer_id'], 9);
    expect(sentInvoice?['items'][0]['price'], 9);
    expect(sentInvoice?['notes'], 'طلبية ORD-261209-ABCDE\nلون أزرق');
    // Back on the orders list.
    expect(find.text('الطلبيات'), findsOne);
    expect(
      find.text('تم تحويل الطلبية ORD-261209-ABCDE لفاتورة مبيعات.'),
      findsOne,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an open order is marked as being prepared', (tester) async {
    await show(tester, const CustomerOrdersScreen(user: user));
    await tester.tap(find.byKey(const ValueKey('order-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('order-processing')));
    await tester.pumpAndSettle();
    expect(sentStatus, 'processing');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '«فوترة المتوفر فقط» invoices what is in stock and shows what was invoiced',
    (tester) async {
      listed = [
        {
          ...ready,
          'status': 'waiting',
          'status_label': 'بانتظار البضاعة',
          'short_lines': 1,
          'available_lines': 1,
          'partly_invoiced': true,
          'invoices': [
            {'id': 30, 'invoice_number': 'A3-30'},
          ],
          'items': [
            {
              'product_id': 1,
              'name': 'إبريق شاي',
              'quantity': 10,
              'price': 9,
              'total': 90,
              'delivered': 2,
              'remaining': 8,
              'available': 4,
              'short': 4,
            },
          ],
        },
      ];
      await show(tester, const CustomerOrdersScreen(user: user));
      await tester.tap(find.byKey(const ValueKey('order-12')));
      await tester.pumpAndSettle();
      expect(find.text('فُوتر 2 — الباقي 8'), findsOne);
      expect(find.text('فواتيرها: A3-30'), findsOne);
      await tester.tap(find.byKey(const Key('order-convert-available')));
      await tester.pumpAndSettle();
      final quantity = find.byKey(const ValueKey('sales-line-1-quantity'));
      // Only the 4 in stock of the 8 left.
      expect(tester.widget<TextField>(quantity).controller!.text, '4');
      await tester.tap(find.byKey(const Key('sales-save')));
      await tester.pumpAndSettle();
      expect(sentInvoice?['customer_order_id'], 12);
      expect(sentInvoice?['items'][0]['quantity'], 4);
      expect(tester.takeException(), isNull);
    },
  );
}
