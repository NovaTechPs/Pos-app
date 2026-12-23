import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/account_notes_screen.dart';
import 'package:waslapos_app/screens/daily_settlement_screen.dart';
import 'package:waslapos_app/screens/exchange_rates_screen.dart';
import 'package:waslapos_app/screens/purchase_returns_screen.dart';
import 'package:waslapos_app/services/accounts_service.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/stock_service.dart';
import 'package:waslapos_app/services/sync_service.dart';
import 'package:waslapos_app/widgets/customer_picker.dart';

/// Purchase returns, notes, the daily settlement and exchange rates, with and without internet.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  const service = AccountsService();
  var online = true;
  late List<(String, String, Map<String, dynamic>)> sent;
  late Map<String, Object> pages;

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  final savedReturn = {
    'id': 5,
    'branch_id': 3,
    'reference_number': 'PR5',
    'party_id': 9,
    'party_name': 'مورد السكر',
    'date': '2026-12-01',
    'discount_type': 'fixed',
    'discount_rate': 0,
    'tax_percent': 16,
    'total': 8,
    'paid': 3,
    'payment_method': 'cash',
    'can_change': true,
    'items': [
      {'product_id': 7, 'name': 'سكر', 'quantity': 2, 'bonus': 0, 'price': 4},
    ],
  };

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
    ApiClient.offline.value = false;
    online = true;
    sent = [];
    pages = {
      'purchase-returns': {
        'returns': {
          'data': [savedReturn],
          'last_page': 1,
        },
      },
      'purchase-returns/returnable': {
        'unlimited': false,
        'show_tax': false,
        'remaining': {'7': 6},
        'costs': {'7': 5},
      },
      'account-notes': {
        'can': {'create': true, 'edit': true, 'delete': true},
        'notes': {
          'data': [
            {
              'id': 2,
              'type': 'debit',
              'note_number': 'DN-000002',
              'party_id': 9,
              'party_name': 'مورد السكر',
              'amount': 12,
              'note_date': '2026-12-01',
            },
          ],
          'last_page': 1,
        },
      },
      'daily-settlement': {
        'day': {
          'settled': false,
          'open_shifts': 0,
          'closed_shifts': 1,
          'total_sales': 150,
          'total_returns': 0,
          'expected_cash': 150,
          'actual_cash': 150,
          'difference': 0,
          'notes': '',
          'shifts': [
            {
              'id': 1,
              'user': 'سامي',
              'status': 'closed',
              'opened_at': '08:00',
              'closed_at': '16:00',
              'total_sales': 150,
              'actual_cash': 150,
              'difference': 0,
            },
          ],
        },
      },
      'exchange-rates': {
        'rates': {
          'jod_to_ils': '5.1000',
          'usd_to_ils': '3.7000',
          'updated_at': '',
        },
      },
    };
    ApiClient.client = MockClient((request) async {
      if (!online) throw http.ClientException('Failed host lookup');
      final path = request.url.path.split('/api/').last;
      if (path.startsWith('sale-operations/')) return json({}, 404);
      if (request.method == 'GET') {
        return json(pages[path] ?? {'theme': 'x'});
      }
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      sent.add((request.method, path, body));
      if (path.startsWith('exchange-rates')) {
        return json({'rates': body});
      }
      return json({
        'message': 'تم',
        path.startsWith('account-notes') ? 'note' : 'return': {
          ...body,
          'id': 77,
        },
      });
    });
  });
  tearDown(() {
    ApiClient.workOffline.value = false;
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  final stock = StockService(
    loadCatalog: (_) async => [
      {
        'id': 5,
        'name': 'غذاء',
        'products': [
          {
            'id': 7,
            'name': 'سكر',
            'cost_price': '4.00',
            'barcodes': [
              {'barcode': '111'},
            ],
            'stock_quantity': 10,
          },
        ],
      },
    ],
  );
  Future<List<dynamic>> parties() async => [
    {'id': 8, 'name': 'زبون', 'type': 'customer', 'current_balance': 0},
    {'id': 9, 'name': 'مورد السكر', 'type': 'supplier', 'current_balance': 50},
  ];

  void goOffline() {
    online = false;
    ApiClient.offline.value = true;
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, int party) async {
    tester.widget<CustomerPicker>(find.byType(CustomerPicker)).onChanged(party);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    final field = find.byKey(ValueKey(key));
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump();
  }

  Widget returns() => PurchaseReturnsScreen(
    user: user,
    service: service,
    stock: stock,
    parties: parties,
  );

  group('purchase returns', () {
    testWidgets(
      'one made offline is listed, moves the stock and is sent once',
      (tester) async {
        await open(tester, returns());
        await tester.runAsync(() => service.returnable(3, 9));
        goOffline();
        await tester.tap(find.text('مردود جديد'));
        await tester.pumpAndSettle();
        await choose(tester, 9);
        await tester.enterText(find.byKey(const Key('product-search')), '111');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        await type(tester, 'return-quantity-7', '7');
        expect(
          find.textContaining('المتبقي من مشتريات هذا الحساب 6'),
          findsOneWidget,
        );
        await type(tester, 'return-quantity-7', '11');
        expect(find.textContaining('المتوفر في الفرع 10'), findsOneWidget);
        await type(tester, 'return-quantity-7', '3');
        await type(tester, 'return-bonus-7', '1');
        expect(find.textContaining('يرفض الخادم'), findsNothing);
        await type(tester, 'return-discount', '1');
        await type(tester, 'return-paid', '15');
        await tester.tap(find.byKey(const Key('return-save')));
        await tester.pump();
        expect(find.textContaining('أكبر من قيمة المردود'), findsOneWidget);
        await type(tester, 'return-paid', '4');
        // The last price from this supplier: 3 × 5 − 1.
        expect(find.text('حفظ المردود · 14.00'), findsOneWidget);
        await tester.tap(find.byKey(const Key('return-save')));
        await tester.pumpAndSettle();
        expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
        await tester.runAsync(() async {
          expect(await StockService.pendingStock(3), {7: -4.0});
          // A second return sees what the first one takes.
          final limits = await service.returnable(3, 9);
          expect((limits!['remaining'] as Map)[7], 2);
          online = true;
          await SyncService.synchronize();
        });
        final (method, path, body) = sent.single;
        expect((method, path), ('POST', 'purchase-returns'));
        expect(body['party_id'], 9);
        expect((body['paid'], body['discount_rate']), (4, 1));
        expect(body['items'], [
          {'product_id': 7, 'quantity': 3, 'bonus': 1, 'price': 5},
        ]);
        expect(body['operation_uuid'], isNotNull);
      },
    );

    testWidgets('editing keeps its tax and counts its own goods as available', (
      tester,
    ) async {
      await open(tester, returns());
      await tester.tap(find.text('مورد السكر'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تعديل'));
      await tester.pumpAndSettle();
      await type(tester, 'return-quantity-7', '6');
      expect(find.textContaining('يرفض الخادم'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('الخروج دون حفظ المردود؟'), findsOneWidget);
      await tester.tap(find.text('متابعة المردود'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('return-save')));
      await tester.pumpAndSettle();
      final (method, path, body) = sent.single;
      expect((method, path), ('PUT', 'purchase-returns/5'));
      expect((body['tax_percent'], body['paid']), (16, 3));
      expect(find.byType(PurchaseReturnEditor), findsNothing);
    });

    test('changing or deleting a saved one is refused offline', () async {
      ApiClient.workOffline.value = true;
      goOffline();
      await expectLater(
        service.updatePurchaseReturn(5, {'branch_id': 3}),
        throwsException,
      );
      await expectLater(service.deletePurchaseReturn(3, 5), throwsException);
      expect(await SyncService.unsent(), isEmpty);
    });
  });

  testWidgets('a note made offline is listed, then sent once', (tester) async {
    await open(tester, AccountNotesScreen(key: UniqueKey(), parties: parties));
    goOffline();
    await tester.tap(find.text('إشعار جديد'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-note-save')));
    await tester.pump();
    expect(find.text('اختر الزبون أو المورد.'), findsOneWidget);
    await choose(tester, 9);
    expect(find.text('يزيد ما علينا للمورد.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('new-note-amount')), '25');
    await tester.tap(find.byKey(const Key('new-note-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);
    await tester.runAsync(() async {
      online = true;
      await SyncService.synchronize();
    });
    final (_, path, body) = sent.single;
    expect(path, 'account-notes');
    expect((body['type'], body['party_id'], body['amount']), ('credit', 9, 25));
  });

  group('daily settlement', () {
    testWidgets('is approved after confirming, with what was shown', (
      tester,
    ) async {
      await open(tester, const DailySettlementScreen(user: user));
      expect(find.text('سامي'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('settlement-cash')), '140');
      await tester.pump();
      expect(find.text('عجز'), findsOneWidget);
      await tester.tap(find.byKey(const Key('settlement-approve')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.byKey(const Key('record-save')));
      await tester.pumpAndSettle();
      final body = sent.single.$3;
      expect((body['actual_cash'], body['expected_cash']), (140, 150));
    });

    testWidgets('waits for open shifts', (tester) async {
      ((pages['daily-settlement']! as Map)['day'] as Map)['open_shifts'] = 1;
      await open(tester, const DailySettlementScreen(user: user));
      expect(find.textContaining('يوجد 1 شيفت مفتوح'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('settlement-approve')))
            .onPressed,
        isNull,
      );
    });

    test('waits for what this device has not sent', () async {
      goOffline();
      await service.addNote({
        'type': 'credit',
        'party_id': 9,
        'amount': 1,
        'note_date': '2026-12-01',
      }, partyName: 'مورد');
      online = true;
      ApiClient.offline.value = false;
      await expectLater(
        service.approveSettlement(
          3,
          '2026-12-01',
          actualCash: 1,
          expectedCash: 1,
          notes: '',
        ),
        throwsException,
      );
      expect(sent.where((call) => call.$2 == 'daily-settlement'), isEmpty);
    });
  });

  testWidgets('rates are saved online and convert offline', (tester) async {
    await open(tester, const ExchangeRatesScreen());
    expect(find.text('₪ 510.00'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('rate-jod')), '5.2');
    await tester.pump();
    await tester.tap(find.byKey(const Key('rates-save')));
    await tester.pumpAndSettle();
    expect(sent.single.$1, 'PUT');
    ApiClient.workOffline.value = true;
    goOffline();
    await open(tester, ExchangeRatesScreen(key: UniqueKey()));
    // The rates just saved, not the ones read before them.
    expect(find.text('₪ 520.00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rates-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('يحتاج الاتصال بالخادم'), findsOneWidget);
    expect(sent, hasLength(1));
  });

  testWidgets('the accounts pages fit a phone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    (pages['purchase-returns/returnable']! as Map)['show_tax'] = true;
    for (final screen in <Widget>[
      returns(),
      PurchaseReturnEditor(
        branchId: 3,
        service: service,
        stock: stock,
        parties: parties,
        saved: savedReturn,
      ),
      AccountNotesScreen(parties: parties),
      const DailySettlementScreen(user: user),
      const ExchangeRatesScreen(),
    ]) {
      await open(tester, screen);
      expect(tester.takeException(), isNull);
    }
    await open(tester, AccountNotesScreen(key: UniqueKey(), parties: parties));
    await tester.tap(find.text('إشعار جديد'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
