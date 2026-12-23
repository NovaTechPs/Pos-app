import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/services/invoice_pin.dart';
import 'package:waslapos_app/screens/invoice_status_screen.dart';
import 'package:waslapos_app/screens/wholesale_screen.dart';
import 'package:waslapos_app/screens/printer_settings_screen.dart';
import 'package:waslapos_app/screens/pos_shell.dart';
import 'package:waslapos_app/screens/returns_screen.dart';
import 'package:waslapos_app/screens/pos_screen.dart';
import 'package:waslapos_app/screens/wholesale_receipt_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/api_config.dart';
import 'package:waslapos_app/services/offline_store.dart';
import 'package:waslapos_app/widgets/phone_payment.dart';

/// Invoice actions live in the "إجراءات الفاتورة" menu.
Future<void> openMenu(WidgetTester tester, String item) async {
  await tester.ensureVisible(find.byTooltip('إجراءات الفاتورة'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('إجراءات الفاتورة'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

/// Phones list products only for what was typed, so search before tapping one.
Future<void> tapProduct(WidgetTester tester) async {
  const name = 'صنف تجريبي';
  final search = find.widgetWithText(TextField, 'ابحث عن صنف أو امسح الباركود');
  if (find.text(name).evaluate().isEmpty && search.evaluate().isNotEmpty) {
    await tester.ensureVisible(search.first);
    await tester.enterText(search.first, 'تجريبي');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text(name).first);
  await tester.tap(find.text(name).first);
}

/// Phone sales invoices type the payment in «تفاصيل الدفع», as the web POS on phones.
Future<void> enterPayment(WidgetTester tester, String value) async {
  await tester.tap(find.byKey(const Key('phone-payment-details')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('phone-paid-input')), value);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('phone-payment-apply')));
  await tester.pumpAndSettle();
}

/// What the «تفاصيل الدفع» row shows as paid.
double shownPayment(WidgetTester tester) =>
    tester.widget<PhonePaymentRow>(find.byType(PhonePaymentRow)).paid;

void main() {
  // The employee's code has its own tests (invoice_pin_test.dart).
  setUpAll(() => InvoicePin.skipForTests = true);
  tearDownAll(() => InvoicePin.skipForTests = false);
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{
    'id': 1,
    'tenant_id': 1,
    'branch_id': 1,
    'name': 'Cashier',
  };
  const customer = <String, dynamic>{
    'id': 1,
    'name': 'عميل تجريبي',
    'current_balance': 100,
  };
  const product = <String, dynamic>{
    'id': 1,
    'name': 'صنف تجريبي',
    'price': 10,
    'cost_price': 3,
    'stock_quantity': 20,
    'min_wholesale_quantity': 1,
    'barcode': '7290001',
  };
  Map<String, dynamic>? submitted;
  String? submittedPath;
  Uri? invoiceRequest;
  double customerBalance = 100;
  bool replaySubmittedPayment = false;
  bool wrongPayment = false;
  bool serverSkipsReceipt = false;
  final patches = <String>[];
  http.Response reply(Object data, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: {'content-type': 'application/json'},
  );
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    submitted = null;
    submittedPath = null;
    invoiceRequest = null;
    customerBalance = 100;
    replaySubmittedPayment = false;
    wrongPayment = false;
    serverSkipsReceipt = false;
    patches.clear();
    ApiClient.offline.value = false;
    ApiClient.sessionExpired.value = false;
    await ApiClient.saveSession(token: 'test', session: {'user': user});
    ApiClient.client = MockClient((request) async {
      if (request.method == 'PATCH') {
        patches.add(request.url.path);
        submittedPath = request.url.path;
        submitted = jsonDecode(request.body);
        final amount = (submitted!['amount'] as num).toDouble();
        customerBalance = 110 - amount;
        return reply({
          'order': {
            'id': 8,
            'invoice_number': 'W-8',
            'customer_id': submitted!['customer_id'],
            'total': 10,
            'paid_amount': amount > 10 ? 10 : amount,
            'collected_amount': amount,
            'current_balance': customerBalance,
            'party': {...customer, 'current_balance': customerBalance},
          },
          'voucher': {
            'id': 9,
            'party_id': submitted!['customer_id'],
            'amount': amount,
            'payment_method': submitted!['payment_method'],
            'payment_date': submitted!['payment_date'],
            'notes': submitted!['notes'],
            'party': {...customer, 'current_balance': customerBalance},
            'current_balance': customerBalance,
          },
        });
      }
      if (request.method == 'POST') {
        submittedPath = request.url.path;
        submitted = jsonDecode(request.body);
        if (request.url.path.endsWith('/receipts')) {
          customerBalance -= (submitted!['amount'] as num).toDouble();
          return reply({
            'voucher': {
              'id': 7,
              'voucher_number': 'RCP-7',
              'amount': submitted!['amount'],
              'party': {...customer, 'current_balance': customerBalance},
              'previous_balance':
                  customerBalance + (submitted!['amount'] as num),
              'current_balance': customerBalance,
            },
          }, 201);
        }
        final received = wrongPayment
            ? 919
            : (submitted!['paid_amount'] as num).toDouble();
        return reply({
          'order': {
            'id': 8,
            'invoice_number': 'W-8',
            'total': 10,
            'paid_amount': received > 10 ? 10 : received,
            'collected_amount': received,
            'previous_balance': 100,
            'current_balance': 110 - received,
            'party': {...customer, 'current_balance': 110 - received},
            if (!serverSkipsReceipt &&
                submitted!['customer_id'] != null &&
                received > 0)
              'linked_receipt': {
                'id': 9,
                'party_id': submitted!['customer_id'],
                'amount': received,
              },
            'items': [],
          },
        }, 201);
      }
      if (request.url.path.endsWith('/parties')) {
        return reply({
          'parties': [
            {...customer, 'current_balance': customerBalance},
            {
              'id': 2,
              'name': 'مورد تجريبي',
              'code': 'S00000001',
              'type': 'supplier',
              'current_balance': 50,
            },
          ],
        });
      }
      if (request.url.path.endsWith('/receipts')) {
        return reply({
          'voucher': {
            'id': 7,
            'party_id': 1,
            'voucher_number': 'RCP-7',
            'amount': 25,
            'payment_method': 'cash',
            'payment_date': '2026-11-08',
            'party': {...customer, 'current_balance': customerBalance},
            'previous_balance': customerBalance + 25,
            'current_balance': customerBalance,
          },
        });
      }
      if (request.url.path.endsWith('/sales/orders')) {
        return reply({
          'orders': {
            'data': [
              if (submittedPath?.endsWith('/pos/orders') == true)
                {'id': 8, 'invoice_number': 'W-8', 'total': 10, 'items': []},
            ],
            'last_page': 1,
          },
        });
      }
      if (request.url.path.endsWith('/invoice') ||
          request.url.path.endsWith('/pos/invoices')) {
        invoiceRequest = request.url;
        return reply({
          'order': {
            'id': 8,
            'invoice_number': 'W-8',
            'customer_id': 1,
            'total': 10,
            'paid_amount': replaySubmittedPayment
                ? (((submitted?['paid_amount']) as num?)?.clamp(0, 10))
                : 10,
            'collected_amount': replaySubmittedPayment
                ? (submitted?['paid_amount'])
                : 10,
            'linked_receipt': {
              'id': 9,
              'party_id': 1,
              'amount': replaySubmittedPayment
                  ? (submitted?['paid_amount'])
                  : 10,
              'payment_method': 'cash',
              'payment_date': '2026-11-08',
              'notes': 'سند الفاتورة',
              'party': {...customer, 'current_balance': customerBalance},
              'current_balance': customerBalance,
            },
            'items': [
              {
                'product_id': 1,
                'product': product,
                'quantity': 1,
                'unit_price': 10,
              },
            ],
          },
        });
      }
      return reply({
        'products': [product],
        'workspace_version': 1,
      });
    });
  });
  tearDown(() => ApiClient.client.close());

  for (final platform in [TargetPlatform.android]) {
    testWidgets('$platform starts at home and can close every department', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
      await tester.pumpAndSettle();
      expect(find.text('WaslaPOS'), findsOneWidget);
      expect(find.byType(WholesaleScreen), findsNothing);
      await tester.tap(find.text('فتح قسم'));
      await tester.pumpAndSettle();
      // Seven departments (with «طلبية جديدة» and «الطلبيات»), the eighteen management pages
      // and the updates page.
      expect(find.byType(PopupMenuItem<String>), findsNWidgets(26));
      expect(find.text('التحديثات'), findsWidgets);
      // In the menu and among the home page sections.
      expect(find.text('التقارير'), findsNWidgets(2));
      expect(find.text('إعدادات الطابعات'), findsNothing);
      expect(find.text('قائمة الزيارات'), findsNothing);
      expect(find.text('سجل الفواتير'), findsNothing);
      await tester.tap(find.text('فاتورة مبيعات').last);
      await tester.pumpAndSettle();
      expect(find.byType(WholesaleScreen), findsOneWidget);
      expect(
        tester
            .widget<WholesaleScreen>(find.byType(WholesaleScreen))
            .salesInvoice,
        isTrue,
      );
      expect(find.byType(PosScreen), findsNothing);
      await tester.tap(find.byTooltip('إغلاق فاتورة مبيعات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(find.byType(WholesaleScreen), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق فاتورة مبيعات'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إغلاق التبويب'));
      await tester.pumpAndSettle();
      expect(find.text('WaslaPOS'), findsOneWidget);
      await tester.tap(find.text('سند قبض مستقل'));
      await tester.pumpAndSettle();
      expect(find.byType(WholesaleReceiptScreen), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق سند قبض مستقل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إغلاق التبويب'));
      await tester.pumpAndSettle();
      expect(find.text('WaslaPOS'), findsOneWidget);
      await tester.tap(find.text('حالة الفواتير'));
      await tester.pumpAndSettle();
      expect(find.byType(InvoiceStatusScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant({platform}));
  }

  testWidgets('Android keeps the printer settings out of its departments', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
    await tester.pumpAndSettle();
    expect(find.text('إعدادات الطابعات'), findsNothing);
    await tester.tap(find.text('فتح قسم'));
    await tester.pumpAndSettle();
    expect(find.text('إعدادات الطابعات'), findsNothing);
    expect(find.byType(PrinterSettingsScreen), findsNothing);
    // Sales returns open from the phone too (menu and home page).
    expect(find.text('مرتجعات المبيعات'), findsWidgets);
    await tester.tap(find.text('مرتجعات المبيعات').last);
    await tester.pumpAndSettle();
    expect(find.byType(ReturnsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('Android starts wholesale and supplier can be selected by code', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فاتورة مبيعات'));
    await tester.pumpAndSettle();
    expect(find.byType(WholesaleScreen), findsOneWidget);
    expect(find.byType(PosScreen), findsNothing);
    await tester.tap(find.text('عميل نقدي / عابر'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'بحث بالاسم أو الرمز أو الهاتف'),
      'S00000001',
    );
    await tester.pumpAndSettle();
    expect(find.text('عميل تجريبي'), findsNothing);
    await tester.tap(find.text('مورد تجريبي'));
    await tester.pumpAndSettle();
    // ✕ undoes a customer picked by mistake and returns the sale to cash.
    expect(find.byKey(const Key('customer-picker-clear')), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-picker-clear')));
    await tester.pumpAndSettle();
    expect(find.text('عميل نقدي / عابر'), findsOneWidget);
    expect(find.byKey(const Key('customer-picker-clear')), findsNothing);
    await tester.tap(find.text('عميل نقدي / عابر'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'بحث بالاسم أو الرمز أو الهاتف'),
      'S00000001',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('مورد تجريبي'));
    await tester.pumpAndSettle();
    await tapProduct(tester);
    await tester.pumpAndSettle();
    if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
    }
    await enterPayment(tester, '0');
    await tester.tap(find.byKey(const Key('phone-save')));
    await tester.pumpAndSettle();
    expect(submitted?['customer_id'], 2);
    expect(submittedPath, endsWith('/pos/orders'));
    expect(submitted?['total_amount'], 10);
    expect(submitted?['paid_amount'], 0);
    // The new empty invoice on the phone starts without the customer.
    expect(find.text('0 أصناف'), findsOneWidget);
    expect(find.text('مورد تجريبي'), findsNothing);
    expect(find.text('عميل نقدي / عابر'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final width in [320.0, 1024.0]) {
    testWidgets('wholesale layout and save work at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: WholesaleScreen(user: user)),
      );
      await tester.pumpAndSettle();
      final sections = [
        'wholesale-customer-section',
        'wholesale-products-section',
        'wholesale-cart-section',
        'wholesale-summary-section',
        'wholesale-payment-section',
      ];
      final positions = sections
          .map((key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy)
          .toList();
      for (var index = 1; index < positions.length; index++) {
        expect(positions[index], greaterThan(positions[index - 1]));
      }
      await tapProduct(tester);
      await tester.pumpAndSettle();
      if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('حفظ'));
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }
      final discount = find.widgetWithText(TextField, 'الخصم');
      await tester.ensureVisible(discount);
      await tester.enterText(discount, '1');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(TextField, 'الدفعة'));
      await tester.enterText(find.widgetWithText(TextField, 'الدفعة'), '9');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('حفظ الفاتورة'));
      await tester.tap(find.text('حفظ الفاتورة'));
      await tester.pumpAndSettle();
      expect(submitted?['items'][0]['price'], 10);
      expect(submittedPath, endsWith('/wholesale/orders'));
      expect(submitted?['paid_amount'], 9);
      expect(submitted?['discount_amount'], 1);
      expect(submitted?['operation_uuid'], isNotEmpty);
      expect(find.text('0 أصناف'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('wide Windows lays wholesale out like the web page and saves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user)),
    );
    await tester.pumpAndSettle();
    // The products sit beside the invoice (on the right in Arabic), as on the web.
    final products = tester.getRect(
      find.byKey(const ValueKey('wholesale-products-section')),
    );
    final cart = tester.getRect(
      find.byKey(const ValueKey('wholesale-cart-section')),
    );
    expect(products.left, greaterThan(cart.right));
    expect(find.text('فاتورة مبيعات جملة'), findsOneWidget);
    expect(find.text('ابدأ بالبحث عن صنف أو امسح الباركود.'), findsOneWidget);
    for (final key in [
      'wholesale-customer-section',
      'wholesale-cart-section',
      'wholesale-summary-section',
      'wholesale-payment-section',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }
    await tester.enterText(find.byKey(const Key('wholesale-search')), 'تجريبي');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('سعر الجملة'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('wholesale-product-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wholesale-discount')), '1');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('wholesale-total'))).data,
      '9.00 ₪',
    );
    // «كامل» pays the whole net amount; nothing stays on the account.
    await tester.tap(find.text('كامل'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('wholesale-remaining'))).data,
      '0.00 ₪',
    );
    await tester.ensureVisible(find.byKey(const Key('wholesale-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('wholesale-save')));
    await tester.pumpAndSettle();
    expect(submittedPath, endsWith('/wholesale/orders'));
    expect(submitted?['items'][0]['price'], 10);
    expect(submitted?['paid_amount'], 9);
    expect(submitted?['discount_amount'], 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('a phone barcode scan opens the add window with quantity first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user)),
    );
    await tester.pumpAndSettle();
    final search = find.widgetWithText(
      TextField,
      'ابحث عن صنف أو امسح الباركود',
    );
    await tester.enterText(search, '7290001');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('إضافة إلى الفاتورة'), findsOneWidget);
    final quantity = find.byKey(const Key('add-product-quantity'));
    final price = find.byKey(const Key('add-product-price'));
    // Quantity sits above the price and has the focus.
    expect(
      tester.getTopLeft(quantity).dy,
      lessThan(tester.getTopLeft(price).dy),
    );
    final quantityField = tester.widget<EditableText>(
      find.descendant(of: quantity, matching: find.byType(EditableText)),
    );
    expect(quantityField.focusNode.hasFocus, isTrue);
    await tester.enterText(quantity, '3');
    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('إضافة إلى الفاتورة'), findsNothing);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.ensureVisible(find.widgetWithText(TextField, 'الدفعة'));
    await tester.enterText(find.widgetWithText(TextField, 'الدفعة'), '30');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('حفظ الفاتورة'));
    await tester.tap(find.text('حفظ الفاتورة'));
    await tester.pumpAndSettle();
    expect(submitted?['items'][0]['quantity'], 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'customer payment preselects customer and preserves the wholesale cart',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: WholesaleScreen(user: user)),
      );
      await tester.pumpAndSettle();
      await tapProduct(tester);
      await tester.pumpAndSettle();
      if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('حفظ'));
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('عميل نقدي / عابر'));
      await tester.tap(find.text('عميل نقدي / عابر'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل تجريبي').last);
      await tester.pumpAndSettle();
      await openMenu(tester, 'سند قبض مستقل');
      await tester.pumpAndSettle();
      expect(find.byType(WholesaleReceiptScreen), findsOneWidget);
      expect(find.text('عميل تجريبي'), findsWidgets);
      final amount = find.widgetWithText(TextField, 'المبلغ المقبوض');
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '25');
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(submitted?['customer_id'], 1);
      expect(submitted?['amount'], 25);
      expect(submitted?['payment_method'], 'cash');
      expect(submittedPath, endsWith('/wholesale/receipts'));
      // After saving, the screen is ready for a new receipt; the saved one opens from «آخر سند».
      expect(find.text('الرصيد بعد القبض: 75.00'), findsNothing);
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 أصناف'), findsOneWidget);
      expect(find.textContaining('75.00'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'invoice screen opens a standalone receipt without a selected customer',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: WholesaleScreen(user: user, salesInvoice: true),
        ),
      );
      await tester.pumpAndSettle();

      await openMenu(tester, 'سند قبض مستقل');
      await tester.pumpAndSettle();

      expect(find.byType(WholesaleReceiptScreen), findsOneWidget);
      expect(find.text('سند قبض مستقل'), findsOneWidget);
      expect(find.text('عميل نقدي'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'رقم السند'), findsNothing);
    },
  );

  testWidgets('server payment mismatch is shown without resubmitting', (
    tester,
  ) async {
    wrongPayment = true;
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user, salesInvoice: true)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل نقدي / عابر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل تجريبي').last);
    await tester.pumpAndSettle();
    await tapProduct(tester);
    await tester.pumpAndSettle();
    if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('حفظ الفاتورة'));
    await tester.tap(find.text('حفظ الفاتورة'));
    await tester.pumpAndSettle();
    expect(submitted?['paid_amount'], 0);
    expect(find.text('اختلاف في الدفعة المسجلة'), findsOneWidget);
    await tester.tap(find.text('فهمت'));
    await tester.pumpAndSettle();
    expect(find.text('0 أصناف'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final paid in [0, 5, 10]) {
    testWidgets('sales invoice preserves payment $paid when reopened', (
      tester,
    ) async {
      replaySubmittedPayment = true;
      await tester.pumpWidget(
        const MaterialApp(
          home: WholesaleScreen(user: user, salesInvoice: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل نقدي / عابر'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل تجريبي').last);
      await tester.pumpAndSettle();
      await tapProduct(tester);
      await tester.pumpAndSettle();
      if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('حفظ'));
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }
      if (paid != 0) await enterPayment(tester, '$paid');
      await tester.tap(find.byKey(const Key('phone-save')));
      await tester.pumpAndSettle();
      expect(submitted?['paid_amount'], paid);
      await openMenu(tester, 'آخر فاتورة');
      await tester.pumpAndSettle();
      expect(shownPayment(tester), paid);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('customer overpayment is sent and restored when reopening', (
    tester,
  ) async {
    replaySubmittedPayment = true;
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user, salesInvoice: true)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل نقدي / عابر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل تجريبي').last);
    await tester.pumpAndSettle();
    await tapProduct(tester);
    await tester.pumpAndSettle();
    if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
    }
    await enterPayment(tester, '15');
    expect(
      find.text('الزيادة 5.00 تسدد الرصيد أو تصبح رصيداً للعميل'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('phone-save')));
    await tester.pumpAndSettle();
    expect(submitted?['paid_amount'], 15);
    await openMenu(tester, 'آخر فاتورة');
    await tester.pumpAndSettle();
    expect(shownPayment(tester), 15);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  for (final skipped in [false, true]) {
    testWidgets('the invoice payment is saved as its linked receipt '
        '(server ${skipped ? 'skips' : 'creates'} the receipt)', (
      tester,
    ) async {
      serverSkipsReceipt = skipped;
      await tester.pumpWidget(
        const MaterialApp(
          home: WholesaleScreen(user: user, salesInvoice: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل نقدي / عابر'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل تجريبي').last);
      await tester.pumpAndSettle();
      await tapProduct(tester);
      await tester.pumpAndSettle();
      if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('حفظ'));
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }
      await enterPayment(tester, '7');
      await tester.tap(find.byKey(const Key('phone-save')));
      await tester.pumpAndSettle();
      if (skipped) {
        expect(patches, [endsWith('/pos/invoices/8/receipt')]);
        expect(submitted?['amount'], 7);
        expect(submitted?['customer_id'], 1);
      } else {
        expect(patches, isEmpty);
        expect(submitted?['paid_amount'], 7);
      }
      // The phone sales invoice starts the next one without the customer.
      expect(find.text('عميل نقدي / عابر'), findsOneWidget);
      expect(find.text('عميل تجريبي'), findsNothing);
      expect(find.text('اختلاف في الدفعة المسجلة'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a previous invoice opens only with the employee code', (
    tester,
  ) async {
    InvoicePin.skipForTests = false;
    addTearDown(() => InvoicePin.skipForTests = true);
    await InvoicePin.remember(user, {
      'salt': 's',
      'hash': InvoicePin.hash('s', '2468'),
    });
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user, salesInvoice: true)),
    );
    await tester.pumpAndSettle();
    await openMenu(tester, 'آخر فاتورة');
    await tester.pumpAndSettle();
    expect(find.text('الفواتير السابقة'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('invoice-pin')), '1111');
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء').last);
    await tester.pumpAndSettle();
    expect(find.text('فاتورة W-8'), findsNothing);
    await openMenu(tester, 'آخر فاتورة');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('invoice-pin')), '2468');
    await tester.pumpAndSettle();
    expect(find.text('فاتورة W-8'), findsOneWidget);
    // Moving between previous invoices does not ask again.
    expect(find.text('الفواتير السابقة'), findsNothing);
    await InvoicePin.remember(user, null);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('sales invoices browse and edit through the sales API', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user, salesInvoice: true)),
    );
    await tester.pumpAndSettle();
    await openMenu(tester, 'آخر فاتورة');
    await tester.pumpAndSettle();
    expect(find.text('فاتورة W-8'), findsOneWidget);
    expect(invoiceRequest?.path, endsWith('/pos/invoices'));
    // As the web POS on phones, a saved invoice's bar button reads «تعديل الفاتورة».
    final save = find.byKey(const Key('phone-save'));
    expect(
      find.descendant(of: save, matching: find.text('تعديل الفاتورة')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('wholesale-price-1')))
          .enabled,
      isFalse,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: save, matching: find.text('حفظ الفاتورة')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('wholesale-price-1')))
          .enabled,
      isTrue,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(submittedPath, endsWith('/pos/orders'));
    expect(submitted?['invoice_id'], 8);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('linked invoice receipt is edited only from its dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user, salesInvoice: true)),
    );
    await tester.pumpAndSettle();
    await openMenu(tester, 'آخر فاتورة');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('phone-payment-details')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('phone-paid-input')))
          .enabled,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('phone-payment-apply')));
    await tester.pumpAndSettle();
    await openMenu(tester, 'تعديل سند الفاتورة');
    await tester.pumpAndSettle();
    expect(find.text('تعديل سند الفاتورة'), findsOneWidget);

    final receiptAmount = find.widgetWithText(TextField, 'قيمة السند');
    await tester.enterText(receiptAmount, '15');
    await tester.tap(find.text('حفظ السند'));
    await tester.pumpAndSettle();

    expect(submittedPath, endsWith('/pos/invoices/8/receipt'));
    expect(submitted?['amount'], 15);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      tester.widget<InkWell>(find.byKey(const Key('phone-save'))).onTap,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets('wholesale price and quantity are edited separately inline', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user)),
    );
    await tester.pumpAndSettle();
    await tapProduct(tester);
    await tester.pumpAndSettle();
    if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
    }
    final price = find.byKey(const ValueKey('wholesale-price-1'));
    final quantity = find.byKey(const ValueKey('wholesale-quantity-1'));
    await tester.ensureVisible(price);
    await tester.enterText(price, '12.5');
    await tester.pumpAndSettle();
    await tester.enterText(quantity, '2.5');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('31.25'), findsWidgets);
    await tester.ensureVisible(find.widgetWithText(TextField, 'الدفعة'));
    await tester.enterText(find.widgetWithText(TextField, 'الدفعة'), '31.25');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('حفظ الفاتورة'));
    await tester.tap(find.text('حفظ الفاتورة'));
    await tester.pumpAndSettle();
    expect(submitted?['items'][0]['price'], 12.5);
    expect(submitted?['items'][0]['quantity'], 2.5);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'payment and method share a row and notes are edited in a popup',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: WholesaleScreen(user: user)),
      );
      await tester.pumpAndSettle();
      await tapProduct(tester);
      await tester.pumpAndSettle();
      if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('حفظ'));
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }
      final paid = find.widgetWithText(TextField, 'الدفعة');
      final method = find.byType(DropdownButtonFormField<String>);
      final notes = find.byKey(const Key('wholesale-notes-button'));
      await tester.ensureVisible(paid);
      await tester.pumpAndSettle();
      // One row: «الدفعة», «طريقة الدفع» and the notes button.
      final row = tester.getCenter(paid).dy;
      expect((tester.getCenter(method.last).dy - row).abs(), lessThan(12));
      expect((tester.getCenter(notes).dy - row).abs(), lessThan(12));
      expect(find.widgetWithText(TextField, 'ملاحظات'), findsNothing);

      // «إلغاء» keeps the notes as they were.
      await tester.tap(notes);
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('wholesale-notes-field'));
      await tester.enterText(field, 'لا تحفظ');
      await tester.tap(find.text('إلغاء'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('wholesale-notes-preview')),
        findsNothing,
      );

      // «حفظ» stores them, shows them and sends them with the invoice.
      await tester.ensureVisible(notes);
      await tester.pumpAndSettle();
      await tester.tap(notes);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'تسليم بعد الظهر');
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('ملاحظات: تسليم بعد الظهر'), findsOneWidget);
      await tester.enterText(paid, '10');
      await tester.pumpAndSettle();
      // Paid by card for this invoice only.
      await tester.ensureVisible(method.last);
      await tester.tap(method.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('بطاقة').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('حفظ الفاتورة'));
      await tester.tap(find.text('حفظ الفاتورة'));
      await tester.pumpAndSettle();
      expect(submitted?['notes'], 'تسليم بعد الظهر');
      expect(submitted?['payment_method'], 'card');
      // The next invoice starts as cash again.
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(method.last)
            .initialValue,
        'cash',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a price below cost shows a red notice once per line', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user)),
    );
    await tester.pumpAndSettle();
    await tapProduct(tester);
    await tester.pumpAndSettle();
    if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
    }
    const notice = ValueKey('wholesale-below-cost-notice');
    const snack = ValueKey('wholesale-below-cost-snack');
    expect(find.byKey(notice), findsNothing);
    final price = find.byKey(const ValueKey('wholesale-price-1'));
    await tester.ensureVisible(price);
    // Cost is 3: selling at 2 warns.
    await tester.enterText(price, '2');
    await tester.pump();
    expect(find.byKey(notice), findsOneWidget);
    expect(find.byKey(snack), findsOneWidget);
    expect(
      find.textContaining('⚠ بيع أقل من التكلفة: صنف تجريبي'),
      findsWidgets,
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(snack), findsNothing);
    // Another price still under cost does not alarm again.
    await tester.enterText(price, '2.5');
    await tester.pump();
    expect(find.byKey(snack), findsNothing);
    expect(find.byKey(notice), findsOneWidget);
    // Back above cost clears the notice.
    await tester.enterText(price, '10');
    await tester.pumpAndSettle();
    expect(find.byKey(notice), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'invalid inline edits cannot save the previous valid cart values',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: WholesaleScreen(user: user)),
      );
      await tester.pumpAndSettle();
      await tapProduct(tester);
      await tester.pumpAndSettle();
      if (find.text('إضافة إلى الفاتورة').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('حفظ'));
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();
      }
      final price = find.byKey(const ValueKey('wholesale-price-1'));
      await tester.ensureVisible(price);
      await tester.enterText(price, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('حفظ الفاتورة'));
      await tester.tap(find.text('حفظ الفاتورة'));
      await tester.pumpAndSettle();
      expect(submitted, isNull);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(price);
      await tester.enterText(price, '10');
      await tester.pumpAndSettle();
      final quantity = find.byKey(const ValueKey('wholesale-quantity-1'));
      await tester.enterText(quantity, '21');
      await tester.pumpAndSettle();
      expect(find.text('المتوفر 20'), findsOneWidget);
      await tester.ensureVisible(find.text('حفظ الفاتورة'));
      await tester.tap(find.text('حفظ الفاتورة'));
      await tester.pumpAndSettle();
      expect(submitted, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'receipt saves through durable checkout without displaying its server number',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: WholesaleReceiptScreen(user: user, customers: [customer]),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل نقدي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل تجريبي'));
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextField, 'المبلغ المقبوض');
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '25');
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(submitted?['amount'], 25);
      expect(submitted?['payment_method'], 'cash');
      expect(submittedPath, endsWith('/wholesale/receipts'));
      // After saving, the screen is ready for a new receipt; the saved one opens from «آخر سند».
      expect(find.text('الرصيد بعد القبض: 75.00'), findsNothing);
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      expect(submitted?['customer_id'], 1);
      expect(submitted?['operation_uuid'], isNotEmpty);
      expect(find.text('RCP-7'), findsNothing);
      await tester.ensureVisible(find.text('آخر سند'));
      await tester.tap(find.text('آخر سند'));
      await tester.pumpAndSettle();
      expect(find.text('الرصيد بعد القبض: 75.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('standalone receipt loads customers without an invoice', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleReceiptScreen(user: user)),
    );
    await tester.pumpAndSettle();

    expect(find.text('سند قبض مستقل'), findsOneWidget);
    expect(
      find.text('سجّل قبضًا على حساب قديم للعميل دون ربطه بأي فاتورة.'),
      findsOneWidget,
    );
    await tester.tap(find.text('عميل نقدي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل تجريبي'));
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextField, 'المبلغ المقبوض');
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '190');
    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(submittedPath, endsWith('/wholesale/receipts'));
    expect(submitted?['customer_id'], 1);
    expect(submitted?['amount'], 190);
    expect(submitted?['receipt_id'], isNull);
  });
  testWidgets('confirmed checkout never resurrects its draft after a crash', (
    tester,
  ) async {
    final scope = '${ApiConfig.baseUrl}|1|1|1|wholesale';
    await OfflineStore('$scope-draft').saveDraft(1, {
      'draft_uuid': 'draft-1',
      'items': [
        {...product, 'quantity': 1},
      ],
    });
    await const FlutterSecureStorage().write(
      key: 'wasla_checkout_${Uri.encodeComponent(scope)}',
      value: jsonEncode({
        'status': 'confirmed',
        'payload': {'draft_uuid': 'draft-1'},
        'order': {'id': 8},
      }),
    );
    await tester.pumpWidget(
      const MaterialApp(home: WholesaleScreen(user: user)),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 أصناف'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'uncertain checkout preserves its draft and locks new financial writes',
    (tester) async {
      final scope = '${ApiConfig.baseUrl}|1|1|1|wholesale';
      await OfflineStore('$scope-draft').saveDraft(1, {
        'draft_uuid': 'draft-1',
        'items': [
          {...product, 'quantity': 1},
        ],
      });
      await const FlutterSecureStorage().write(
        key: 'wasla_checkout_${Uri.encodeComponent(scope)}',
        value: jsonEncode({
          'status': 'uncertain',
          'payload': {'draft_uuid': 'draft-1', 'operation_uuid': 'unknown'},
        }),
      );
      await tester.pumpWidget(
        const MaterialApp(home: WholesaleScreen(user: user)),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 أصناف'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'حفظ الفاتورة'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  test('an offline invoice prints product names, not «صنف»', () {
    // A queued invoice carries only the payload lines sent to the server.
    final lines = WholesaleScreen.receiptLines(
      {
        'items': [
          {'product_id': 1, 'quantity': 10, 'price': 3},
          {'product_id': '2', 'quantity': 10, 'price': 3.5},
          {'product_id': 99, 'quantity': 1, 'price': 1},
        ],
      },
      [
        {'id': 1, 'name': 'عصا خشب قصير'},
        {'id': 2, 'name': 'ابريق عصير', 'unit': 'قطعة'},
      ],
    );
    expect(lines.map((line) => line['name']), [
      'عصا خشب قصير',
      'ابريق عصير',
      'صنف',
    ]);
    expect(lines[1]['unit'], 'قطعة');
    expect(lines[1]['price'], 3.5);
  });
}
