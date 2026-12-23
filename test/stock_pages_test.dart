import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/categories_screen.dart';
import 'package:waslapos_app/screens/offers_screen.dart';
import 'package:waslapos_app/screens/products_screen.dart';
import 'package:waslapos_app/screens/stock_counts_screen.dart';
import 'package:waslapos_app/screens/stock_movements_screen.dart';
import 'package:waslapos_app/screens/stock_transfers_screen.dart';
import 'package:waslapos_app/screens/stock_vouchers_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/management_service.dart';
import 'package:waslapos_app/services/stock_service.dart';
import 'package:waslapos_app/services/sync_service.dart';

/// Products, categories, stocktakes and transfer approval, with and without internet.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  var online = true;
  late List<(String, String, Map<String, dynamic>)> sent;
  late Map<String, Object> pages;
  late List<Uri> read;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Map<String, dynamic> product(int id, String name, num stock, String code) => {
    'id': id,
    'name': name,
    'category_id': 5,
    'cost_price': '4.00',
    'barcodes': [
      {'barcode': code},
    ],
    'branches': [
      {
        'id': 3,
        'pivot': {
          'branch_id': 3,
          'retail_price': '10.00',
          'wholesale_price': '8.00',
          'min_wholesale_quantity': 6,
          'alert_quantity': '3',
          'stock_quantity': stock,
        },
      },
    ],
  };
  final transfer = {
    'id': 1,
    'transfer_number': 'TRF-1',
    'status': 'pending',
    'from_branch_id': 3,
    'to_branch_id': 4,
    'from_branch': {'id': 3, 'name': 'الرئيسي'},
    'to_branch': {'id': 4, 'name': 'الثاني'},
    'items': [
      {
        'product_id': 7,
        'quantity': '2.000',
        'product': {'name': 'سكر'},
      },
    ],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    online = true;
    sent = [];
    read = [];
    pages = {
      'offers': {
        'can_edit': true,
        'offers': {
          'data': [
            {
              'id': 2,
              'product_id': 7,
              'offer_quantity': '3.000',
              'offer_price': '25.00',
              'retail_price': 10,
              'start_at': '2026-01-05T08:30:00.000000Z',
              'end_at': null,
              'is_active': true,
              'product': {'id': 7, 'name': 'سكر'},
            },
          ],
          'last_page': 1,
        },
      },
      'stock/vouchers': {
        'vouchers': {
          'data': [
            {
              'id': 5,
              'voucher_number': 'SOUT-5',
              'type': 'out',
              'created_at': '2026-12-01T08:30:00.000000Z',
              'items': [
                {
                  'product_id': 7,
                  'quantity': '4.000',
                  'unit_cost': '4.00',
                  'product': {'name': 'سكر'},
                },
              ],
            },
          ],
          'last_page': 1,
        },
      },
      'stock/movements': {
        'movements': {
          'data': [
            {
              'id': 1,
              'name': 'سكر',
              'source_type': 'stock_out',
              'source_reference': 'SOUT-5',
              'quantity_before': 14,
              'quantity': -4,
              'quantity_after': 10,
              'time': '2026-12-01 10:30',
            },
          ],
          'last_page': 1,
        },
      },
      'categories': {
        'categories': [
          {'id': 5, 'name': 'غذاء', 'is_active': true, 'products_count': 2},
        ],
      },
      'stock/counts': {
        'counts': {'data': <Object>[], 'last_page': 1},
      },
      'stock/transfers': {
        'transfers': [transfer],
      },
    };
    ApiClient.client = MockClient((request) async {
      if (!online) throw http.ClientException('Failed host lookup');
      final path = request.url.path.split('/api/').last;
      if (path.startsWith('sale-operations/')) return json({}, 404);
      if (request.method == 'GET') {
        read.add(request.url);
        return json(pages[path] ?? {'theme': 'x'});
      }
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      sent.add((request.method, path, body));
      final key = path.startsWith('categories')
          ? 'category'
          : path.startsWith('stock/counts')
          ? 'count'
          : path.startsWith('stock/transfers')
          ? 'transfer'
          : path.startsWith('offers')
          ? 'offer'
          : path.startsWith('stock/vouchers')
          ? 'voucher'
          : path == 'pos/orders'
          ? 'order'
          : 'product';
      return json({
        'message': 'تم',
        key: {...body, 'id': 77},
      });
    });
  });
  tearDown(() {
    ApiClient.workOffline.value = false;
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  final service = StockService(
    loadCatalog: (_) async => [
      {
        'id': 5,
        'name': 'غذاء',
        'products': [product(7, 'سكر', 10, '111'), product(8, 'رز', 0, '222')],
      },
    ],
  );

  void goOffline() {
    online = false;
    ApiClient.offline.value = true;
  }

  Future<void> sync() async {
    online = true;
    await SyncService.synchronize();
  }

  Future<void> queue(
    String endpoint,
    Map<String, dynamic> payload, {
    String uuid = 'op-1',
    String status = 'queued',
  }) => SyncService.enqueueAction(
    store: ApiClient.offlineStore!,
    operationUuid: uuid,
    endpoint: endpoint,
    resultKey: 'order',
    payload: payload,
    order: const {},
    status: status,
  );

  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  double stockOf(Map<String, dynamic> page, int id) =>
      ((page['products'] as List).firstWhere(
            (row) => row['id'] == id,
          ) as Map)['stock_quantity'].toDouble()
          as double;

  group('stock of unsent documents', () {
    test(
      'sales take, purchases and good returns add, damaged ones do not',
      () async {
        goOffline();
        await queue('pos/orders', {
          'branch_id': 3,
          'items': [
            {'product_id': 7, 'quantity': 2},
            {'product_id': 7, 'quantity': -1, 'condition': 'resellable'},
            {'product_id': 8, 'quantity': -4, 'condition': 'damaged'},
          ],
        });
        await queue('pos/sales-invoices', {
          'branch_id': 3,
          'items': [
            {'product_id': 7, 'quantity': 1, 'bonus': 1},
          ],
        }, uuid: 'op-2');
        await queue('pos/purchases', {
          'branch_id': 3,
          'items': [
            {'product_id': 8, 'quantity': 5, 'bonus': 1},
          ],
        }, uuid: 'op-3');
        await queue('pos/orders', {
          'branch_id': 4,
          'items': [
            {'product_id': 7, 'quantity': 9},
          ],
        }, uuid: 'op-4');
        expect(await StockService.pendingStock(3), {7: -3.0, 8: 6.0});
        final page = await service.products(3);
        expect(stockOf(page, 7), 7);
        expect(stockOf(page, 8), 6);
      },
    );

    test(
      'an approved transfer leaves one branch and enters the other',
      () async {
        goOffline();
        await const ManagementService().answerTransfer(transfer, approve: true);
        expect(await StockService.pendingStock(3), {7: -2.0});
        expect(await StockService.pendingStock(4), {7: 2.0});
      },
    );

    test('cancelling moves stock back only for an approved transfer', () async {
      goOffline();
      await const ManagementService().answerTransfer(transfer, approve: false);
      expect(await StockService.pendingStock(3), isEmpty);
      await const ManagementService().answerTransfer({
        ...transfer,
        'id': 2,
        'status': 'completed',
      }, approve: false);
      expect(await StockService.pendingStock(3), {7: 2.0});
    });
  });

  group('counts', () {
    test(
      'one made offline waits behind the sales and names what they took',
      () async {
        goOffline();
        await queue('pos/orders', {
          'branch_id': 3,
          'items': [
            {'product_id': 7, 'quantity': 1},
          ],
        });
        expect(await service.approveCount(3, {7: 8, 8: 0}), isNull);
        final record = (await SyncService.unsent()).last;
        expect(record['endpoint'], 'stock/counts');
        expect(record['payload']['approve'], isTrue);
        expect(record['payload']['items'], [
          {'product_id': 7, 'counted_quantity': 8.0, 'pending_quantity': -1.0},
          {'product_id': 8, 'counted_quantity': 0.0},
        ]);
        await sync();
        final count = sent.where((row) => row.$2 == 'stock/counts').single;
        expect(sent.first.$2, 'pos/orders');
        expect(count.$3['offline_sold_at'], isNotNull);
      },
    );

    test(
      'a product already counted here, or in an unclear sale, is refused',
      () async {
        goOffline();
        await service.approveCount(3, {7: 8});
        await expectLater(service.approveCount(3, {7: 8}), throwsException);
        await queue('pos/orders', {
          'branch_id': 3,
          'items': [
            {'product_id': 8, 'quantity': 1},
          ],
        }, status: 'uncertain');
        await expectLater(service.approveCount(3, {8: 1}), throwsException);
        expect(await SyncService.unsent(), hasLength(2));
      },
    );

    testWidgets('scanning counts up, is kept on the device, and is approved', (
      tester,
    ) async {
      await open(tester, StockCountsScreen(user: user, service: service));
      await tester.tap(find.text('جرد جديد'));
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('product-search'));
      for (var scan = 0; scan < 2; scan++) {
        await tester.enterText(search, '111');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      expect(find.text('النظام 10 · الفرق -8'), findsOneWidget);
      await tester.enterText(search, '999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('لا يوجد صنف بالباركود 999'), findsOneWidget);

      // Leaving keeps the count; it continues where it was.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.text('متابعة الجرد'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('count-quantity-7')),
        '9',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('count-approve')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.byKey(const Key('record-save')));
      await tester.pumpAndSettle();

      expect(sent.single.$2, 'stock/counts');
      expect(sent.single.$3['items'], [
        {'product_id': 7, 'counted_quantity': 9},
      ]);
      expect(find.text('اعتُمد الجرد وعُدّل المخزون.'), findsOneWidget);
      expect(find.text('جرد جديد'), findsOneWidget);
      expect(await service.localDraft(3), isNull);
    });
  });

  group('products', () {
    testWidgets('are searched and filtered', (tester) async {
      await open(tester, ProductsScreen(user: user, service: service));
      expect(find.text('سكر'), findsOneWidget);
      expect(find.text('رز'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('record-search')), '222');
      await tester.pump();
      expect(find.text('سكر'), findsNothing);
      await tester.enterText(find.byKey(const Key('record-search')), '');
      await tester.tap(find.byKey(const Key('product-stock')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نافد').last);
      await tester.pumpAndSettle();
      expect(find.text('سكر'), findsNothing);
      expect(find.text('رز'), findsOneWidget);
    });

    testWidgets('an offline edit keeps and sends only what changed', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      goOffline();
      await open(tester, ProductsScreen(user: user, service: service));
      await tester.tap(find.text('سكر'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('product-edit-retail-current')),
        '12',
      );
      await tester.tap(find.byKey(const Key('product-edit-save')));
      await tester.pumpAndSettle();
      expect(find.text('12.00'), findsOneWidget);
      expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);

      await tester.runAsync(sync);
      final (method, path, body) = sent.single;
      expect((method, path), ('POST', 'pos/products/7'));
      expect(body['_method'], 'PUT');
      expect(body['changes_only'], isTrue);
      expect(body['branch_prices'], {
        '3': {'retail_price': 12},
      });
      for (final untouched in [
        'name',
        'barcodes',
        'stock_quantity',
        'cost_price',
      ]) {
        expect(body.containsKey(untouched), isFalse, reason: untouched);
      }
    });

    testWidgets('one added offline is listed until it is sent', (tester) async {
      goOffline();
      await open(tester, ProductsScreen(user: user, service: service));
      await tester.tap(find.text('إضافة منتج'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('field-name')), 'شاي');
      await tester.enterText(find.byKey(const Key('field-retail_price')), '6');
      await tester.tap(find.byKey(const Key('record-save')));
      await tester.pumpAndSettle();
      expect(find.text('شاي'), findsOneWidget);
      expect(find.text('6.00'), findsOneWidget);
      await tester.runAsync(sync);
      expect(sent.single.$2, 'pos/products');
      expect(sent.single.$3['retail_price'], 6);
      expect(await SyncService.unsent(), isEmpty);
    });
  });

  testWidgets(
    'categories: an edit offline shows at once and is sent as a PUT',
    (tester) async {
      await open(tester, CategoriesScreen(service: service));
      expect(find.text('2 منتج'), findsOneWidget);
      goOffline();
      await tester.tap(find.text('غذاء'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('field-name')), 'أغذية');
      await tester.tap(find.byKey(const Key('record-save')));
      await tester.pumpAndSettle();
      expect(find.text('أغذية'), findsOneWidget);
      expect(find.text('2 منتج · بانتظار الإرسال'), findsOneWidget);
      await tester.runAsync(sync);
      expect(sent.single.$2, 'categories/5');
      expect(sent.single.$3['_method'], 'PUT');
    },
  );

  testWidgets('a transfer is approved after confirming', (tester) async {
    await open(tester, const StockTransfersScreen(user: user));
    await tester.tap(find.text('الرئيسي ← الثاني'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اعتماد'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.byKey(const Key('record-save')));
    await tester.pumpAndSettle();
    expect(sent.single.$2, 'stock/transfers/1/approve');
    expect(sent.single.$3['branch_id'], 3);
    expect(find.text('اعتُمد التحويل وتحرك المخزون.'), findsOneWidget);
  });

  group('offers', () {
    testWidgets('one added offline is listed, then sent with whole days', (
      tester,
    ) async {
      await open(tester, OffersScreen(user: user, service: service));
      expect(find.text('3 بـ 25.00'), findsOneWidget);
      goOffline();
      await tester.tap(find.text('إضافة عرض'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('product-search')), '222');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('عرض على رز'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('field-offer_quantity')),
        '2',
      );
      await tester.enterText(find.byKey(const Key('field-offer_price')), '15');
      await tester.tap(find.byKey(const Key('record-save')));
      await tester.pumpAndSettle();
      expect(find.text('2 بـ 15.00'), findsOneWidget);
      expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
      await tester.runAsync(sync);
      final body = sent.single.$3;
      expect(sent.single.$2, 'offers');
      expect(body['product_id'], 8);
      expect(body['start_at'], endsWith(' 00:00:00'));
      expect(body['end_at'], isNull);
      expect(body.containsKey('retail_price'), isFalse);
    });

    testWidgets(
      'an edit keeps the untouched start hour and sends a new price',
      (tester) async {
        await open(tester, OffersScreen(user: user, service: service));
        await tester.tap(find.text('سكر'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('field-retail_price')),
          '11',
        );
        await tester.tap(find.byKey(const Key('record-save')));
        await tester.pumpAndSettle();
        final (method, path, body) = sent.single;
        expect((method, path), ('PUT', 'offers/2'));
        expect(body['start_at'], '2026-01-05T08:30:00.000000Z');
        expect(body['retail_price'], 11);
        expect(body.containsKey('product_id'), isFalse);
      },
    );

    testWidgets('are read-only for a user who may not set prices', (
      tester,
    ) async {
      (pages['offers']! as Map)['can_edit'] = false;
      await open(tester, OffersScreen(user: user, service: service));
      expect(find.text('إضافة عرض'), findsNothing);
      expect(find.byTooltip('حذف'), findsNothing);
      await tester.tap(find.text('سكر'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('record-save')), findsNothing);
    });
  });

  group('stock vouchers', () {
    testWidgets(
      'one made offline is listed, moves the stock and is sent once',
      (tester) async {
        await open(tester, StockVouchersScreen(user: user, service: service));
        goOffline();
        await tester.tap(find.text('سند جديد'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('سند إخراج'));
        final search = find.byKey(const Key('product-search'));
        await tester.enterText(search, '111');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('voucher-quantity-7')),
          '11',
        );
        await tester.pump();
        expect(find.textContaining('يرفض الخادم'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('voucher-quantity-7')),
          '3',
        );
        await tester.pump();
        expect(find.textContaining('يرفض الخادم'), findsNothing);
        await tester.tap(find.byKey(const Key('voucher-save')));
        await tester.pumpAndSettle();
        expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
        await tester.runAsync(() async {
          expect(await StockService.pendingStock(3), {7: -3.0});
          await sync();
        });
        expect(sent.single.$2, 'stock/vouchers');
        expect(sent.single.$3['type'], 'out');
        expect(sent.single.$3['items'], [
          {'product_id': 7, 'quantity': 3, 'unit_cost': 4},
        ]);
      },
    );

    test('a kept incoming voucher adds to the stock', () async {
      goOffline();
      await service.addVoucher(
        {
          'branch_id': 3,
          'type': 'in',
          'items': [
            {'product_id': 8, 'quantity': 6, 'unit_cost': 1},
          ],
        },
        names: {8: 'رز'},
      );
      expect(await StockService.pendingStock(3), {8: 6.0});
    });

    testWidgets(
      'editing counts its own quantity as available and asks before leaving',
      (tester) async {
        await open(tester, StockVouchersScreen(user: user, service: service));
        await tester.tap(find.text('سند إخراج SOUT-5'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تعديل'));
        await tester.pumpAndSettle();
        expect(find.text('المتوفر 14'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('voucher-quantity-7')),
          '14',
        );
        await tester.pump();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('الخروج دون حفظ السند؟'), findsOneWidget);
        await tester.tap(find.text('متابعة السند'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('voucher-save')));
        await tester.pumpAndSettle();
        final (method, path, body) = sent.single;
        expect((method, path), ('PUT', 'stock/vouchers/5'));
        expect(body['items'], [
          {'product_id': 7, 'quantity': 14, 'unit_cost': 4},
        ]);
        expect(find.byType(StockVoucherEditor), findsNothing);
      },
    );

    testWidgets('editing one is refused offline, with nothing kept', (
      tester,
    ) async {
      ApiClient.workOffline.value = true;
      goOffline();
      await expectLater(
        service.updateVoucher(5, {'branch_id': 3}),
        throwsException,
      );
      await tester.runAsync(
        () async => expect(await SyncService.unsent(), isEmpty),
      );
    });
  });

  testWidgets('movements open on this month and are searched on the server', (
    tester,
  ) async {
    await open(tester, StockMovementsScreen(user: user, service: service));
    expect(find.text('سند إخراج SOUT-5\n2026-12-01 10:30'), findsOneWidget);
    expect(find.text('قبل 14 · بعد 10'), findsOneWidget);
    final first = read.lastWhere((uri) => uri.path.endsWith('movements'));
    expect(first.queryParameters['from'], endsWith('-01'));
    expect(first.queryParameters['branch_id'], '3');
    await tester.enterText(
      find.byKey(const Key('record-filter-search')),
      'سكر',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final searched = read.lastWhere((uri) => uri.path.endsWith('movements'));
    expect(searched.queryParameters['search'], 'سكر');
    expect(searched.queryParameters['from'], first.queryParameters['from']);
    // The saved copy opens without internet.
    goOffline();
    await tester.tap(find.byTooltip('تحديث'));
    await tester.pumpAndSettle();
    expect(find.text('قبل 14 · بعد 10'), findsOneWidget);
  });

  testWidgets('the new pages fit a phone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final screen in <Widget>[
      ProductsScreen(user: user, service: service),
      CategoriesScreen(service: service),
      StockCountsScreen(user: user, service: service),
      StockCountEditor(branchId: 3, service: service),
      OffersScreen(user: user, service: service),
      StockVouchersScreen(user: user, service: service),
      StockVoucherEditor(
        branchId: 3,
        service: service,
        voucher:
            ((pages['stock/vouchers']! as Map)['vouchers'] as Map)['data'][0]
                as Map<String, dynamic>,
      ),
      StockMovementsScreen(user: user, service: service),
      const StockTransfersScreen(user: user),
    ]) {
      await open(tester, screen);
      expect(tester.takeException(), isNull);
    }
  });
}
