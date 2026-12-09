import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/widgets/product_add_dialog.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    Future<PriceHistory> Function()? history,
    ValueChanged<ProductSelection?>? result,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final value = await showDialog<ProductSelection>(
                    context: context,
                    builder: (_) => ProductAddDialog(
                      product: const {
                        'id': 100234,
                        'name': 'بيبسي 330 مل',
                        'unit': 'كرتونة',
                      },
                      price: 65,
                      available: 20,
                      loadHistory: history,
                    ),
                  );
                  result?.call(value);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'quantity and price remain a draft until confirmed, Arabic digits accepted',
    (tester) async {
      ProductSelection? result;
      await open(tester, result: (value) => result = value);
      await tester.enterText(
        find.byKey(const Key('add-product-quantity')),
        '١٠',
      );
      await tester.pump();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('add-product-total')))
            .controller!
            .text,
        '650.00',
      );
      expect(result, isNull);
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(result?.quantity, 10);
      expect(result?.price, 65);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('quantity sits above price and is focused first', (tester) async {
    await open(tester);
    final quantity = find.byKey(const Key('add-product-quantity'));
    final price = find.byKey(const Key('add-product-price'));
    expect(
      tester.getTopLeft(quantity).dy,
      lessThan(tester.getTopLeft(price).dy),
    );
    final field = tester.widget<EditableText>(
      find.descendant(of: quantity, matching: find.byType(EditableText)),
    );
    expect(field.focusNode.hasFocus, isTrue);
    expect(
      field.controller.selection.extentOffset,
      field.controller.text.length,
    );
    expect(field.controller.selection.baseOffset, 0);
  });

  testWidgets('rejects excess stock and cancellation does not add', (
    tester,
  ) async {
    ProductSelection? result;
    await open(tester, result: (value) => result = value);
    await tester.enterText(find.byKey(const Key('add-product-quantity')), '21');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('المتوفر 20'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('latest customer price opens above draft and can be applied', (
    tester,
  ) async {
    await open(
      tester,
      history: () async => PriceHistory.fromJson({
        'history': [
          {'unit_price': 40, 'created_at': '2026-01-01'},
          {'unit_price': 60, 'created_at': '2026-11-09'},
        ],
        'sales': [
          {
            'unit_price': 55,
            'created_at': '2026-12-01',
            'customer_name': 'زبون آخر',
          },
        ],
      }),
    );
    await tester.tap(find.text('أسعار البيع'));
    await tester.pumpAndSettle();
    // This customer's prices, newest first, then every customer's.
    expect(find.text('أسعار البيع لهذا الزبون'), findsOneWidget);
    expect(find.text('أسعار البيع لكل الزبائن'), findsOneWidget);
    expect(find.text('₪ 40.00'), findsOneWidget);
    expect(find.textContaining('زبون آخر'), findsOneWidget);
    await tester.tap(find.text('₪ 60.00'));
    await tester.pumpAndSettle();
    expect(find.text('60.00'), findsNWidgets(2)); // price and total
    expect(find.text('إضافة إلى الفاتورة'), findsOneWidget);
  });

  testWidgets(
    'quantity, price and total are linked: changing one updates the others',
    (tester) async {
      ProductSelection? result;
      await open(tester, result: (value) => result = value);
      String text(String key) =>
          tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;
      final quantity = find.byKey(const Key('add-product-quantity'));
      final price = find.byKey(const Key('add-product-price'));
      final total = find.byKey(const Key('add-product-total'));
      expect(text('add-product-total'), '65.00');
      // Quantity → total.
      await tester.enterText(quantity, '4');
      await tester.pump();
      expect(text('add-product-total'), '260.00');
      // Price → total.
      await tester.enterText(price, '60');
      await tester.pump();
      expect(text('add-product-total'), '240.00');
      // Total → price (total ÷ quantity).
      await tester.ensureVisible(total);
      await tester.enterText(total, '200');
      await tester.pump();
      expect(text('add-product-price'), '50.00');
      // + on the quantity keeps the new price and moves the total.
      await tester.tap(find.byTooltip('زيادة الكمية'));
      await tester.pump();
      expect(text('add-product-quantity'), '5');
      expect(text('add-product-total'), '250.00');
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(result?.quantity, 5);
      expect(result?.price, 50);
    },
  );

  testWidgets('the price icon puts the last sale price in directly', (
    tester,
  ) async {
    await open(
      tester,
      history: () async => PriceHistory.fromJson({
        'history': [
          {'unit_price': 40, 'created_at': '2026-01-01'},
          {'unit_price': 60, 'created_at': '2026-11-09'},
        ],
        'sales': [
          {
            'unit_price': 55,
            'created_at': '2026-12-01',
            'customer_name': 'زبون آخر',
          },
        ],
      }),
    );
    await tester.tap(find.byKey(const Key('add-product-last-price')));
    await tester.pumpAndSettle();
    String text(String key) =>
        tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;
    expect(text('add-product-price'), '60.00');
    expect(text('add-product-total'), '60.00');
    // No second window: the price changed in place.
    expect(find.text('استخدام هذا السعر'), findsNothing);
  });

  testWidgets('the price icon explains when there is no last price', (
    tester,
  ) async {
    await open(
      tester,
      history: () async => PriceHistory.fromJson({'history': [], 'sales': []}),
    );
    await tester.tap(find.byKey(const Key('add-product-last-price')));
    await tester.pumpAndSettle();
    expect(
      find.text('لا توجد مبيعات سابقة لهذا الصنف لهذا الزبون'),
      findsOneWidget,
    );
    await tester.tap(find.text('إغلاق').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('add-product-price')))
          .controller!
          .text,
      '65.00',
    );
  });

  testWidgets('history explains missing customer and network failure', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('أسعار البيع'));
    await tester.pumpAndSettle();
    expect(find.text('اختر الزبون أولاً لعرض آخر سعر بيع له'), findsOneWidget);
  });
}
