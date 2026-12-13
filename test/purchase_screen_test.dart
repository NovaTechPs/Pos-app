import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/purchase_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/pdf_theme.dart';

/// «فاتورة مشتريات» on Windows: saved online, kept on the device offline, browsed and edited.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  Map<String, dynamic>? sent;
  var serverUp = true;
  final requests = <http.Request>[];
  final printed = <String>[];
  final shared = <(String, String?)>[];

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
    'created_device': 'Windows · الكاشير 1',
    'items': [
      {
        'product_id': 1,
        'name': 'إبريق شاي',
        'quantity': 10,
        'bonus': 2,
        'price': 6,
        'discount': 0,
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
    serverUp = true;
    requests.clear();
    printed.clear();
    shared.clear();
    ApiClient.client = MockClient((request) async {
      if (!serverUp) throw http.ClientException('no route');
      requests.add(request);
      final path = request.url.path;
      if (path.endsWith('/pos/purchases/search')) {
        return json({
          'purchases': [
            {
              'id': 5,
              'reference_number': 'P5',
              'invoice_date': '2026-12-01',
              'supplier_name': 'مورد الأواني',
              'branch_name': 'الرئيسي',
              'total': 60,
            },
          ],
        });
      }
      if (path.endsWith('/pos/purchases/5/pdf')) {
        return http.Response.bytes(
          utf8.encode('%PDF-1.4'),
          200,
          headers: {
            'content-type': 'application/pdf',
            'x-print-paper': request.url.queryParameters['paper'] ?? 'a4',
          },
        );
      }
      if (path.endsWith('/pos/purchases/5') && request.method == 'DELETE') {
        return json({
          'message':
              'تم حذف فاتورة المشتريات P5 وسحب مخزونها وتعديل رصيد المورد.',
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
            {'id': 9, 'name': 'زبون نقدي', 'type': 'customer'},
            {
              'id': 7,
              'name': 'مورد الأواني',
              'type': 'supplier',
              'current_balance': 125.5,
            },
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
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PurchaseScreen(
            user: user,
            printPdf: (Uint8List bytes, String paper) async =>
                printed.add(paper),
            sharePdf: (
              Uint8List bytes,
              String fileName, {
              String? message,
            }) async => shared.add((fileName, message)),
          ),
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

  /// Scans a barcode into «الرقم أو الباركود», then adds the entry row as it stands.
  Future<void> scan(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const Key('purchase-code')), code);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('purchase-entry-add')));
    await tester.pumpAndSettle();
  }

  String field(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

  String amount(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey('purchase-$key'))).data!;

  testWidgets('the entry row adds a line like the web and saves it online', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('فاتورة جديدة'), findsOne);
    // Saving needs a supplier first.
    await tester.tap(find.byKey(const Key('purchase-save')));
    await tester.pumpAndSettle();
    expect(
      find.text('لا يمكن حفظ فاتورة المشتريات بدون اسم المورد.'),
      findsOne,
    );
    await pickSupplier(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('purchase-supplier-balance')))
          .data,
      '125.50',
    );
    // A name typed in the entry row lists products; Enter picks one at its cost.
    await tester.enterText(find.byKey(const Key('purchase-search')), 'إبريق');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('purchase-product-1')), findsOne);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field(tester, 'purchase-entry-cost'), '6.00');
    // Quantity, then bonus, then the line's total: a total of 55 for 10 sets the cost to 5.5.
    await tester.enterText(
      find.byKey(const Key('purchase-entry-quantity')),
      '10',
    );
    await tester.enterText(find.byKey(const Key('purchase-entry-bonus')), '2');
    await tester.pumpAndSettle();
    expect(field(tester, 'purchase-entry-total'), '60.00');
    await tester.enterText(find.byKey(const Key('purchase-entry-total')), '55');
    expect(field(tester, 'purchase-entry-cost'), '5.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field(tester, 'purchase-line-1-quantity'), '10');
    expect(field(tester, 'purchase-line-1-total'), '55.00');
    // The same product again is a new line, as on the web.
    await scan(tester, '729001');
    expect(find.byKey(const Key('purchase-line-1-quantity')), findsNWidgets(2));
    await tester.tap(find.byTooltip('حذف السطر').last);
    await tester.pumpAndSettle();
    // A 10% invoice discount: 55 − 5.5 = 49.5.
    await tester.enterText(find.byKey(const Key('purchase-discount')), '10');
    await tester.tap(find.byKey(const Key('purchase-discount-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('%').last);
    await tester.pumpAndSettle();
    expect(amount(tester, 'عدد الأصناف'), '1');
    expect(amount(tester, 'إجمالي قبل الخصم'), '55.00');
    expect(amount(tester, 'الخصم الإجمالي'), '5.50');
    expect(amount(tester, 'الإجمالي'), '49.50');
    expect(amount(tester, 'المتبقي'), '49.50');
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(sent?['supplier_id'], 7);
    expect(sent?['branch_id'], 3);
    expect(sent?['paid_amount'], 0);
    expect(sent?['discount'], 10);
    expect(sent?['discount_type'], 'percentage');
    expect(sent?['items'], [
      {
        'product_id': 1,
        'quantity': 10,
        'bonus': 2,
        'price': 5.5,
        'discount': 0,
      },
    ]);
    expect(sent?['operation_uuid'], isNotEmpty);
    expect(sent?.containsKey('purchase_id'), isFalse);
    expect(find.textContaining('تم حفظ فاتورة المشتريات P6'), findsOne);
    // A new empty invoice is ready.
    expect(find.byKey(const Key('purchase-line-1-quantity')), findsNothing);
    expect(find.text('اختر المورد'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«حفظ وتسديد» saves the invoice with its payment voucher', (
    tester,
  ) async {
    await open(tester);
    await pickSupplier(tester);
    await scan(tester, '729001');
    await tester.tap(find.byKey(const Key('purchase-save-settle')));
    await tester.pumpAndSettle();
    expect(find.text('سند صرف للفاتورة'), findsOne);
    await tester.enterText(
      find.byKey(const Key('purchase-settle-amount')),
      '4',
    );
    await tester.tap(find.byKey(const Key('purchase-settle-save')));
    await tester.pumpAndSettle();
    expect(sent?['paid_amount'], 4);
    expect(sent?['payment_method'], 'cash');
    expect(find.textContaining('تم حفظ فاتورة المشتريات P6'), findsOne);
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
    // «حفظ وواتساب» without internet still sends the device's own PDF.
    // The device PDF's fonts, read from the project as the app bundle would.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
          final path = utf8.decode(message!.buffer.asUint8List());
          if (!path.startsWith('assets/fonts/')) return null;
          return ByteData.sublistView(File(path).readAsBytesSync());
        });
    await tester.runAsync(PdfTheme.load);
    await tester.tap(find.byKey(const Key('purchase-whatsapp')));
    await tester.pumpAndSettle();
    // The PDF is drawn on the device: let it finish outside the test clock.
    for (var i = 0; i < 20 && shared.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    expect(
      find.textContaining('حُفظت فاتورة المشتريات على الجهاز دون إنترنت'),
      findsOne,
    );
    expect(shared.single.$1, 'WaslaPOS-OFF000001.pdf');
    expect(
      shared.single.$2,
      startsWith('فاتورة مشتريات OFF000001\nالمورد: مورد الأواني'),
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
    await tester.tap(find.byKey(const Key('purchase-previous')));
    await tester.pumpAndSettle();
    expect(find.text('محفوظة'), findsOne);
    expect(find.text('P5'), findsWidgets);
    expect(find.text('أُنشئت من: Windows · الكاشير 1'), findsOne);
    expect(find.text('14.00'), findsOne);
    // 60 total, 20 paid: 40 left.
    expect(amount(tester, 'المتبقي'), '40.00');
    final quantity = find.byKey(const Key('purchase-line-1-quantity'));
    expect(tester.widget<TextField>(quantity).enabled, isFalse);
    await tester.tap(find.byKey(const Key('purchase-edit')));
    await tester.pumpAndSettle();
    expect(find.text('تعديل فاتورة'), findsOne);
    await tester.enterText(quantity, '4');
    await tester.tap(find.byKey(const Key('purchase-save')));
    await tester.pumpAndSettle();
    expect(sent?['purchase_id'], 5);
    expect(sent?['items'][0]['quantity'], 4);
    expect(find.textContaining('تم تعديل فاتورة المشتريات P5'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«استعلام» lists saved purchases and opens the one picked', (
    tester,
  ) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pumpAndSettle();
    expect(find.text('استعلام عن فواتير المشتريات السابقة'), findsOne);
    expect(find.text('P5 · مورد الأواني'), findsOne);
    await tester.tap(find.byKey(const ValueKey('purchase-invoice-result-5')));
    await tester.pumpAndSettle();
    expect(
      requests.last.url.queryParameters['search'],
      '5',
      reason: 'the picked invoice opens by its id',
    );
    expect(find.text('محفوظة'), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved purchase prints the web PDF and can be deleted', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('purchase-previous')));
    await tester.pumpAndSettle();
    // F6 on a saved invoice prints it: the server's PDF, on the store's paper.
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(printed, ['a4']);
    await tester.tap(find.byKey(const Key('purchase-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طباعة حرارية (حجم نقطة البيع)'));
    await tester.pumpAndSettle();
    expect(printed, ['a4', '80mm']);

    // «واتساب» sends the web PDF with a short message; «حفظ PDF» saves it.
    await tester.tap(find.byKey(const Key('purchase-whatsapp')));
    await tester.pumpAndSettle();
    expect(shared.single.$1, 'WaslaPOS-P5.pdf');
    expect(
      shared.single.$2,
      'فاتورة مشتريات P5\nالمورد: مورد الأواني\nالإجمالي: 60.00\nشكراً لتعاملكم معنا',
    );
    await tester.tap(find.byKey(const Key('purchase-pdf')));
    await tester.pumpAndSettle();
    expect(shared.last, ('WaslaPOS-P5.pdf', null));

    await tester.tap(find.byKey(const Key('purchase-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('purchase-delete-confirm')));
    await tester.pumpAndSettle();
    expect(requests.last.method, 'DELETE');
    expect(requests.last.url.path, endsWith('/pos/purchases/5'));
    expect(
      find.text('تم حذف فاتورة المشتريات P5 وسحب مخزونها وتعديل رصيد المورد.'),
      findsOne,
    );
    expect(find.text('فاتورة جديدة'), findsOne);
    expect(tester.takeException(), isNull);
  });
}
