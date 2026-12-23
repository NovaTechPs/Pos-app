import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/services/invoice_pin.dart';
import 'package:waslapos_app/services/pdf_theme.dart';
import 'package:waslapos_app/widgets/missing_barcode_dialog.dart';
import 'package:waslapos_app/screens/pos_screen.dart';
import 'package:waslapos_app/screens/pos_shell.dart';
import 'package:waslapos_app/screens/printer_settings_screen.dart';
import 'package:waslapos_app/widgets/pos_workspace.dart';
import 'package:waslapos_app/widgets/checkout_loading_overlay.dart';
import 'package:waslapos_app/screens/dashboard_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/background_json.dart';
import 'package:waslapos_app/services/api_config.dart';
import 'package:waslapos_app/services/checkout_service.dart';
import 'package:waslapos_app/services/network_status.dart';

class TestNetworkStatus implements NetworkStatusSource {
  final controller = StreamController<bool>.broadcast();
  @override
  Future<bool> get available async => true;
  @override
  Stream<bool> get changes => controller.stream;
}

void testDesktopWidgets(String description, WidgetTesterCallback callback) {
  testWidgets(
    description,
    callback,
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}

void main() {
  // The employee's code has its own tests (invoice_pin_test.dart).
  setUpAll(() => InvoicePin.skipForTests = true);
  tearDownAll(() => InvoicePin.skipForTests = false);
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(() => ApiClient.client.close());

  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 1};
  http.Response response(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  void mockServer({
    void Function(Map<String, dynamic>)? onHold,
    bool lineContract = false,
    int catalogSize = 2,
    String? costPrice,
    bool? canSellBelowCost,
    double? localStock,
    double? sharedStock,
    String Function()? catalogName,
    String Function()? customerName,
    void Function(http.Request)? onRequest,
    Future<http.Response> Function(Map<String, dynamic>)? onSale,
    Future<http.Response> Function(Map<String, dynamic>)? onBarcode,
    bool Function()? hasAddedBarcode,
    List<dynamic> Function()? heldOrders,
    Map<String, dynamic>? Function(http.Request)? savedInvoice,
    List<Map<String, dynamic>> extraCustomers = const [],
    Future<void> Function(http.Request)? beforeProducts,
    void Function(Map<String, dynamic>)? onProductUpdate,
    void Function(Map<String, dynamic>)? onQuote,
  }) {
    ApiClient.client = MockClient((request) async {
      onRequest?.call(request);
      if (request.url.path.endsWith('/shifts/active')) {
        return response({
          'active_shift': {'id': 1, 'opening_cash': 0},
          'offline_contract_version': 1,
        });
      }
      if (request.url.path.endsWith('/theme')) {
        return response({'theme': 'blue'});
      }
      if (request.url.path.endsWith('/customers')) {
        return response({
          'customers': [
            {'id': 5, 'name': customerName?.call() ?? 'عميل مسجل'},
            ...extraCustomers,
          ],
        });
      }
      if (request.url.path.endsWith('/pos/products')) {
        await beforeProducts?.call(request);
        return response({
          if (lineContract) 'pos_line_contract_version': 2,
          'can_sell_below_cost': ?canSellBelowCost,
          'offline_contract_version': 1,
          'categories': [
            {
              'id': 1,
              'name': 'عام',
              'products': [
                {
                  'id': 1,
                  'stock_quantity': ?localStock,
                  'shared_stock_quantity': ?sharedStock,
                  'name': catalogName?.call() ?? 'قهوة',
                  'barcode': '00123',
                  'cost_price': ?costPrice,
                  if (hasAddedBarcode?.call() == true) 'barcodes': ['00AbC'],
                  'pricing_branch_id':
                      request.url.queryParameters['customer_id'] == '5' ? 2 : 1,
                  'branches': [
                    {
                      'id': request.url.queryParameters['customer_id'] == '5'
                          ? 2
                          : 1,
                      'pivot': {
                        'retail_price':
                            request.url.queryParameters['customer_id'] == '5'
                            ? '12.00'
                            : '10.00',
                      },
                    },
                  ],
                },
                {
                  'id': 2,
                  'name': 'صنف بلا سعر',
                  'barcode': '00999',
                  'branches': [],
                },
                for (var i = 3; i <= catalogSize; i++)
                  {
                    'id': i,
                    'name': 'صنف $i',
                    'barcode': 'ITEM$i',
                    'retail_price': 10,
                  },
              ],
            },
          ],
        });
      }
      if (request.url.path.endsWith('/pos/products/1/edit')) {
        return response({
          'product': {
            'id': 1,
            'name': 'قهوة',
            'cost_price': '2.00',
            'show_in_website': true,
            'barcodes': ['00123'],
          },
          'branch_id': 1,
          'branches': [
            {
              'id': 1,
              'name': 'الرئيسي',
              'current': true,
              'editable': true,
              'retail_price': '10.00',
              'wholesale_price': '0.00',
              'min_wholesale_quantity': 1,
            },
          ],
          'stock_quantity': 3,
          'alert_quantity': 5,
          'can_adjust_stock': true,
          'offers': [],
          'categories': [],
          'web_categories': [],
        });
      }
      if (request.url.path.endsWith('/pos/products/1') &&
          request.method == 'PUT') {
        final body = Map<String, dynamic>.from(jsonDecode(request.body));
        onProductUpdate?.call(body);
        return response({
          'product': {'id': 1, 'name': body['name']},
        });
      }
      if (request.url.path.endsWith('/pos/customer-orders') &&
          request.method == 'POST') {
        onQuote?.call(Map<String, dynamic>.from(jsonDecode(request.body)));
        return response({
          'order': {'id': 30, 'reference': 'ORD-30', 'status': 'waiting'},
        }, 201);
      }
      if (request.url.path.endsWith('/pos/orders') && onSale != null) {
        return onSale(Map<String, dynamic>.from(jsonDecode(request.body)));
      }
      if (request.url.path.endsWith('/pos/product-barcodes') &&
          onBarcode != null) {
        return onBarcode(Map<String, dynamic>.from(jsonDecode(request.body)));
      }
      if (request.url.path.endsWith('/pos/held') && request.method == 'GET') {
        return response({'orders': heldOrders?.call() ?? []});
      }
      if (request.url.path.endsWith('/pos/held')) {
        final body = Map<String, dynamic>.from(jsonDecode(request.body));
        onHold?.call(body);
        return response({
          'message': 'تم التعليق',
          'order': {'id': 12, 'invoice_number': 'HOLD-12'},
        }, 201);
      }
      if (request.url.path.endsWith('/pos/invoices') && savedInvoice != null) {
        final order = savedInvoice(request);
        return order == null
            ? response({'message': 'لا توجد فاتورة'}, 404)
            : response({'order': order});
      }
      return response({'message': 'unexpected request'}, 500);
    });
  }

  Future<void> confirmHold(WidgetTester tester, {String? note}) async {
    expect(find.text('ملاحظة الفاتورة المعلقة'), findsOneWidget);
    if (note != null) {
      await tester.enterText(find.byKey(const Key('pos-hold-notes')), note);
    }
    await tester.tap(find.text('تعليق الفاتورة'));
    await tester.pumpAndSettle();
  }

  testDesktopWidgets(
    'shared stock is visible on product selection and cart remaining',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.initialize();
      mockServer(localStock: 2, sharedStock: 12);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      expect(find.text('2 / 12'), findsWidgets);
      for (var index = 0; index < 3; index++) {
        await tester.tap(find.byKey(const ValueKey('pos-product-0')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('0 / 9'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testDesktopWidgets(
    'a 10000-product catalog stays lazy and repeated product taps never fetch data',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.initialize();
      // The fake test clock never delivers background-isolate results.
      BackgroundJson.enabled = false;
      addTearDown(() => BackgroundJson.enabled = true);
      var requests = 0;
      mockServer(catalogSize: 10000, onRequest: (_) => requests++);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await groupSimilarItems(tester);
      final initialRequests = requests;
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).products,
        hasLength(10000),
      );
      final cards = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith('pos-product-'),
      );
      expect(cards.evaluate().length, lessThan(80));
      for (var i = 0; i < 8; i++) {
        await tester.tap(find.byKey(const ValueKey('pos-product-0')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['quantity'], 8);
      expect(requests, initialRequests);
      expect(cards.evaluate().length, lessThan(80));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testDesktopWidgets(
    'catalog search focuses while background requests are stalled',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.initialize();
      ApiClient.offline.value = false;
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final server = ApiClient.client;
      final gate = Completer<void>();
      ApiClient.client = MockClient((request) async {
        await gate.future;
        return server.get(request.url, headers: request.headers);
      });
      await tester.tap(find.byKey(const Key('pos-tool-الأصناف')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Dialog), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('pos-catalog-search')))
            .focusNode!
            .hasFocus,
        isTrue,
      );
      expect(find.text('قهوة'), findsWidgets);
      gate.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      server.close();
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'gift picker adds a separate gift from an empty invoice and saves it with a paid duplicate',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? payload;
      mockServer(lineContract: true, onHold: (body) => payload = body);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إضافة هدية'));
      await tester.pumpAndSettle();
      expect(find.text('اختر صنف الهدية — بدون مقابل'), findsOneWidget);
      await tester.tap(find.text('قهوة').last);
      await tester.pumpAndSettle();
      var workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['gift'], true);
      expect(workspace.total, 0);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.length, 2);
      expect(workspace.total, 10);
      workspace.onHold();
      await tester.pumpAndSettle();
      await confirmHold(tester);
      final items = payload!['items'] as List;
      expect(items[0]['is_gift'], true);
      expect(items[0]['price'], 0);
      expect(items[1]['is_gift'], false);
      expect(items[1]['price'], 10);
    },
  );

  testDesktopWidgets(
    'desktop arrows edit cart fields and select RTL products like the web',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(lineContract: true);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await groupSimilarItems(tester);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-barcode-input')));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      TextField field(int column) => tester.widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey('pos-cart-0-$column')),
          matching: find.byType(TextField),
        ),
      );
      expect(field(0).focusNode!.hasFocus, true);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('pos-cart-0-0')),
          matching: find.byType(TextField),
        ),
        '2.5',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(field(1).focusNode!.hasFocus, true);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('pos-cart-0-1')),
          matching: find.byType(TextField),
        ),
        '8',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(field(2).focusNode!.hasFocus, true);
      expect(tester.widget<PosWorkspace>(find.byType(PosWorkspace)).total, 20);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('pos-cart-0-2')),
          matching: find.byType(TextField),
        ),
        '25',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PosWorkspace>(find.byType(PosWorkspace))
            .barcodeFocus
            .hasFocus,
        true,
      );
      expect(tester.widget<PosWorkspace>(find.byType(PosWorkspace)).total, 25);
      await tester.tap(find.byKey(const Key('pos-catalog-search')));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PosWorkspace>(find.byType(PosWorkspace))
            .cart
            .single['quantity'],
        3.5,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'an idle desktop POS keeps the barcode focus through the automatic sync',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(lineContract: true);
      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(user: user, networkStatus: TestNetworkStatus()),
        ),
      );
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace().barcodeFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(workspace().barcodeFocus.hasFocus, isTrue);
      // Offline: every 10 seconds the POS also probes the server and refreshes on reconnect.
      ApiClient.offline.value = true;
      addTearDown(() => ApiClient.offline.value = false);
      // The automatic sync runs every 10 seconds; leave the screen idle for three runs.
      for (var second = 0; second < 30; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(
        workspace().barcodeFocus.hasFocus,
        isTrue,
        reason: 'focus is on ${FocusManager.instance.primaryFocus}',
      );
      // Focus drifting to nothing comes back to the barcode within one sync tick.
      workspace().barcodeFocus.unfocus();
      await tester.pump();
      expect(workspace().barcodeFocus.hasFocus, isFalse);
      for (var second = 0; second < 11; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(workspace().barcodeFocus.hasFocus, isTrue);
    },
  );

  testDesktopWidgets(
    'a scan typed while no field has focus still reaches the barcode field',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(lineContract: true);
      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(user: user, networkStatus: TestNetworkStatus()),
        ),
      );
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace().barcodeFocus.unfocus();
      await tester.pump();
      expect(workspace().barcodeFocus.hasFocus, isFalse);
      final barcode = find.byKey(const Key('pos-barcode-input'));
      // The whole scan is collected without moving the focus mid-code, so no digit is lost.
      for (final (key, digit) in [
        (LogicalKeyboardKey.digit0, '0'),
        (LogicalKeyboardKey.digit0, '0'),
        (LogicalKeyboardKey.digit1, '1'),
        (LogicalKeyboardKey.digit2, '2'),
      ]) {
        await tester.sendKeyDownEvent(key, character: digit);
        await tester.sendKeyUpEvent(key);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(tester.widget<TextField>(barcode).controller!.text, '0012');
      expect(workspace().barcodeFocus.hasFocus, isFalse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.digit3, character: '3');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(workspace().cart.single['product_id'], 1);
      // Once the scan is done the field has the focus again.
      expect(workspace().barcodeFocus.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'scanning the same item again and again keeps every digit of each scan',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(lineContract: true);
      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(user: user, networkStatus: TestNetworkStatus()),
        ),
      );
      await tester.pumpAndSettle();
      await groupSimilarItems(tester);
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace().barcodeFocus.requestFocus();
      await tester.pump();
      const digits = {
        '0': LogicalKeyboardKey.digit0,
        '1': LogicalKeyboardKey.digit1,
        '2': LogicalKeyboardKey.digit2,
        '3': LogicalKeyboardKey.digit3,
      };
      for (var scan = 1; scan <= 3; scan++) {
        // A scanner types each digit as a key, then Enter, with no pause between scans.
        for (final digit in '00123'.split('')) {
          await tester.sendKeyDownEvent(digits[digit]!, character: digit);
          await tester.sendKeyUpEvent(digits[digit]!);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(workspace().barcodeFocus.hasFocus, isTrue, reason: 'scan $scan');
      }
      await tester.pumpAndSettle();
      expect(workspace().cart.single['quantity'], 3);
      expect(find.byType(MissingBarcodeDialog), findsNothing);
      // Typing by hand still edits where the cursor is.
      final barcode = find.byKey(const Key('pos-barcode-input'));
      final controller = tester.widget<TextField>(barcode).controller!;
      controller.value = const TextEditingValue(
        text: '0023',
        selection: TextSelection.collapsed(offset: 2),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1, character: '1');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
      await tester.pumpAndSettle();
      expect(workspace().cart.single['quantity'], 4);
      expect(controller.text, isEmpty);
    },
  );

  testDesktopWidgets(
    'barcode focus returns after picking a product, quantity buttons and removing a line',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(lineContract: true);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await groupSimilarItems(tester);
      await tester.tap(find.byKey(const Key('pos-catalog-search')));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace().barcodeFocus.hasFocus, true);
      expect(workspace().cart.length, 1);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.pumpAndSettle();
      expect(workspace().barcodeFocus.hasFocus, true);
      expect(workspace().cart.single['quantity'], 2);
      await tester.tap(find.byKey(const Key('pos-catalog-search')));
      workspace().onQuantity(0, 1);
      await tester.pumpAndSettle();
      expect(workspace().barcodeFocus.hasFocus, true);
      await tester.tap(find.byKey(const Key('pos-catalog-search')));
      workspace().onRemove(0);
      await tester.pumpAndSettle();
      // Removing asks first; «نعم» deletes the line.
      expect(workspace().cart, hasLength(1));
      await tester.tap(find.byKey(const Key('pos-remove-line-yes')));
      await tester.pumpAndSettle();
      expect(workspace().barcodeFocus.hasFocus, true);
      expect(workspace().cart, isEmpty);
    },
  );

  for (final keyboard in [false, true]) {
    testDesktopWidgets(
      'selecting a searched product clears search and restores all products keyboard=$keyboard',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        mockServer();
        await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
        await tester.pumpAndSettle();
        final search = find.byKey(const Key('pos-catalog-search'));
        // Desktop matches the web POS: all products, no category chips.
        await tester.enterText(search, 'قهوة');
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byKey(const ValueKey('pos-product-1')), findsNothing);
        if (keyboard) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(find.byKey(const ValueKey('pos-product-0')));
        }
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(search).controller!.text, isEmpty);
        expect(find.byKey(const ValueKey('pos-product-1')), findsOneWidget);
        final workspace = tester.widget<PosWorkspace>(
          find.byType(PosWorkspace),
        );
        expect(workspace.cart.single['quantity'], 1);
        expect(workspace.selectedCategoryId, isNull);
        expect(workspace.barcodeFocus.hasFocus, isTrue);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const ValueKey('pos-product-1')), findsOneWidget);
      },
    );
  }

  testDesktopWidgets(
    'desktop product search follows the web keys: Enter adds an exact code, Esc clears, offers filter',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(catalogSize: 6);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      final search = find.byKey(const Key('pos-catalog-search'));
      expect(find.byKey(const Key('pos-product-table-header')), findsOneWidget);
      // Like the web POS, «عروض» shows only when a product has an offer.
      expect(find.text('عروض'), findsNothing);

      await tester.enterText(search, 'ITEM4');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(workspace().cart.single['product_id'], 4);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(workspace().barcodeFocus.hasFocus, isTrue);

      await tester.enterText(search, 'صنف');
      await tester.pump(const Duration(milliseconds: 120));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(find.byKey(const ValueKey('pos-product-1')), findsOneWidget);

      // Web «سعر البيع — اختياري»: only products sold at that price.
      final price = find.byKey(const Key('pos-price-filter'));
      await tester.enterText(price, '987654');
      await tester.pumpAndSettle();
      expect(find.text('لم نجد صنفاً مطابقاً'), findsOneWidget);
      // Web: «مسح السعر» appears with a price and clears it.
      await tester.tap(find.text('مسح السعر'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(price).controller!.text, isEmpty);
      expect(find.text('مسح السعر'), findsNothing);
      final firstPrice = workspace().priceFor(workspace().products.first)!;
      await tester.enterText(price, firstPrice.toStringAsFixed(2));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pos-product-0')), findsOneWidget);
      // Web: Esc in the price field clears it.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(price).controller!.text, isEmpty);
      await tester.tap(find.text('الكل'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pos-product-0')), findsOneWidget);
      // Picking a product found by name and price clears both, ready for the next search.
      final cartBefore = workspace().cart.length;
      await tester.enterText(search, 'قهوة');
      await tester.enterText(price, firstPrice.toStringAsFixed(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-product-0')));
      await tester.pumpAndSettle();
      expect(workspace().cart.length, greaterThan(cartBefore));
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(tester.widget<TextField>(price).controller!.text, isEmpty);
      expect(find.text('مسح السعر'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'desktop sidebar: collapsed icons, expands with labels, opens sections, arrows move',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
      await tester.pumpAndSettle();
      final sidebar = find.byKey(const Key('desktop-sidebar'));
      expect(tester.getSize(sidebar).width, 64);
      expect(
        find.descendant(of: sidebar, matching: find.text('سجل الفواتير')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('sidebar-toggle')));
      await tester.pumpAndSettle();
      expect(tester.getSize(sidebar).width, 224);
      expect(
        find.descendant(of: sidebar, matching: find.text('سجل الفواتير')),
        findsOneWidget,
      );

      // ↓ moves between sidebar items with the keyboard.
      Key? focusedItem() => FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<InkWell>()
          ?.key;
      Focus.of(
        tester.element(
          find
              .descendant(
                of: find.byKey(const ValueKey('sidebar-نقطة البيع')),
                matching: find.byType(Row),
              )
              .first,
        ),
      ).requestFocus();
      await tester.pump();
      expect(focusedItem(), const ValueKey('sidebar-نقطة البيع'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focusedItem(), const ValueKey('sidebar-فاتورة مبيعات'));

      // Grouped like the web sidebar: the first group and the open section's group start
      // open; the others open with their header.
      for (final group in [
        'الرئيسية',
        'الزباين والموردون',
        'المخزون والمنتجات',
        'الفواتير',
        'التقارير والحسابات',
        'المتجر والأدوات',
      ]) {
        expect(
          find.byKey(ValueKey('sidebar-group-$group')),
          findsOneWidget,
          reason: group,
        );
      }
      expect(find.byKey(const ValueKey('sidebar-لوحة التحكم')), findsOne);
      expect(find.byKey(const ValueKey('sidebar-فاتورة مشتريات')), findsOne);
      expect(
        find.byKey(const ValueKey('sidebar-إعدادات الطابعات')),
        findsNothing,
      );
      final tools = find.byKey(
        const ValueKey('sidebar-group-المتجر والأدوات'),
      );
      await tester.ensureVisible(tools);
      await tester.pumpAndSettle();
      await tester.tap(tools);
      await tester.pumpAndSettle();
      final invoices = find.byKey(const ValueKey('sidebar-group-الفواتير'));
      await tester.ensureVisible(invoices);
      await tester.pumpAndSettle();
      await tester.tap(invoices);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sidebar-فاتورة مشتريات')),
        findsNothing,
      );

      // The sections are more than fit: the last ones are scrolled to.
      final printers = find.byKey(const ValueKey('sidebar-إعدادات الطابعات'));
      await tester.ensureVisible(printers);
      await tester.pumpAndSettle();
      await tester.tap(printers);
      // The printer screen keeps a spinner running while it looks for printers.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PrinterSettingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'a right click on a section opens it in a new tab, like the web',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
      await tester.pumpAndSettle();
      expect(find.byType(PosScreen, skipOffstage: false), findsOneWidget);

      final pos = find.byKey(const ValueKey('sidebar-نقطة البيع'));
      await tester.tap(pos, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.byType(PosScreen, skipOffstage: false), findsNWidgets(2));
      expect(find.text('نقطة البيع (2)'), findsOneWidget);
      // The extra cart does not take over the branch's saved draft.
      final screens = tester
          .widgetList<PosScreen>(find.byType(PosScreen, skipOffstage: false))
          .toList();
      expect(screens.map((screen) => screen.keepsDraft), [true, false]);

      // A plain click goes back to the open tab instead of adding one.
      await tester.tap(pos);
      await tester.pumpAndSettle();
      expect(find.byType(PosScreen, skipOffstage: false), findsNWidgets(2));

      await tester.tap(pos, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('نقطة البيع (3)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the «أونلاين / أوفلاين» switch is above every screen, and «العمل بدون إنترنت» in the user menu',
    (tester) async {
      addTearDown(() => ApiClient.workOffline.value = false);
      addTearDown(() => ApiClient.offline.value = false);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('work-offline-toggle'));
      bool online() => tester.widget<Switch>(toggle).value;
      expect(online(), isTrue);
      expect(find.text('أونلاين'), findsOneWidget);

      await tester.tap(find.byKey(const Key('user-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('user-menu-work-offline')));
      await tester.pumpAndSettle();
      expect(ApiClient.workOffline.value, isTrue);
      expect(ApiClient.offline.value, isTrue);
      expect(find.textContaining('العمل بدون إنترنت مفعّل'), findsOneWidget);
      expect(online(), isFalse);
      expect(find.text('أوفلاين'), findsOneWidget);

      // The same switch on narrow windows and phones.
      for (final size in const [Size(900, 800), Size(360, 740)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(toggle, findsOneWidget);
        expect(online(), isFalse);
      }
      tester.view.physicalSize = const Size(900, 800);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(ApiClient.workOffline.value, isFalse);
      expect(online(), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'a saved invoice opens in the cart for viewing and unlocks with «تعديل»',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <Uri>[];
      Map<String, dynamic> invoice(int id, String type) => {
        'id': id,
        'invoice_number': 'A1-$id',
        'type': type,
        'editable_in_pos': type == 'pos',
        'created_at': '2026-11-17T19:20:27.000000Z',
        'customer_name': 'زبون عام',
        'total': 20,
        'discount': 0,
        'items': [
          {
            'product_id': 1,
            'quantity': 2,
            'unit_price': 10,
            'total_price': 20,
            'product': {'id': 1, 'name': 'قهوة'},
          },
        ],
      };
      mockServer(
        savedInvoice: (request) {
          requests.add(request.url);
          final before = request.url.queryParameters['before'];
          if (before == null) return invoice(60, 'pos');
          return before == '60' ? invoice(59, 'wholesale') : null;
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();

      var workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace.actions['الفاتورة السابقة']!();
      await tester.pumpAndSettle();
      expect(requests.single.queryParameters['branch_id'], '1');
      expect(find.byKey(const Key('pos-viewing-pill')), findsOneWidget);
      // The invoice number, customer and date show above the lines it opened.
      expect(find.byKey(const Key('pos-viewed-invoice-note')), findsOneWidget);
      expect(
        find.textContaining('فاتورة محفوظة A1-60 — زبون عام'),
        findsOneWidget,
      );
      // The desktop toolbar has these buttons already: no separate saved-invoice bar,
      // and «حفظ» reads «تعديل».
      expect(find.byKey(const Key('pos-viewed-invoice')), findsNothing);
      expect(find.text('تعديل'), findsOneWidget);
      // As on the web, a saved invoice's «حفظ وطباعة» just prints it.
      expect(find.text('طباعة'), findsOneWidget);
      expect(find.text('الفاتورة محفوظة'), findsOneWidget);
      workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['quantity'], 2);
      expect(workspace.editingInvoiceId, isNull);

      // Locked: changing the quantity is refused until «تعديل».
      workspace.onQuantity(0, 1);
      await tester.pumpAndSettle();
      workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['quantity'], 2);
      expect(find.textContaining('اضغط «تعديل»'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(PosWorkspace)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Printing, PDF and WhatsApp work on the viewed invoice without «تعديل».
      for (final action in ['حفظ وطباعة', 'PDF', 'واتساب']) {
        workspace.actions[action]!();
        await tester.pumpAndSettle();
        expect(
          find.textContaining('اضغط «تعديل»'),
          findsNothing,
          reason: action,
        );
        expect(find.textContaining('احفظ فاتورة أولاً'), findsNothing);
      }
      expect(find.byKey(const Key('pos-viewing-pill')), findsOneWidget);

      // Older web/wholesale invoices come from the server too, but stay view-only here.
      await tester.tap(find.text('السابقة').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('فاتورة محفوظة A1-59'), findsOneWidget);
      await tester.tap(find.text('تعديل').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-viewing-pill')), findsOneWidget);

      // Back to the POS invoice, «تعديل» unlocks it for editing.
      await tester.tap(find.text('التالية').last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['after'], '59');
      expect(find.textContaining('فاتورة محفوظة A1-60'), findsOneWidget);
      await tester.tap(find.text('تعديل').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-viewing-pill')), findsNothing);
      workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.editingInvoiceId, 60);
      expect(workspace.cart.single['quantity'], 2);
    },
  );

  testDesktopWidgets(
    '«تعديل» asks the server when the app wrongly thinks it is offline',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var serverUp = true;
      mockServer(
        onRequest: (_) {
          if (!serverUp) throw http.ClientException('no route');
        },
        savedInvoice: (_) => {
          'id': 60,
          'invoice_number': 'A1-60',
          'type': 'pos',
          'editable_in_pos': true,
          'total': 10,
          'discount': 0,
          'items': [
            {
              'product_id': 1,
              'quantity': 1,
              'unit_price': 10,
              'total_price': 10,
              'product': {'id': 1, 'name': 'قهوة'},
            },
          ],
        },
      );
      addTearDown(() => ApiClient.offline.value = false);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace().actions['الفاتورة السابقة']!();
      await tester.pumpAndSettle();

      // Server really down: «تعديل» is refused.
      serverUp = false;
      ApiClient.offline.value = true;
      await tester.tap(find.text('تعديل').last);
      await tester.pumpAndSettle();
      expect(find.text('اتصل بالخادم لتعديل فاتورة محفوظة.'), findsOneWidget);
      expect(workspace().editingInvoiceId, isNull);

      // The flag is stuck on but the server answers: «تعديل» works and the flag clears.
      serverUp = true;
      await tester.tap(find.text('تعديل').last);
      await tester.pumpAndSettle();
      expect(workspace().editingInvoiceId, 60);
      expect(ApiClient.offline.value, isFalse);
    },
  );

  testDesktopWidgets(
    '«السابقة» after a new invoice starts again from the newest invoice',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <Uri>[];
      Map<String, dynamic> invoice(int id) => {
        'id': id,
        'invoice_number': 'A1-$id',
        'type': 'pos',
        'editable_in_pos': true,
        'total': 10,
        'discount': 0,
        'items': [
          {
            'product_id': 1,
            'quantity': 1,
            'unit_price': 10,
            'total_price': 10,
            'product': {'id': 1, 'name': 'قهوة'},
          },
        ],
      };
      mockServer(
        savedInvoice: (request) {
          requests.add(request.url);
          final before = int.tryParse(
            request.url.queryParameters['before'] ?? '',
          );
          return invoice(before == null ? 60 : before - 1);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      // Walk back to an older invoice, then start a new one.
      workspace().actions['الفاتورة السابقة']!();
      await tester.pumpAndSettle();
      workspace().actions['الفاتورة السابقة']!();
      await tester.pumpAndSettle();
      expect(find.textContaining('فاتورة محفوظة A1-59'), findsOneWidget);
      workspace().actions['فاتورة جديدة']!();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-viewing-pill')), findsNothing);
      workspace().actions['الفاتورة السابقة']!();
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters.containsKey('before'), isFalse);
      expect(find.textContaining('فاتورة محفوظة A1-60'), findsOneWidget);
    },
  );

  testWidgets(
    'a quick second tap on a product does not add its quantity twice',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final product = find.byKey(const ValueKey('pos-product-0'));
      await tester.tap(product);
      await tester.tap(product, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add-product-quantity')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('add-product-quantity')),
        '6',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add-product-quantity')), findsNothing);
      final cart = tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart;
      expect(cart.single['quantity'], 6);
    },
  );

  testWidgets('phones and narrow windows have no sidebar', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    mockServer();
    await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('desktop-sidebar')), findsNothing);
  });

  testDesktopWidgets('the invoice table scrolls to each newly added line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    mockServer(catalogSize: 25);
    await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
    await tester.pumpAndSettle();
    final search = find.byKey(const Key('pos-catalog-search'));
    final table = find.byKey(const Key('pos-invoice-lines'));
    for (var i = 3; i <= 22; i++) {
      await tester.enterText(search, 'ITEM$i');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final lines = tester
          .widget<PosWorkspace>(find.byType(PosWorkspace))
          .cart
          .length;
      final last = find.descendant(of: table, matching: find.text('صنف $i'));
      expect(last, findsOneWidget, reason: 'line ${lines - 1} is built');
      final view = tester.getRect(table);
      final row = tester.getRect(last);
      expect(row.top, greaterThanOrEqualTo(view.top - 1));
      expect(row.bottom, lessThanOrEqualTo(view.bottom + 1));
    }
    final scroll = tester.widget<ListView>(table).controller!;
    expect(scroll.offset, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testDesktopWidgets(
    'F4 cancellation preserves the cart and confirmation clears it without submitting a sale',
    (tester) async {
      var writes = 0;
      mockServer(
        onRequest: (request) {
          if (request.method == 'POST') writes++;
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        hasLength(1),
      );
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        hasLength(1),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.pumpAndSettle();
      await tester.tap(find.text('إفراغ الفاتورة'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        isEmpty,
      );
      expect(writes, 0);
    },
  );

  for (final offline in [false, true]) {
    testDesktopWidgets(
      'held note is prompted, cancellation preserves the cart, and the list displays it offline=$offline',
      (tester) async {
        await ApiClient.saveSession(
          token: 'test-token',
          session: {'user': user},
        );
        final held = <dynamic>[];
        var writes = 0;
        mockServer(
          heldOrders: () => held,
          onHold: (body) {
            writes++;
            held.add({
              'id': 12,
              'invoice_number': 'HOLD-12',
              'notes': body['notes'],
              'total': 10,
              'items': body['items'],
            });
          },
        );
        await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
        await tester.pumpAndSettle();
        ApiClient.offline.value = offline;
        await tester.enterText(
          find.byKey(const Key('pos-barcode-input')),
          '00123',
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('pos-hold-notes')),
          'ملاحظة ملغاة',
        );
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();
        expect(writes, 0);
        expect(
          tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
          hasLength(1),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pos-hold-notes')))
              .controller!
              .text,
          isEmpty,
        );
        await confirmHold(tester, note: 'طلب أحمد غداً');
        expect(writes, offline ? 0 : 1);
        expect(
          tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
          isEmpty,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        expect(find.textContaining('طلب أحمد غداً'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }

  testDesktopWidgets(
    'Enter or F3 in the invoice notes saves the note and never completes the sale',
    (tester) async {
      await ApiClient.saveSession(token: 'test-token', session: {'user': user});
      var sales = 0;
      mockServer(
        onSale: (body) async {
          sales++;
          return response({'message': 'unexpected sale'}, 500);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.pumpAndSettle();
      String notesText() => tester
          .widget<TextField>(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text;
      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.f3]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        await tester.pumpAndSettle();
        expect(find.text('ملاحظات الفاتورة'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'ملاحظة ${key.keyLabel}',
        );
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        await tester.pumpAndSettle();
        expect(notesText(), 'ملاحظة ${key.keyLabel}');
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();
      }
      expect(sales, 0);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testDesktopWidgets(
    'line editor accepts fractional quantity and manual unit price',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(lineContract: true);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onEditLine!(0);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pos-line-quantity')), '٢٫٥');
      await tester.enterText(find.byKey(const Key('pos-line-price')), '٨');
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['quantity'], 2.5);
      expect(workspace.total, 20);
    },
  );

  testDesktopWidgets(
    'saved session opens offline and restores the unsubmitted invoice',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      mockServer(lineContract: true);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await ApiClient.initialize();
      ApiClient.client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['product_id'], 1);
      expect(workspace.total, 10);
      expect(workspace.shiftId, 1);
      expect(ApiClient.offline.value, true);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'cached startup opens before a connected but stalled API responds',
    (tester) async {
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await ApiClient.initialize();
      expect(ApiClient.offline.value, false);
      final gate = Completer<http.Response>();
      ApiClient.client = MockClient((_) => gate.future);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.products.first['name'], 'قهوة');
      expect(workspace.shiftId, 1);
      expect(ApiClient.offline.value, true);
      gate.complete(response({'message': 'unavailable'}, 503));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'first startup reports which uncached data timed out without permitting sales',
    (tester) async {
      await ApiClient.initialize();
      await ApiClient.saveSession(token: 'new-token', session: {'user': user});
      final catalog = Completer<http.Response>();
      ApiClient.client = MockClient((request) async {
        if (request.url.path.endsWith('/pos/products')) return catalog.future;
        if (request.url.path.endsWith('/customers')) {
          return response({'customers': []});
        }
        return response({
          'active_shift': {'id': 1},
        });
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.byType(PosWorkspace), findsNothing);
      expect(find.textContaining('عند تحميل الأصناف'), findsOneWidget);
      expect(find.textContaining('لا تتوفر نسخة محلية'), findsOneWidget);
      expect(find.textContaining('Future not completed'), findsNothing);
      catalog.complete(response({'categories': []}));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'first device downloads automatically and resumes partial setup after a server failure',
    (tester) async {
      await ApiClient.initialize();
      await ApiClient.saveSession(
        token: 'device-token',
        session: {'user': user},
      );
      mockServer();
      final server = ApiClient.client;
      var reachable = false;
      var productReads = 0;
      var customerReads = 0;
      ApiClient.client = MockClient((request) async {
        if (request.url.path.endsWith('/pos/products')) productReads++;
        if (request.url.path.endsWith('/customers')) {
          customerReads++;
          if (!reachable) {
            return response({'message': 'temporarily unavailable'}, 503);
          }
        }
        return server.get(request.url, headers: request.headers);
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('سيُستأنف تنزيل البيانات تلقائياً'),
        findsOneWidget,
      );
      expect(productReads, 1);
      expect(customerReads, 1);
      expect(
        await ApiClient.offlineStore!.cached(
          Uri.parse('${ApiConfig.baseUrl}/pos/products?branch_id=1'),
        ),
        isNotNull,
      );
      reachable = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.products.first['name'], 'قهوة');
      expect(workspace.shiftId, 1);
      expect(customerReads, greaterThanOrEqualTo(2));
      expect(
        await ApiClient.offlineStore!.cached(
          Uri.parse('${ApiConfig.baseUrl}/customers'),
        ),
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      server.close();
      await ApiClient.initialize();
      ApiClient.client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final restored = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(restored.products.first['name'], 'قهوة');
      expect(restored.shiftId, 1);
      expect(ApiClient.offline.value, true);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'download retries back off and stop when the screen is closed',
    (tester) async {
      await ApiClient.initialize();
      await ApiClient.saveSession(
        token: 'device-token',
        session: {'user': user},
      );
      var reads = 0;
      ApiClient.client = MockClient((_) async {
        reads++;
        return response({'message': 'temporarily unavailable'}, 503);
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      expect(reads, 3);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(reads, 6);
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(reads, 6);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(reads, 9);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 2));
      expect(reads, 9);
    },
  );

  testDesktopWidgets(
    'permanent permission errors do not trigger an automatic download loop',
    (tester) async {
      await ApiClient.initialize();
      await ApiClient.saveSession(
        token: 'device-token',
        session: {'user': user},
      );
      var reads = 0;
      ApiClient.client = MockClient((request) async {
        reads++;
        return response({'message': 'forbidden'}, 403);
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final initialReads = reads;
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(reads, initialReads);
      expect(
        find.textContaining('سيُستأنف تنزيل البيانات تلقائياً'),
        findsNothing,
      );
      expect(find.byType(PosWorkspace), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testDesktopWidgets(
    'online idle does not periodically download product or customer lists',
    (tester) async {
      var downloads = 0;
      mockServer(
        onRequest: (request) {
          if (request.url.path.endsWith('/pos/products') ||
              request.url.path.endsWith('/customers')) {
            downloads++;
          }
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final initialDownloads = downloads;
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(downloads, initialDownloads);
    },
  );

  testDesktopWidgets(
    'explicit refresh verifies the API even when the last connection state was offline',
    (tester) async {
      var updated = false;
      mockServer(catalogName: () => updated ? 'قهوة من الخادم' : 'قهوة');
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      updated = true;
      ApiClient.offline.value = true;
      tester
          .widget<PosWorkspace>(find.byType(PosWorkspace))
          .actions['تحديث الأصناف']!();
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.products.first['name'], 'قهوة من الخادم');
    },
  );

  testDesktopWidgets(
    'network restoration immediately syncs pending sales and refreshes master data',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final network = TestNetworkStatus();
      addTearDown(network.controller.close);
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      var updated = false;
      var sales = 0;
      mockServer(
        lineContract: true,
        catalogName: () => updated ? 'قهوة جديدة' : 'قهوة',
        customerName: () => updated ? 'عميل محدث' : 'عميل مسجل',
        onSale: (_) async {
          sales++;
          return response({
            'order': {'id': 94},
          }, 201);
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(user: user, networkStatus: network),
        ),
      );
      await tester.pumpAndSettle();
      network.controller.add(false);
      await tester.pumpAndSettle();
      expect(ApiClient.offline.value, true);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onCheckout();
      await tester.pumpAndSettle();
      expect(sales, 0);
      updated = true;
      network.controller.add(true);
      await tester.pumpAndSettle();
      expect(sales, 1);
      expect(
        (await ApiClient.offlineStore!.operations()).single['status'],
        'confirmed',
      );
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.products.first['name'], 'قهوة جديدة');
      expect(workspace.customers.single['name'], 'عميل محدث');
      expect(ApiClient.offline.value, false);
    },
  );

  testDesktopWidgets(
    'return mode saves a cash return like the web, then goes back to selling',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      Map<String, dynamic>? sent;
      mockServer(
        lineContract: true,
        onSale: (body) async {
          sent = body;
          return response({
            'order': {
              'id': 90,
              'invoice_number': 'RET-90',
              'type': 'return',
              'total': -20,
            },
          }, 201);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      var workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace.actions['مرتجع']!();
      await tester.pumpAndSettle();
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).returnMode,
        isTrue,
      );
      expect(find.text('وضع المرتجع مفعل'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onCheckout();
      await tester.pumpAndSettle();
      expect(find.text('تأكيد المرتجع'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('return-condition-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تالف').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('return-reason')), 'مكسور');
      await tester.tap(find.byKey(const Key('return-confirm')));
      await tester.pumpAndSettle();

      expect(sent?['type'], 'return');
      expect(sent?['total_amount'], -10);
      expect(sent?['paid_amount'], 10);
      expect(sent?['reason'], 'مكسور');
      final item = (sent?['items'] as List).single as Map;
      expect(item['product_id'], 1);
      expect(item['quantity'], -1);
      expect(item['condition'], 'damaged');
      workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.returnMode, isFalse);
      expect(workspace.cart, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  Future<List<Map<String, dynamic>>> customerSale(
    WidgetTester tester, {
    required Future<void> Function() answer,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await ApiClient.saveSession(token: 'cached-token', session: {'user': user});
    final sent = <Map<String, dynamic>>[];
    mockServer(
      lineContract: true,
      onSale: (body) async {
        sent.add(body);
        return response({
          'order': {'id': 92, 'invoice_number': 'A1-92', 'total': 10},
        }, 201);
      },
    );
    await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
    await tester.pumpAndSettle();
    final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
    workspace.onCustomer(5);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pos-barcode-input')), '00123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onCheckout();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('pos-customer-payment-dialog')),
      findsOneWidget,
    );
    expect(find.text('كم دفع الزبون؟'), findsOneWidget);
    expect(sent, isEmpty, reason: 'nothing is saved before the answer');
    await answer();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return sent;
  }

  testDesktopWidgets(
    'a sale to a customer asks how much was paid; unpaid by default puts it all on the account',
    (tester) async {
      final sent = await customerSale(
        tester,
        answer: () async {
          // Nothing pressed: the window opens unpaid.
          expect(find.textContaining('على حساب الزبون: 12.00'), findsOneWidget);
          await tester.tap(find.byKey(const Key('pos-customer-paid-save')));
        },
      );
      expect(sent.single['customer_id'], 5);
      expect(sent.single['paid_amount'], 0);
    },
  );

  testDesktopWidgets('a part payment typed by hand is sent as typed', (
    tester,
  ) async {
    final sent = await customerSale(
      tester,
      answer: () async {
        await tester.enterText(
          find.byKey(const Key('pos-customer-paid-amount')),
          '4',
        );
        await tester.pump();
        expect(find.textContaining('على حساب الزبون: 8.00'), findsOneWidget);
        // More than the invoice (12.00) cannot be saved.
        await tester.enterText(
          find.byKey(const Key('pos-customer-paid-amount')),
          '13',
        );
        await tester.pump();
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('pos-customer-paid-save')),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(
          find.byKey(const Key('pos-customer-paid-amount')),
          '4',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
      },
    );
    expect(sent.single['paid_amount'], 4);
  });

  testDesktopWidgets(
    'closing «كم دفع الزبون؟» saves nothing; removing the customer saves a cash sale',
    (tester) async {
      final closed = await customerSale(
        tester,
        answer: () => tester.tap(find.byTooltip('إغلاق')),
      );
      expect(closed, isEmpty);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        isNotEmpty,
      );
    },
  );

  testDesktopWidgets('removing the customer in the window saves a cash sale', (
    tester,
  ) async {
    final sent = await customerSale(
      tester,
      answer: () => tester.tap(
        find.byKey(const Key('pos-customer-paid-remove-customer')),
      ),
    );
    expect(sent.single.containsKey('customer_id'), isFalse);
    expect(sent.single.containsKey('paid_amount'), isFalse);
    expect(find.byKey(const Key('pos-customer-payment-dialog')), findsNothing);
  });

  testDesktopWidgets(
    'a card sale is saved by card and the next invoice starts as cash',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      Map<String, dynamic>? sent;
      mockServer(
        lineContract: true,
        onSale: (body) async {
          sent = body;
          return response({
            'order': {'id': 91, 'invoice_number': 'A1-91', 'total': 10},
          }, 201);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      workspace().onPayment('card');
      await tester.pumpAndSettle();
      expect(workspace().paymentMethod, 'card');
      workspace().onCheckout();
      await tester.pumpAndSettle();
      expect(sent?['payment_method'], 'card');
      expect(workspace().cart, isEmpty);
      // The card was for that sale only.
      expect(workspace().paymentMethod, 'cash');
      // «فاتورة جديدة» also starts as cash.
      workspace().onPayment('bank_transfer');
      await tester.pumpAndSettle();
      workspace().actions['فاتورة جديدة']!();
      await tester.pumpAndSettle();
      expect(workspace().paymentMethod, 'cash');
      expect(tester.takeException(), isNull);
    },
  );

  for (final preparedAs in ['walk-in', 'customer']) {
    for (final action in ['sale', 'hold']) {
      testDesktopWidgets(
        'without internet the next invoice starts without the customer after a $action (catalog loaded for a $preparedAs)',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(() => ApiClient.offline.value = false);
          await ApiClient.saveSession(
            token: 'cached-token',
            session: {'user': user},
          );
          mockServer(
            lineContract: true,
            // The walk-in catalog could not be downloaded before the connection was lost.
            beforeProducts: (request) async {
              if (preparedAs == 'customer' &&
                  !request.url.queryParameters.containsKey('customer_id')) {
                throw http.ClientException('offline');
              }
            },
          );
          if (preparedAs == 'customer') {
            await ApiClient.offlineStore!.saveDraft(1, {
              'items': const [],
              'customer_id': 5,
              'saved_at': DateTime.now().toUtc().toIso8601String(),
            });
          }
          await tester.pumpWidget(
            const MaterialApp(home: PosScreen(user: user)),
          );
          await tester.pumpAndSettle();
          PosWorkspace workspace() =>
              tester.widget<PosWorkspace>(find.byType(PosWorkspace));
          ApiClient.client = MockClient(
            (_) async => throw http.ClientException('offline'),
          );
          ApiClient.offline.value = true;
          if (preparedAs == 'walk-in') {
            workspace().onCustomer(5);
            await tester.pumpAndSettle();
          }
          expect(workspace().customerId, 5);
          await tester.enterText(
            find.byKey(const Key('pos-barcode-input')),
            '00123',
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          expect(workspace().cart, hasLength(1));

          if (action == 'sale') {
            workspace().onCheckout();
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('pos-customer-paid-save')));
          } else {
            workspace().onHold();
            await tester.pumpAndSettle();
            await tester.tap(find.text('تعليق الفاتورة'));
          }
          await tester.pumpAndSettle();
          expect(workspace().cart, isEmpty);
          expect(workspace().customerId, isNull);
          expect(find.textContaining('تعذر تغيير العميل'), findsNothing);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        },
      );
    }
  }

  testDesktopWidgets(
    'reconnection automatically sends an unsent offline invoice only once',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      var sales = 0;
      mockServer(
        lineContract: true,
        onSale: (body) async {
          sales++;
          return response({
            'order': {'id': 88, 'invoice_number': 'INV-88', 'total': 10},
          }, 201);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final connectedClient = ApiClient.client;
      ApiClient.client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      ApiClient.offline.value = true;
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onCheckout();
      await tester.pumpAndSettle();
      expect(sales, 0);
      expect(
        (await ApiClient.offlineStore!.operations()).single['status'],
        'queued',
      );
      ApiClient.client.close();
      ApiClient.client = connectedClient;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(sales, 1);
      expect(
        (await ApiClient.offlineStore!.operations()).single['status'],
        'confirmed',
      );
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(sales, 1);
    },
  );

  testDesktopWidgets(
    'automatic invoice sync works even when loading the product and customer lists fails',
    (tester) async {
      await ApiClient.saveSession(
        token: 'cached-token',
        session: {'user': user},
      );
      ApiClient.offline.value = true;
      final checkout = CheckoutService(
        scope: 'catalog-failure',
        offlineEndpoint: 'pos/orders',
      );
      await checkout.checkout(
        payload: {
          'branch_id': 1,
          'total_amount': 10,
          'items': [
            {'product_id': 1, 'price': 10, 'quantity': 1},
          ],
        },
        receiptItems: [
          {'product_id': 1, 'price': 10, 'quantity': 1},
        ],
        cashierName: 'cashier',
        offlineShiftId: 1,
      );
      var sales = 0;
      ApiClient.client = MockClient((request) async {
        if (request.method == 'POST') {
          sales++;
          return response({
            'order': {'id': 93},
          }, 201);
        }
        if (request.url.path.endsWith('/shifts/active')) {
          return response({
            'active_shift': {'id': 1},
          });
        }
        return response({'message': 'catalog unavailable'}, 503);
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(sales, 1);
      expect(
        (await ApiClient.offlineStore!.operations()).single['status'],
        'confirmed',
      );
    },
  );

  for (final held in [false, true]) {
    testDesktopWidgets(
      'desktop exposes recovery and restores clicks for unresolved ${held ? 'hold' : 'sale'}',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final scope = '${ApiConfig.baseUrl}|1|1|1${held ? '|held' : ''}';
        final key = 'wasla_checkout_${Uri.encodeComponent(scope)}';
        FlutterSecureStorage.setMockInitialValues({
          key: jsonEncode({
            'status': 'sending',
            'created_at': '2026-10-29T06:00:00Z',
            'payload': {
              'operation_uuid': '12345678-1234-4234-8234-123456789012',
              'branch_id': 1,
              'total_amount': 10,
              'discount': 0,
              'payment_method': 'cash',
            },
            'items': [
              {
                'product_id': 1,
                'name': 'قهوة',
                'quantity': 1,
                'price': 10,
                'discount': 0,
              },
            ],
          }),
        });
        var sales = 0;
        mockServer(
          onSale: (_) async {
            sales++;
            return response({}, 500);
          },
        );
        await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos-review-operation')), findsOneWidget);
        await tester.tap(find.byKey(const Key('pos-review-operation')));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(
          find.text(held ? 'تحققت: محفوظة' : 'تحققت: الفاتورة محفوظة'),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos-review-operation')), findsNothing);
        await tester.tap(find.byKey(const Key('pos-tool-الأصناف')));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pos-catalog-search')))
              .focusNode!
              .hasFocus,
          isTrue,
        );
        expect(
          sales,
          0,
          reason: 'review must never resubmit a financial operation',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final hold in [false, true]) {
    final scenario = hold ? 'held invoice' : 'sale';
    testDesktopWidgets(
      'duplicate display rows become one API item for $scenario',
      (tester) async {
        Map<String, dynamic>? submitted;
        mockServer(
          onHold: (body) => submitted = body,
          onSale: (body) async {
            submitted = body;
            return response({
              'order': {'id': 1, 'invoice_number': 'SALE-1'},
            }, 201);
          },
        );
        await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
        await tester.pumpAndSettle();
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onMergeSimilar!(
          false,
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < 2; i++) {
          await tester.enterText(
            find.byKey(const Key('pos-barcode-input')),
            '00123',
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        }
        expect(
          tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart.length,
          2,
        );
        await tester.sendKeyEvent(
          hold ? LogicalKeyboardKey.f2 : LogicalKeyboardKey.f3,
        );
        await tester.pumpAndSettle();
        if (hold) await confirmHold(tester);
        final lines = submitted!['items'] as List;
        expect(lines.length, 1);
        expect(lines.single['product_id'], 1);
        expect(lines.single['quantity'], 2);
        expect(lines.single['price'], 10);
        expect(submitted!['total_amount'], 20);
        expect(
          tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testDesktopWidgets(
    'F keys match toolbar actions and cannot act behind a dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var holds = 0;
      var sales = 0;
      var heldReads = 0;
      mockServer(
        onHold: (_) => holds++,
        onRequest: (request) {
          if (request.url.path.endsWith('/pos/orders')) sales++;
          if (request.url.path.endsWith('/pos/held') &&
              request.method == 'GET') {
            heldReads++;
          }
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.pumpAndSettle();
      expect(find.text('تأكيد إفراغ الفاتورة'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      expect(sales, 0);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      await confirmHold(tester);
      expect(holds, 1);
      expect(sales, 0);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        isEmpty,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(heldReads, 1);
      expect(find.text('لا توجد فواتير معلقة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'F7 deletes the focused cart line and keeps editing the next one, as on the web',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(catalogSize: 3);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      for (final code in ['00123', 'ITEM3']) {
        await tester.enterText(
          find.byKey(const Key('pos-barcode-input')),
          code,
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace().cart, hasLength(2));
      final second = workspace().cart[1];
      // F7 from the barcode field does nothing: no line is being edited.
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      expect(workspace().cart, hasLength(2));
      // Arrow up edits the last line; arrow up again the first.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      // «هل أنت متأكد…» opens with «نعم» focused, so Enter deletes at once.
      expect(find.byKey(const Key('pos-remove-line-confirm')), findsOneWidget);
      expect(workspace().cart, hasLength(2));
      expect(Focus.of(tester.element(find.text('نعم'))).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(workspace().cart, [second]);
      EditableText cell(int row) => tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(ValueKey('pos-cart-$row-0')),
          matching: find.byType(EditableText),
        ),
      );
      expect(cell(0).focusNode.hasFocus, isTrue);
      // The arrow key moves to «لا», and Enter then keeps the line.
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-remove-line-confirm')), findsNothing);
      expect(workspace().cart, [second]);
      expect(cell(0).focusNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(workspace().cart, isEmpty);
      expect(workspace().barcodeFocus.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'inactive POS tab ignores F keys and F10 works after returning from another tab',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var holds = 0;
      mockServer(onHold: (_) => holds++);
      await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await PosShell.open(
        tester.element(find.byType(PosScreen)),
        'اختبار الاختصارات',
        const Scaffold(body: TextField()),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(holds, 0);
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('pos-catalog-search')))
            .focusNode!
            .hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      await confirmHold(tester);
      expect(holds, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'unknown barcodes open the choice dialog without searching and valid barcodes still add once',
    (tester) async {
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pos-barcode-input')), 'ق');
      await tester.pump(const Duration(milliseconds: 40));
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).products.length,
        2,
      );
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        'قهوة',
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).products.length,
        2,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('⚠ الباركود غير موجود'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        isEmpty,
      );
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PosWorkspace>(find.byType(PosWorkspace))
            .barcodeFocus
            .hasFocus,
        isTrue,
      );
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart.length,
        1,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.products.length, 2);
      expect(workspace.cart.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'linking a missing barcode preserves the invoice and makes the alias immediately scannable',
    (tester) async {
      var linked = false;
      var sales = 0;
      mockServer(
        hasAddedBarcode: () => linked,
        onRequest: (request) {
          if (request.url.path.endsWith('/pos/orders')) sales++;
        },
        onBarcode: (body) async {
          expect(body['barcode'], '00AbC');
          expect(body['product_id'], 1);
          linked = true;
          return response({
            'product': {
              'id': 1,
              'name': 'قهوة',
              'barcodes': ['00AbC'],
              'branches': [
                {
                  'id': 1,
                  'pivot': {'retail_price': 10, 'stock_quantity': 9},
                },
              ],
            },
          });
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await groupSimilarItems(tester);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00AbC',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      expect(sales, 0);
      expect(
        tester
            .widget<PosWorkspace>(find.byType(PosWorkspace))
            .cart
            .single['quantity'],
        1,
      );
      await tester.tap(find.text('لا'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('missing-barcode-search')),
        'قهوة',
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('missing-barcode-product-1'));
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(linked, isTrue);
      expect(find.byType(Dialog), findsNothing);
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace.cart.single['quantity'], 1);
      expect(workspace.barcodeFocus.hasFocus, isTrue);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00AbC',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PosWorkspace>(find.byType(PosWorkspace))
            .cart
            .single['quantity'],
        2,
      );
      expect(sales, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'confirmed save immediately accepts the next invoice without catalog reload or printing',
    (tester) async {
      final firstSale = Completer<http.Response>();
      final saved = <Map<String, dynamic>>[];
      var reads = 0;
      var shiftChecks = 0;
      var prints = 0;
      const channel = MethodChannel('net.nfet.printing');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            prints++;
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      mockServer(
        onRequest: (request) {
          if (request.method == 'GET') {
            if (request.url.path.endsWith('/shifts/active')) {
              shiftChecks++;
            } else {
              reads++;
            }
          }
        },
        onSale: (body) async {
          saved.add(body);
          if (saved.length == 1) return firstSale.future;
          return response({
            'order': {'id': saved.length, 'invoice_number': 'SALE-2'},
          }, 201);
        },
      );
      // Signed in here, not by whichever test ran before: only a signed-in device remembers
      // that it has just reached the server.
      await ApiClient.initialize();
      await ApiClient.saveSession(token: 'token-1', session: {'user': user});
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      final initialReads = reads;
      final initialShiftChecks = shiftChecks;
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace.onCheckout();
      workspace.onCheckout();
      await tester.pump(const Duration(milliseconds: 100));
      expect(saved.length, 1);
      expect(find.byType(CheckoutLoadingOverlay), findsOneWidget);
      expect(find.text('جارٍ حفظ الفاتورة…'), findsOneWidget);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart.length,
        1,
      );
      firstSale.complete(
        response({
          'order': {'id': 1, 'invoice_number': 'SALE-1'},
        }, 201),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutLoadingOverlay), findsNothing);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        isEmpty,
      );
      expect(reads, initialReads);
      expect(prints, 0);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onCheckout();
      await tester.pumpAndSettle();
      expect(saved.length, 2);
      expect(shiftChecks, initialShiftChecks);
      expect(saved[0]['operation_uuid'], isNot(saved[1]['operation_uuid']));
      expect(reads, initialReads);
      expect(prints, 0);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'POS startup loads independent data concurrently and still waits for the active shift',
    (tester) async {
      final shift = Completer<http.Response>();
      final requests = <String>{};
      ApiClient.client = MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/shifts/active')) return shift.future;
        if (request.url.path.endsWith('/pos/products')) {
          return response({'categories': []});
        }
        if (request.url.path.endsWith('/customers')) {
          return response({'customers': []});
        }
        return response({'message': 'unexpected request'}, 500);
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pump(const Duration(milliseconds: 20));
      expect(requests.any((path) => path.endsWith('/shifts/active')), isTrue);
      expect(requests.any((path) => path.endsWith('/pos/products')), isTrue);
      expect(requests.any((path) => path.endsWith('/customers')), isTrue);
      expect(find.byKey(const Key('pos-barcode-input')), findsNothing);
      shift.complete(
        response({
          'active_shift': {'id': 1, 'opening_cash': 0},
        }),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-barcode-input')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'mixed gift and paid duplicate is rejected without changing the cart or submitting',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? held;
      mockServer(onHold: (body) => held = body);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await groupSimilarItems(tester);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('إضافة هدية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('قهوة').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onHold();
      await tester.pumpAndSettle();
      expect(held, isNull);
      expect(find.textContaining('الصنف مكرر بأسعار مختلفة'), findsOneWidget);
      final lines = tester.widget<PosWorkspace>(find.byType(PosWorkspace)).cart;
      expect(lines.length, 2);
      expect(lines.first['discount'], 0);
      expect(lines.last['discount'], 10);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets('cash tender below total blocks keyboard checkout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var checkoutCalls = 0;
    mockServer(
      onRequest: (request) {
        if (request.method == 'POST' &&
            !request.url.path.endsWith('/pos/held')) {
          checkoutCalls++;
        }
      },
    );
    await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pos-barcode-input')), '00123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pos-paid-input')), '5');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(checkoutCalls, 0);
    expect(find.textContaining('النقد المستلم غير صالح'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testDesktopWidgets(
    'department tabs retain forms, reuse tabs and return to POS on close',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosShell(user: user)));
      await tester.pumpAndSettle();
      final posContext = tester.element(find.byType(PosScreen));
      await PosShell.open(
        posContext,
        'قسم تجريبي',
        const Scaffold(body: TextField(key: Key('tab-form'))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('tab-form')),
        'بيانات محفوظة',
      );
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-barcode-input')), findsOneWidget);
      await PosShell.open(posContext, 'قسم تجريبي', const SizedBox());
      await tester.pumpAndSettle();
      expect(find.text('قسم تجريبي'), findsOneWidget);
      expect(find.text('بيانات محفوظة'), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق قسم تجريبي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إغلاق التبويب'));
      await tester.pumpAndSettle();
      expect(find.text('قسم تجريبي'), findsNothing);
      expect(find.byKey(const Key('pos-barcode-input')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testDesktopWidgets(
    'external scanner adds the product and cash checkout never picks the first customer',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? held;
      mockServer(onHold: (body) => held = body);
      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: PosScreen(user: user),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('تعليق الفاتورة'));
      await tester.pumpAndSettle();
      await confirmHold(tester);
      expect(held, isNotNull);
      expect(held?['customer_id'], isNull);
      expect(held?['subtotal'], 10);
      expect((held?['items'] as List).single['price'], 10);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'a missing catalog price is rejected instead of using a fallback',
    (tester) async {
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00999',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('لا يوجد سعر معتمد'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'dashboard failures show a retry and never display zero sales as real data',
    (tester) async {
      ApiClient.client = MockClient(
        (_) async => response({'message': 'offline'}, 503),
      );
      await tester.pumpWidget(
        const MaterialApp(home: DashboardScreen(user: user)),
      );
      await tester.pumpAndSettle();
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('0 فواتير'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the phone discount in «تفاصيل الدفع» is clamped like the web',
    (tester) async {
      int orders = 0;
      mockServer(
        onRequest: (request) {
          if (request.url.path.endsWith('/pos/orders')) orders++;
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('السلة (1)'));
      await tester.pumpAndSettle();
      // The phone discount lives in «تفاصيل الدفع», and as on the web a negative or
      // too-large discount is clamped to what the lines allow instead of blocking the sale.
      // The bottom bar's «تفاصيل الدفع» opens the same sheet as the row under the lines.
      await tester.tap(find.byKey(const Key('phone-payment-details')));
      await tester.pumpAndSettle();
      final discount = find.byKey(const Key('phone-discount-input'));
      await tester.enterText(discount, '-1');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      expect(workspace().discount, 0);
      await tester.enterText(discount, '500');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(workspace().discount, workspace().subtotal);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(orders, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'changing the customer reprices existing cart lines before saving',
    (tester) async {
      Map<String, dynamic>? held;
      mockServer(onHold: (body) => held = body);
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل نقدي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل مسجل').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('تعليق الفاتورة'));
      await tester.pumpAndSettle();
      await confirmHold(tester);
      expect(held?['customer_id'], 5);
      expect(held?['subtotal'], 12);
      expect((held?['items'] as List).single['price'], 12);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the cart line window opens the product edit window, saves it and refreshes the catalog',
    (tester) async {
      Map<String, dynamic>? updated;
      var catalogReads = 0;
      mockServer(
        onProductUpdate: (body) => updated = body,
        onRequest: (request) {
          if (request.url.path.endsWith('/pos/products') &&
              request.method == 'GET') {
            catalogReads++;
          }
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onEditLine!(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-line-edit-product')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('product-edit-dialog')), findsOneWidget);

      final readsBefore = catalogReads;
      await tester.enterText(
        find.byKey(const Key('product-edit-name')),
        'قهوة عربية',
      );
      await tester.tap(find.byKey(const Key('product-edit-save')));
      await tester.pumpAndSettle();

      expect(updated?['name'], 'قهوة عربية');
      expect(updated?['branch_id'], 1);
      expect(find.byKey(const Key('product-edit-dialog')), findsNothing);
      expect(find.text('تم تحديث بيانات المنتج: قهوة عربية'), findsOneWidget);
      expect(catalogReads, greaterThan(readsBefore));
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the blue pen on a cart line opens «تعديل المنتج» directly, as on the web',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final pen = find.byKey(const ValueKey('pos-edit-line-icon-0'));
      expect(
        find.descendant(of: pen, matching: find.byIcon(Icons.edit_square)),
        findsOneWidget,
      );
      expect(find.byTooltip('تعديل الصنف أو إضافة باركود'), findsOneWidget);
      await tester.tap(pen);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('product-edit-dialog')), findsOneWidget);
      // The quantity and price window stays one click away on «الأسعار».
      expect(find.byKey(const ValueKey('pos-edit-line-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'a customer picked while prices still load is shown at once and is not dropped',
    (tester) async {
      Map<String, dynamic>? held;
      final slowPrices = Completer<void>();
      mockServer(
        onHold: (body) => held = body,
        extraCustomers: [
          {'id': 6, 'name': 'عميل ثان'},
        ],
        beforeProducts: (request) async {
          if (request.url.queryParameters['customer_id'] == '5') {
            await slowPrices.future;
          }
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.tap(find.text('عميل نقدي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عميل مسجل').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('عميل مسجل'),
        findsOneWidget,
        reason: 'the picked customer shows while its prices load',
      );

      // A second pick while the first customer's prices are still loading. The screen blocks
      // taps meanwhile, so this goes through the workspace callback (as a shortcut would).
      tester.widget<PosWorkspace>(find.byType(PosWorkspace)).onCustomer(6);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('عميل ثان'), findsOneWidget);

      slowPrices.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('عميل ثان'),
        findsOneWidget,
        reason: 'the latest pick wins once the slow reload ends',
      );

      await tester.tap(find.byTooltip('تعليق الفاتورة'));
      await tester.pumpAndSettle();
      await confirmHold(tester);
      expect(held?['customer_id'], 6);
      expect((held?['items'] as List).single['price'], 10);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the desktop customer box is the web\'s: name and phone, «إزالة الزبون» beside the title',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer();
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      // The toolbar as on the web: with no saved invoice open, «حذف الفاتورة» says so and is off.
      expect(find.text('اختر فاتورة محفوظة'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pos-tool-حذف الفاتورة')),
          matching: find.byType(Opacity),
        ),
        findsOneWidget,
      );
      final clear = find.byKey(const Key('pos-customer-clear'));
      expect(clear, findsNothing);
      workspace().onCustomer(5);
      await tester.pumpAndSettle();
      expect(workspace().customerId, 5);
      final picked = find.byKey(const Key('pos-customer-pick'));
      final customer = workspace().customers.firstWhere((c) => c['id'] == 5);
      expect(
        find.descendant(of: picked, matching: find.text('${customer['name']}')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: picked,
          matching: find.text(
            '${customer['phone'] ?? ''}'.trim().isEmpty
                ? 'بدون رقم هاتف'
                : '${customer['phone']}',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('إزالة الزبون'), findsOneWidget);
      expect(find.text('كشف حساب الزبون'), findsOneWidget);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(workspace().customerId, isNull);
      expect(find.text('👤 إضافة زبون للفاتورة'), findsOneWidget);
      expect(clear, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'a delivery sale asks for the delivery details like the web and sends them with the sale',
    (tester) async {
      Map<String, dynamic>? submitted;
      mockServer(
        lineContract: true,
        onSale: (body) async {
          submitted = body;
          return response({
            'order': {'id': 9, 'invoice_number': 'SALE-9', 'total': 15},
          }, 201);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester
          .widget<PosWorkspace>(find.byType(PosWorkspace))
          .actions['التوصيل']!();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '5');
      await tester.tap(find.text('تأكيد'));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      expect(
        submitted,
        isNull,
        reason: 'the delivery window opens before anything is sent',
      );
      expect(find.byKey(const Key('pos-delivery-dialog')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('pos-delivery-name')),
        'مستلم',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-phone')),
        '0590000000',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-address')),
        'الخليل',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-company')),
        'عميل',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-delivery-company-5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-delivery-save')));
      await tester.pumpAndSettle();

      expect(submitted?['delivery_fee'], 5);
      expect(submitted?['total_amount'], 15);
      expect(submitted?['delivery_customer_name'], 'مستلم');
      expect(submitted?['delivery_customer_phone'], '0590000000');
      expect(submitted?['delivery_customer_address'], 'الخليل');
      expect(submitted?['delivery_party_id'], 5);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the delivery fee is typed in its box and «بيانات التوصيل» saves the sale, like the web',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? submitted;
      mockServer(
        lineContract: true,
        onSale: (body) async {
          submitted = body;
          return response({
            'order': {'id': 9, 'invoice_number': 'SALE-9', 'total': 17},
          }, 201);
        },
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-delivery-details')), findsNothing);
      // «المدفوع» as on the web: typed, with the hint «0.00».
      final paid = tester.widget<TextField>(
        find.byKey(const Key('pos-paid-input')),
      );
      expect(paid.decoration!.hintText, '0.00');
      expect(paid.enabled, isTrue);
      expect(find.text('المدفوع'), findsOneWidget);
      // «طريقة الدفع» as on the web: no icons, the picked method filled indigo.
      await tester.tap(find.byKey(const Key('pos-method-card')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).paymentMethod,
        'card',
      );
      expect(find.text('💳'), findsNothing);
      await tester.tap(find.byKey(const Key('pos-method-cash')));
      await tester.pumpAndSettle();

      // «الخصم» as on the web: typed (after a short pause), kept within the items, and a
      // percentage from «خصم نسبة» shows as «%» until pressed back to an amount.
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      String discountBox() => tester
          .widget<TextField>(find.byKey(const Key('pos-discount-input')))
          .controller!
          .text;
      await tester.enterText(find.byKey(const Key('pos-discount-input')), '3');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(workspace().discount, 3);
      await tester.enterText(
        find.byKey(const Key('pos-discount-input')),
        '500',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(workspace().discount, 10);
      expect(discountBox(), '10.00');
      workspace().actions['خصم نسبة']!();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '20');
      await tester.tap(find.text('تأكيد'));
      await tester.pumpAndSettle();
      expect(workspace().discount, 2);
      expect(discountBox(), '20');
      expect(find.text('%'), findsOneWidget);
      await tester.tap(find.byKey(const Key('pos-discount-type')));
      await tester.pumpAndSettle();
      expect(workspace().discountPercent, isNull);
      expect(workspace().discount, 10);
      expect(find.text('مبلغ'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('pos-discount-input')), '');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(workspace().discount, 0);

      // «المتبقي» shows the whole amount until something is paid, as on the web.
      String changeBox() => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('pos-change-value')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(
        find.descendant(
          of: find.byKey(const Key('pos-payment-footer')),
          matching: find.text('المتبقي'),
        ),
        findsOneWidget,
      );
      expect(changeBox(), '10.00');
      await tester.enterText(find.byKey(const Key('pos-paid-input')), '4');
      await tester.pumpAndSettle();
      expect(changeBox(), '6.00');
      await tester.enterText(find.byKey(const Key('pos-paid-input')), '25');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('pos-payment-footer')),
          matching: find.text('الباقي'),
        ),
        findsOneWidget,
      );
      expect(changeBox(), '15.00');
      // Thousands separated, as the web's number_format.
      await tester.enterText(find.byKey(const Key('pos-paid-input')), '2000');
      await tester.pumpAndSettle();
      expect(changeBox(), '1,990.00');
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const Key('pos-subtotal-value')),
                matching: find.byType(Text),
              ),
            )
            .data,
        '10.00',
      );
      await tester.enterText(find.byKey(const Key('pos-paid-input')), '');
      await tester.pumpAndSettle();

      // Typed straight into «التوصيل»: no window, the net follows.
      await tester.enterText(find.byKey(const Key('pos-delivery-input')), '7');
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).deliveryFee,
        7,
      );

      // «الصافي للدفع» is typed too: below the delivery fee it stays at the fee, and the
      // difference becomes the discount.
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('pos-net-input')))
            .controller!
            .text,
        '17.00',
      );
      await tester.enterText(find.byKey(const Key('pos-net-input')), '3');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.widget<PosWorkspace>(find.byType(PosWorkspace)).total, 7);
      await tester.enterText(find.byKey(const Key('pos-net-input')), '15');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        tester.widget<PosWorkspace>(find.byType(PosWorkspace)).discount,
        2,
      );

      await tester.tap(find.byKey(const Key('pos-delivery-details')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-delivery-dialog')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('pos-delivery-name')),
        'مستلم',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-phone')),
        '0590000000',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-address')),
        'الخليل',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-company')),
        'عميل',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-delivery-company-5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-delivery-save')));
      await tester.pumpAndSettle();

      expect(submitted?['delivery_fee'], 7);
      expect(submitted?['total_amount'], 15);
      expect(submitted?['delivery_party_id'], 5);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    'the delivery note shows in the customer box, as on the web',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockServer(
        lineContract: true,
        // Refused, so the invoice and its delivery details stay on screen.
        onSale: (_) async => response({'message': 'مرفوض'}, 422),
      );
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pos-delivery-input')), '7');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-customer-delivery-note')), findsNothing);
      await tester.tap(find.byKey(const Key('pos-delivery-details')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pos-delivery-name')),
        'مستلم',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-phone')),
        '0590000000',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-address')),
        'الخليل',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-notes')),
        'الطابق الثاني',
      );
      await tester.enterText(
        find.byKey(const Key('pos-delivery-company')),
        'عميل',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-delivery-company-5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-delivery-save')));
      await tester.pumpAndSettle();
      expect(find.text('ملاحظة التوصيل: الطابق الثاني'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testDesktopWidgets(
    '«عرض سعر» saves the invoice as an order for its customer, not as a sale',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? quote;
      var sales = 0;
      mockServer(
        onQuote: (body) => quote = body,
        onRequest: (request) {
          if (request.url.path.endsWith('/pos/orders')) sales++;
        },
      );
      final shared = <(int, String, String?)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(
            user: user,
            sharePdf: (bytes, name, {message}) async =>
                shared.add((bytes.length, name, message)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('pos-tool-عرض سعر'));
      await tester.enterText(
        find.byKey(const Key('pos-barcode-input')),
        '00123',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      // Without a customer it says to pick one: the order is saved in their name.
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-quote-dialog')), findsNothing);
      expect(find.textContaining('اختر الزبون أولاً'), findsOneWidget);
      PosWorkspace workspace() =>
          tester.widget<PosWorkspace>(find.byType(PosWorkspace));
      workspace().onCustomer(5);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos-quote-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('pos-quote-save')));
      await tester.pumpAndSettle();
      expect(sales, 0);
      expect(quote?['customer_id'], 5);
      expect(quote?['branch_id'], 1);
      final items = quote?['items'] as List;
      expect(items.single['product_id'], 1);
      expect(items.single['quantity'], 1);
      // The customer's own price, as the invoice line showed it.
      expect(items.single['price'], 12);
      expect(workspace().cart, isEmpty);
      // Then its PDF is offered, saved or sent on WhatsApp.
      expect(find.byKey(const Key('pos-quote-share')), findsOneWidget);
      // The PDF's fonts, read from the project as the app bundle would.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', (message) async {
            final path = utf8.decode(message!.buffer.asUint8List());
            if (!path.startsWith('assets/fonts/')) return null;
            return ByteData.sublistView(File(path).readAsBytesSync());
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler('flutter/assets', null),
      );
      // An earlier test may have started loading them under the test clock.
      PdfTheme.reset();
      await tester.runAsync(PdfTheme.receipt);
      await tester.tap(find.byKey(const Key('pos-quote-whatsapp')));
      await tester.pumpAndSettle();
      // The PDF is drawn on the device: let it finish outside the test clock.
      for (var i = 0; i < 30 && shared.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
      expect(shared, hasLength(1));
      expect(shared.single.$1, greaterThan(1000));
      expect(shared.single.$2, 'WaslaPOS-quote-ORD-30.pdf');
      expect(shared.single.$3, contains('عرض سعر ORD-30'));
      expect(shared.single.$3, contains('الإجمالي: 12.00'));
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> sellUnderCost(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pos-barcode-input')), '00123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a sale under cost asks for confirmation like the web before it is sent',
    (tester) async {
      Map<String, dynamic>? submitted;
      mockServer(
        lineContract: true,
        costPrice: '12.50',
        canSellBelowCost: true,
        onSale: (body) async {
          submitted = body;
          return response({
            'order': {'id': 9, 'invoice_number': 'SALE-9', 'total': 10},
          }, 201);
        },
      );
      await sellUnderCost(tester);

      expect(submitted, isNull);
      expect(find.byKey(const Key('pos-below-cost-dialog')), findsOneWidget);
      expect(find.text('10.00 / 12.50'), findsOneWidget);
      await tester.tap(find.byKey(const Key('pos-below-cost-cancel')));
      await tester.pumpAndSettle();
      expect(submitted, isNull, reason: 'cancel keeps the invoice open');

      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos-below-cost-confirm')));
      await tester.pumpAndSettle();
      expect(submitted?['total_amount'], 10);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a cashier without the below cost permission cannot save a sale under cost',
    (tester) async {
      Map<String, dynamic>? submitted;
      mockServer(
        lineContract: true,
        costPrice: '12.50',
        canSellBelowCost: false,
        onSale: (body) async {
          submitted = body;
          return response({
            'order': {'id': 9},
          }, 201);
        },
      );
      await sellUnderCost(tester);

      expect(find.byKey(const Key('pos-below-cost-dialog')), findsNothing);
      expect(find.text('لا تملك صلاحية البيع بأقل من التكلفة.'), findsWidgets);
      expect(submitted, isNull);
    },
  );
}

/// Turns on «تجميع الأصناف المتشابهة» for tests that add the same product twice; on Windows
/// it starts off.
Future<void> groupSimilarItems(WidgetTester tester) async {
  final workspace = tester.widget<PosWorkspace>(find.byType(PosWorkspace));
  expect(workspace.mergeSimilar, isFalse);
  workspace.onMergeSimilar!(true);
  await tester.pumpAndSettle();
}
