import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/widgets/product_edit_dialog.dart';

http.Response _json(Object data, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _form({bool currentEditable = true}) => {
  'product': {
    'id': 7,
    'name': 'منظم اكياس قماش',
    'category_id': null,
    'web_category_id': null,
    'cost_price': '1.40',
    'show_in_website': true,
    'barcodes': ['6968774117109'],
  },
  'branch_id': 1,
  'branches': [
    {
      'id': 1,
      'name': 'craze',
      'current': true,
      'editable': currentEditable,
      'retail_price': '3.50',
      'wholesale_price': '0.00',
      'min_wholesale_quantity': 1,
    },
    {
      'id': 2,
      'name': 'فانوس',
      'current': false,
      'editable': true,
      'retail_price': '5.00',
    },
  ],
  'stock_quantity': 0,
  'alert_quantity': 5,
  'can_adjust_stock': true,
  'offers': [
    {'offer_quantity': '3.000', 'offer_price': '10.00', 'end_at': null},
  ],
  'categories': [
    {'id': 4, 'name': 'أدوات'},
  ],
  'web_categories': [],
};

void main() {
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(
      token: 't',
      session: {
        'user': {'id': 1, 'tenant_id': 1, 'branch_id': 1},
      },
    );
    ApiClient.offline.value = false;
  });
  tearDown(() => ApiClient.client.close());

  Future<List<Map<String, dynamic>?>> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final results = <Map<String, dynamic>?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await showProductEditDialog(context, productId: 7, branchId: 1),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets(
    'loads the web form and saves the allowed branch prices, barcodes and a new offer',
    (tester) async {
      Map<String, dynamic>? saved;
      http.Request? loadRequest;
      ApiClient.client = MockClient((request) async {
        if (request.method == 'GET') {
          loadRequest = request;
          return _json(_form());
        }
        saved = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'product': {'id': 7, 'name': saved!['name']},
        });
      });
      final results = await open(tester);

      expect(loadRequest?.url.path, endsWith('/pos/products/7/edit'));
      expect(loadRequest?.url.queryParameters['branch_id'], '1');
      expect(find.byKey(const Key('product-edit-dialog')), findsOneWidget);
      expect(find.text('3 بـ 10.00 · بدون نهاية'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('product-edit-name')),
        'منظم اكياس',
      );
      await tester.enterText(
        find.byKey(const Key('product-edit-retail-current')),
        '4',
      );
      await tester.enterText(
        find.byKey(const Key('product-edit-retail-2')),
        '5.5',
      );
      await tester.ensureVisible(
        find.byKey(const Key('product-edit-add-barcode')),
      );
      await tester.tap(find.byKey(const Key('product-edit-add-barcode')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('product-edit-barcode-1')),
        'NEW1',
      );
      await tester.enterText(
        find.byKey(const Key('product-edit-offer-quantity')),
        '2',
      );
      await tester.enterText(
        find.byKey(const Key('product-edit-offer-price')),
        '7',
      );
      await tester.tap(find.byKey(const Key('product-edit-save')));
      await tester.pumpAndSettle();

      expect(saved?['branch_id'], 1);
      expect(saved?['name'], 'منظم اكياس');
      expect(saved?['cost_price'], 1.4);
      expect(saved?['barcodes'], ['6968774117109', 'NEW1']);
      expect(saved?['branch_prices'], {
        '1': {
          'retail_price': 4,
          'wholesale_price': 0,
          'min_wholesale_quantity': 1,
        },
        '2': {'retail_price': 5.5},
      });
      expect(saved?['offer']['quantity'], 2);
      expect(saved?['offer']['price'], 7);
      expect(saved?['offer']['start_at'], isNotEmpty);
      expect(saved?['show_in_website'], true);
      expect(results.single?['name'], 'منظم اكياس');
      expect(find.byKey(const Key('product-edit-dialog')), findsNothing);
    },
  );

  testWidgets(
    'a branch the user may not price is read-only and takes no offer',
    (tester) async {
      ApiClient.client = MockClient(
        (_) async => _json(_form(currentEditable: false)),
      );
      await open(tester);
      final retail = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('product-edit-retail-current')),
          matching: find.byType(TextField),
        ),
      );
      final offer = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('product-edit-offer-quantity')),
          matching: find.byType(TextField),
        ),
      );
      expect(retail.enabled, isFalse);
      expect(offer.enabled, isFalse);
      expect(
        find.text('لا تملك صلاحية تعديل أسعار هذا الفرع؛ تبقى أسعاره كما هي.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a server refusal stays in the window with its message', (
    tester,
  ) async {
    ApiClient.client = MockClient(
      (request) async => request.method == 'GET'
          ? _json(_form())
          : _json({
              'message': 'invalid',
              'errors': {
                'barcodes': [
                  'الباركود مستخدم مسبقاً في منتج آخر: 6968774117109',
                ],
              },
            }, 422),
    );
    final results = await open(tester);
    await tester.tap(find.byKey(const Key('product-edit-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('product-edit-dialog')), findsOneWidget);
    expect(
      find.text('الباركود مستخدم مسبقاً في منتج آخر: 6968774117109'),
      findsOneWidget,
    );
    expect(results, isEmpty);
  });

  testWidgets('an empty name is refused before anything is sent', (
    tester,
  ) async {
    var puts = 0;
    ApiClient.client = MockClient((request) async {
      if (request.method == 'PUT') puts++;
      return _json(_form());
    });
    await open(tester);
    await tester.enterText(find.byKey(const Key('product-edit-name')), ' ');
    await tester.tap(find.byKey(const Key('product-edit-save')));
    await tester.pumpAndSettle();
    expect(find.text('أدخل اسم المنتج'), findsOneWidget);
    expect(puts, 0);
  });

  testWidgets(
    'an older server without the endpoint says the API needs updating',
    (tester) async {
      ApiClient.client = MockClient(
        (_) async => _json({'message': 'Not Found'}, 404),
      );
      await open(tester);
      expect(find.byKey(const Key('product-edit-load-error')), findsOneWidget);
      expect(
        find.text(
          'يلزم تحديث API على الاستضافة لتفعيل تعديل المنتج من التطبيق.',
        ),
        findsOneWidget,
      );
    },
  );
}
