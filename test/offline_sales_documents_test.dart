import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/invoice_status_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/api_config.dart';
import 'package:waslapos_app/services/automatic_sync.dart';
import 'package:waslapos_app/services/checkout_service.dart';
import 'package:waslapos_app/services/customer_service.dart';
import 'package:waslapos_app/services/network_status.dart';
import 'package:waslapos_app/services/return_service.dart';
import 'package:waslapos_app/services/shift_service.dart';
import 'package:waslapos_app/services/sync_service.dart';
import 'package:waslapos_app/services/wholesale_service.dart';

/// Sales invoices and receipts work online when the server answers and are
/// kept on the device and sent later when it does not.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(
      token: 'token-1',
      session: {
        'user': {'id': 1, 'tenant_id': 1, 'branch_id': 3},
      },
    );
    ApiClient.offline.value = false;
  });
  tearDown(() {
    ApiClient.offline.value = false;
    ApiClient.client.close();
  });

  http.Response json(Object data, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  void noNetwork() => ApiClient.client = MockClient(
    (_) async =>
        throw http.ClientException("Failed host lookup: 'waslapos.app'"),
  );

  final invoice = <String, dynamic>{
    'branch_id': 3,
    'customer_id': 9,
    'items': [
      {'product_id': 2, 'quantity': 3, 'price': 10},
    ],
    'discount_amount': 5,
    'paid_amount': 10,
    'payment_method': 'cash',
  };
  final receipt = <String, dynamic>{
    'branch_id': 3,
    'customer_id': 9,
    'amount': 40,
    'payment_method': 'cash',
    'payment_date': '2026-11-22',
  };
  CheckoutService invoices() => CheckoutService(
    scope: 'sales-invoice-test',
    offlineEndpoint: 'pos/orders',
    requireOfflineShift: false,
    send: (payload) => ApiClient.post(
      Uri.parse('${ApiConfig.baseUrl}/pos/orders'),
      body: payload,
    ),
  );
  CheckoutService receipts() => CheckoutService(
    scope: 'receipt-test',
    resultKey: 'voucher',
    offlineEndpoint: 'wholesale/receipts',
    requireOfflineShift: false,
    send: (payload) => ApiClient.post(
      Uri.parse('${ApiConfig.baseUrl}/wholesale/receipts'),
      body: payload,
    ),
  );

  test(
    'the sales catalog loads from the device when the server cannot be reached',
    () async {
      ApiClient.client = MockClient(
        (_) async => json({
          'products': [
            {
              'id': 2,
              'name': 'قهوة',
              'price': 10,
              'stock_quantity': 4,
              'min_wholesale_quantity': 1,
            },
          ],
          'workspace_version': 1,
        }),
      );
      expect(await WholesaleService().fetchProducts(3), hasLength(1));

      // Opening the app again from scratch with no internet keeps the saved session and catalog.
      ApiClient.client.close();
      await ApiClient.initialize();
      expect(ApiClient.user?['id'], 1);
      noNetwork();
      final offline = await WholesaleService().fetchProducts(3);
      expect(offline.single['name'], 'قهوة');
      expect(ApiClient.offline.value, isTrue);
    },
  );

  test('without internet a sales invoice and a receipt are kept on the device, then sent once online', () async {
    noNetwork();
    final savedInvoice = await invoices().checkout(
      payload: invoice,
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    expect(savedInvoice['success'], isTrue);
    expect(savedInvoice['queued'], isTrue);
    expect(savedInvoice['order']['offline_pending'], isTrue);
    expect(savedInvoice['order']['total'], 25.0);
    expect(savedInvoice['order']['paid_amount'], 10);

    final savedReceipt = await receipts().checkout(
      payload: receipt,
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    expect(savedReceipt['queued'], isTrue);
    expect(savedReceipt['order']['amount'], 40);
    expect(savedReceipt['order']['voucher_number'], isNotEmpty);

    final pending = await ApiClient.offlineStore!.pendingOperations();
    expect(pending.map((row) => row['endpoint']), [
      'pos/orders',
      'wholesale/receipts',
    ]);
    expect(pending.every((row) => row['requires_shift'] == false), isTrue);
    expect(
      pending.every(
        (row) => !(row['payload'] as Map).containsKey('offline_shift_id'),
      ),
      isTrue,
    );

    final posted = <String>[];
    ApiClient.client = MockClient((request) async {
      if (request.method == 'POST') {
        posted.add(request.url.path);
        final body = jsonDecode(request.body) as Map;
        expect(body['operation_uuid'], isNotEmpty);
        return request.url.path.endsWith('/wholesale/receipts')
            ? json({
                'voucher': {'id': 71, 'voucher_number': 'RCV-71'},
              }, 201)
            : json({
                'order': {'id': 51, 'invoice_number': 'INV-51'},
              }, 201);
      }
      return json({'theme': 'blue'});
    });
    await SyncService.synchronize();

    expect(posted, ['/api/pos/orders', '/api/wholesale/receipts']);
    final records = await ApiClient.offlineStore!.operations();
    expect(records.map((row) => row['status']), everyElement('confirmed'));
    expect(records.map((row) => row['order']['id']), containsAll([51, 71]));
    expect(ApiClient.offline.value, isFalse);
  });

  test('with internet documents go straight to the server', () async {
    var posts = 0;
    ApiClient.client = MockClient((request) async {
      if (request.method == 'GET') return json({'active_shift': null});
      posts++;
      return json({
        'order': {'id': 8, 'invoice_number': 'INV-8'},
      }, 201);
    });
    final saved = await invoices().checkout(
      payload: invoice,
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    expect(saved['success'], isTrue);
    expect(saved['queued'], isNull);
    expect(posts, 1);
    expect(await ApiClient.offlineStore!.pendingOperations(), isEmpty);
  });

  test('editing a saved invoice or receipt still needs the server', () async {
    ApiClient.offline.value = true;
    noNetwork();
    final edit = await invoices().checkout(
      payload: {...invoice, 'invoice_id': 5},
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    expect(edit['success'], isFalse);
    expect(edit['message'], contains('يحتاج اتصالًا'));
    final receiptEdit = await receipts().checkout(
      payload: {...receipt, 'receipt_id': 6},
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    expect(receiptEdit['success'], isFalse);
    expect(await ApiClient.offlineStore!.pendingOperations(), isEmpty);
  });

  test('once offline, or when the network answers nothing, the saved copy opens without the long wait', () async {
    final catalog = {
      'products': [
        {'id': 2, 'name': 'قهوة', 'price': 10, 'stock_quantity': 4},
      ],
      'workspace_version': 1,
    };
    ApiClient.client = MockClient((_) async => json(catalog));
    await WholesaleService().fetchProducts(3);

    // Known offline: no request at all.
    var requests = 0;
    ApiClient.client = MockClient((_) async {
      requests++;
      return json(catalog);
    });
    ApiClient.offline.value = true;
    expect(await WholesaleService().fetchProducts(3), hasLength(1));
    expect(requests, 0);

    // Wi-Fi without internet: the request hangs, the saved copy is used after the short wait.
    ApiClient.offline.value = false;
    final previousWait = ApiClient.savedCopyWait;
    ApiClient.savedCopyWait = const Duration(milliseconds: 50);
    addTearDown(() => ApiClient.savedCopyWait = previousWait);
    ApiClient.client = MockClient((_) => Completer<http.Response>().future);
    final watch = Stopwatch()..start();
    expect(await WholesaleService().fetchProducts(3), hasLength(1));
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    expect(ApiClient.offline.value, isTrue);
  });

  test('the Android shell sends saved documents by itself once the network returns', () async {
    final network = _FakeNetwork(isAvailable: false);
    final sync = AutomaticSync(
      network: network,
      interval: const Duration(hours: 1),
    );
    addTearDown(sync.dispose);
    noNetwork();
    await sync.start();
    expect(ApiClient.offline.value, isTrue);

    await invoices().checkout(
      payload: invoice,
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    ApiClient.client = MockClient(
      (request) async => request.method == 'POST'
          ? json({
              'order': {'id': 51, 'invoice_number': 'INV-51'},
            }, 201)
          : json({'theme': 'blue'}),
    );
    network.change(true);
    await Future<void>.delayed(Duration.zero); // the network event arrives
    await sync.tick();

    final record = (await ApiClient.offlineStore!.operations()).single;
    expect(record['status'], 'confirmed');
    expect(ApiClient.offline.value, isFalse);
  });

  testWidgets(
    'the invoice status section shows what reached the system with its system number',
    (tester) async {
      await tester.runAsync(() async {
        noNetwork();
        await invoices().checkout(
          payload: invoice,
          receiptItems: const [],
          cashierName: 'مندوب',
          customerName: 'معالي ستور',
        );
        await receipts().checkout(
          payload: receipt,
          receiptItems: const [],
          cashierName: 'مندوب',
          customerName: 'معالي ستور',
        );
        // Only the invoice reaches the system; the receipt keeps waiting.
        ApiClient.client = MockClient((request) async {
          if (request.url.path.endsWith('/pos/orders')) {
            return json({
              'order': {'id': 51, 'invoice_number': 'A3-5', 'total': 25},
            }, 201);
          }
          if (request.method == 'POST') {
            throw http.ClientException('connection lost');
          }
          return json({'theme': 'blue'});
        });
        await SyncService.synchronize().catchError((_) {});
      });
      await tester.pumpWidget(const MaterialApp(home: InvoiceStatusScreen()));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.text('فاتورة مبيعات OFF000001'), findsOneWidget);
      expect(
        find.textContaining('مرحّلة — فاتورة مبيعات رقم A3-5 على النظام'),
        findsOneWidget,
      );
      expect(find.text('سند قبض OFF000002'), findsOneWidget);
      expect(find.textContaining('لم تُرحّل'), findsWidgets);
      expect(find.textContaining('معالي ستور'), findsNWidgets(2));

      await tester.tap(find.text('مرحّلة (1)'));
      await tester.pump();
      expect(find.text('فاتورة مبيعات OFF000001'), findsOneWidget);
      expect(find.text('سند قبض OFF000002'), findsNothing);

      await tester.tap(find.text('لم تُرحّل (1)'));
      await tester.pump();
      expect(find.text('فاتورة مبيعات OFF000001'), findsNothing);
      expect(find.text('سند قبض OFF000002'), findsOneWidget);
    },
  );

  test('a document the server rejects during sync stays for review', () async {
    noNetwork();
    await invoices().checkout(
      payload: invoice,
      receiptItems: const [],
      cashierName: 'مندوب',
    );
    ApiClient.client = MockClient(
      (request) async => request.method == 'POST'
          ? json({'message': 'الكمية غير متوفرة'}, 422)
          : json({'theme': 'blue'}),
    );
    await SyncService.synchronize();
    final record = (await ApiClient.offlineStore!.operations()).single;
    expect(record['status'], 'rejected');
    expect(record['message'], 'الكمية غير متوفرة');
  });

  test('a refused offline sale does not hold back the others and is sent again on the next run', () async {
    noNetwork();
    for (final note in ['first', 'second', 'third']) {
      final saved =
          await CheckoutService(
            scope: 'queue-$note',
            offlineEndpoint: 'pos/orders',
            requireOfflineShift: false,
          ).checkout(
            payload: {...invoice, 'notes': note},
            receiptItems: const [],
            cashierName: 'كاشير',
          );
      expect(saved['queued'], isTrue);
    }
    // Back online: the server refuses the first (a rule since dropped) and saves the others.
    var refuseFirst = true;
    final saved = <String>[];
    var id = 100;
    ApiClient.client = MockClient((request) async {
      if (request.method != 'POST') return json({'theme': 'blue'});
      final body = Map<String, dynamic>.from(jsonDecode(request.body));
      if (refuseFirst && body['notes'] == 'first') {
        return json({'message': 'ليس لديك صلاحية تغيير سعر قهوة.'}, 422);
      }
      saved.add('${body['notes']}');
      return json({
        'order': {'id': ++id, 'invoice_number': 'A1-$id'},
      }, 201);
    });
    ApiClient.offline.value = false;
    await SyncService.synchronize();
    final records = await ApiClient.offlineStore!.operations();
    final byNote = {
      for (final record in records)
        '${record['payload']['notes']}': '${record['status']}',
    };
    expect(byNote, {
      'first': 'rejected',
      'second': 'confirmed',
      'third': 'confirmed',
    });
    expect(saved, ['second', 'third']);

    // The app starts again after the server update: the refused sale is sent once more.
    refuseFirst = false;
    SyncService.resetRejectedRetry();
    await SyncService.synchronizeAutomatically();
    final first = (await ApiClient.offlineStore!.operations()).firstWhere(
      (record) => record['payload']['notes'] == 'first',
    );
    expect(first['status'], 'confirmed');
    expect(saved, ['second', 'third', 'first']);
  });

  test(
    'a return for an invoice opened before is kept offline and sent later',
    () async {
      final order = {
        'id': 40,
        'branch_id': 3,
        'invoice_number': 'INV-40',
        'items': [
          {'id': 5, 'product_id': 2, 'unit_price': 10, 'remaining_quantity': 3},
        ],
      };
      ApiClient.client = MockClient((_) async => json({'order': order}));
      final returns = ReturnService();
      expect((await returns.findInvoice('INV-40'))?['id'], 40);

      noNetwork();
      ApiClient.offline.value = true;
      // Looked up once online, the invoice opens again without internet.
      expect((await returns.findInvoice('INV-40'))?['id'], 40);
      await expectLater(
        returns.findInvoice('INV-41'),
        throwsA(
          isA<Exception>().having(
            (e) => '$e',
            'message',
            contains('لم تُفتح على هذا الجهاز'),
          ),
        ),
      );
      final saved = await returns
          .journal(3)
          .checkout(
            payload: {
              'branch_id': 3,
              'original_order_id': 40,
              'items': [
                {
                  'product_id': 2,
                  'original_order_item_id': 5,
                  'quantity': 1,
                  'price': 10,
                },
              ],
              'subtotal': 10,
              'total_amount': 10,
              'reason': '',
            },
            receiptItems: const [],
            cashierName: 'كاشير',
          );
      expect(saved['queued'], isTrue);
      expect(saved['order']['total'], 10);

      final posted = <String>[];
      ApiClient.client = MockClient((request) async {
        if (request.method == 'POST') {
          posted.add(request.url.path);
          return json({
            'return_order': {'id': 90, 'invoice_number': 'RET-90'},
          }, 201);
        }
        return json({'theme': 'blue'});
      });
      await SyncService.synchronize();
      expect(posted, ['/api/orders/returns']);
      expect((await SyncService.records()).single['status'], 'confirmed');
    },
  );

  group('a customer added without internet', () {
    Future<Map<String, dynamic>> addOffline() async {
      noNetwork();
      ApiClient.offline.value = true;
      final added = await CustomerService().createCustomer(
        name: 'زبون جديد',
        phone: '0590000000',
      );
      expect(added['queued'], isTrue);
      return Map<String, dynamic>.from(added['customer']);
    }

    test(
      'is sent first, and its invoice carries the number the server gave it',
      () async {
        // The customer list saved earlier.
        ApiClient.client = MockClient(
          (_) async => json({
            'customers': [
              {'id': 9, 'name': 'قديم'},
            ],
          }),
        );
        await CustomerService().fetchCustomers();

        final customer = await addOffline();
        expect(customer['id'], lessThan(0));
        final listed = await CustomerService().fetchCustomers(
          preferCache: true,
        );
        expect(listed.map((row) => row['name']), ['قديم', 'زبون جديد']);

        final sale = await invoices().checkout(
          payload: {...invoice, 'customer_id': customer['id']},
          receiptItems: const [],
          cashierName: 'مندوب',
        );
        expect(sale['queued'], isTrue);

        final posted = <String, Map>{};
        ApiClient.client = MockClient((request) async {
          if (request.method != 'POST') return json({'theme': 'blue'});
          final body = jsonDecode(request.body) as Map;
          posted[request.url.path] = body;
          return request.url.path.endsWith('/customers')
              ? json({
                  'customer': {'id': 77, 'name': body['name']},
                }, 201)
              : json({
                  'order': {'id': 51, 'invoice_number': 'INV-51'},
                }, 201);
        });
        await SyncService.synchronize();

        expect(posted.keys, ['/api/customers', '/api/pos/orders']);
        expect(posted['/api/customers']!['branch_id'], 3);
        expect(posted['/api/customers']!['operation_uuid'], isNotEmpty);
        expect(posted['/api/pos/orders']!['customer_id'], 77);
        final records = await SyncService.records();
        expect(records.map((row) => row['status']), everyElement('confirmed'));
        // The saved list still shows the customer, now with its server number.
        final after = await CustomerService().fetchCustomers(preferCache: true);
        expect(after.map((row) => row['id']), [9, 77]);

        // A later sale for the same customer goes straight out with the server number.
        ApiClient.offline.value = false;
        ApiClient.client = MockClient((request) async {
          if (request.method == 'GET') return json({'active_shift': null});
          posted['later'] = jsonDecode(request.body) as Map;
          return json({
            'order': {'id': 52, 'invoice_number': 'INV-52'},
          }, 201);
        });
        final later = await invoices().checkout(
          payload: {...invoice, 'customer_id': customer['id']},
          receiptItems: const [],
          cashierName: 'مندوب',
        );
        expect(later['queued'], isNull);
        expect(posted['later']!['customer_id'], 77);
      },
    );

    test(
      'an invoice for it made online waits for it and follows it out',
      () async {
        final customer = await addOffline();
        final posted = <String>[];
        ApiClient.offline.value = false;
        ApiClient.client = MockClient((request) async {
          if (request.method != 'POST') return json({'theme': 'blue'});
          posted.add(request.url.path);
          return request.url.path.endsWith('/customers')
              ? json({
                  'customer': {'id': 78},
                }, 201)
              : json({
                  'order': {'id': 53, 'invoice_number': 'INV-53'},
                }, 201);
        });
        final sale = await invoices().checkout(
          payload: {...invoice, 'customer_id': customer['id']},
          receiptItems: const [],
          cashierName: 'مندوب',
        );
        expect(sale['queued'], isTrue);
        await SyncService.synchronize();
        expect(posted, ['/api/customers', '/api/pos/orders']);
      },
    );

    test('a connection lost while adding it is asked about before it is sent again', () async {
      final lookedUp = <String>[];
      ApiClient.client = MockClient((request) async {
        throw http.ClientException('connection reset');
      });
      final added = await CustomerService().createCustomer(name: 'زبون');
      expect(added['queued'], isTrue);
      expect((await SyncService.records()).single['status'], 'uncertain');

      var posts = 0;
      ApiClient.client = MockClient((request) async {
        if (request.url.path.contains('/sale-operations/')) {
          lookedUp.add(request.url.path);
          return json({'message': 'not found'}, 404);
        }
        posts++;
        return json({
          'customer': {'id': 79},
        }, 201);
      });
      await SyncService.synchronize();
      expect(lookedUp, hasLength(1));
      expect(posts, 1);
      expect((await SyncService.records()).single['status'], 'confirmed');
    });

    test('refused by the server, its invoice is held for review', () async {
      final customer = await addOffline();
      await invoices().checkout(
        payload: {...invoice, 'customer_id': customer['id']},
        receiptItems: const [],
        cashierName: 'مندوب',
      );
      final posted = <String>[];
      ApiClient.client = MockClient((request) async {
        posted.add(request.url.path);
        return json({
          'message': 'الاسم مطلوب',
          'errors': {
            'name': ['الاسم مطلوب'],
          },
        }, 422);
      });
      await SyncService.synchronize();
      expect(posted, ['/api/customers']);
      final records = await SyncService.records();
      expect(records.map((row) => row['status']), everyElement('rejected'));
      expect(
        records.firstWhere((row) => row['endpoint'] == 'pos/orders')['message'],
        contains('لم يُحفظ الزبون الجديد'),
      );
    });
  });

  group('a shift without internet', () {
    CheckoutService sales() => CheckoutService(
      scope: 'pos-shift-test',
      offlineEndpoint: 'pos/orders',
      send: (payload) => ApiClient.post(
        Uri.parse('${ApiConfig.baseUrl}/pos/orders'),
        body: payload,
      ),
    );
    Future<Map<String, dynamic>> sell(Object? shiftId, String note) =>
        sales().checkout(
          payload: {...invoice, 'notes': note},
          receiptItems: const [],
          cashierName: 'كاشير',
          offlineShiftId: shiftId,
        );

    test(
      'is opened, sold in, closed and opened again, then sent in that order',
      () async {
        noNetwork();
        ApiClient.offline.value = true;
        final shifts = ShiftService();
        final opened = await shifts.openShift(branchId: 3, openingCash: 50);
        expect(opened['queued'], isTrue);
        final first = opened['shift'] as Map<String, dynamic>;
        expect(first['id'], lessThan(0));
        expect((await shifts.fetchActiveShift(3))?['id'], first['id']);

        expect((await sell(first['id'], 'one'))['queued'], isTrue);
        final closed = await shifts.closeShift(
          shiftId: first['id'],
          actualCash: 60,
          expectedCash: 99,
          branchId: 3,
        );
        expect(closed['queued'], isTrue);
        expect(await shifts.fetchActiveShift(3), isNull);

        final second =
            (await shifts.openShift(branchId: 3, openingCash: 0))['shift']
                as Map<String, dynamic>;
        expect((await sell(second['id'], 'two'))['queued'], isTrue);

        final sent = <(String, Map)>[];
        var nextShift = 500;
        ApiClient.client = MockClient((request) async {
          if (request.method != 'POST') return json({'theme': 'blue'});
          final body = jsonDecode(request.body) as Map;
          final path = request.url.path.replaceFirst('/api/', '');
          sent.add((path, body));
          return switch (path) {
            'shifts/open' => json({
              'shift': {'id': ++nextShift, 'status': 'open'},
            }, 201),
            'shifts/close' => json({
              'shift': {'id': body['shift_id'], 'status': 'closed'},
            }),
            _ => json({
              'order': {'id': sent.length, 'invoice_number': 'INV'},
            }, 201),
          };
        });
        await SyncService.synchronize();

        expect(sent.map((row) => row.$1), [
          'shifts/open',
          'pos/orders',
          'shifts/close',
          'shifts/open',
          'pos/orders',
        ]);
        expect(sent[0].$2['opening_cash'], 50);
        expect(sent[0].$2['offline_sold_at'], isNotEmpty);
        expect(sent[1].$2['offline_shift_id'], 501);
        expect(sent[2].$2['shift_id'], 501);
        expect(sent[2].$2['actual_cash'], 60);
        // The server works out the expected cash from what reached it.
        expect(sent[2].$2.containsKey('expected_cash'), isFalse);
        expect(sent[4].$2['offline_shift_id'], 502);
        expect(
          (await SyncService.records()).map((row) => row['status']),
          everyElement('confirmed'),
        );

        // Still offline afterwards: the device knows the second shift's own number.
        noNetwork();
        expect((await shifts.fetchActiveShift(3))?['id'], 502);
      },
    );

    test(
      'closing online while its sales wait keeps the close behind them',
      () async {
        noNetwork();
        ApiClient.offline.value = true;
        expect((await sell(40, 'waiting'))['queued'], isTrue);

        final sent = <String>[];
        ApiClient.offline.value = false;
        ApiClient.client = MockClient((request) async {
          if (request.method != 'POST') return json({'theme': 'blue'});
          sent.add(request.url.path);
          return request.url.path.endsWith('/shifts/close')
              ? json({
                  'shift': {'id': 40, 'status': 'closed'},
                })
              : json({
                  'order': {'id': 61, 'invoice_number': 'INV-61'},
                }, 201);
        });
        final closed = await ShiftService().closeShift(
          shiftId: 40,
          actualCash: 30,
          branchId: 3,
        );
        expect(closed['queued'], isTrue);
        await SyncService.synchronize();
        expect(sent, ['/api/pos/orders', '/api/shifts/close']);
      },
    );

    test(
      'when a shift is already open on the server, its sales join that one',
      () async {
        noNetwork();
        ApiClient.offline.value = true;
        final shift =
            (await ShiftService().openShift(
                  branchId: 3,
                  openingCash: 0,
                ))['shift']
                as Map<String, dynamic>;
        await sell(shift['id'], 'joined');
        final sent = <String, Map>{};
        ApiClient.client = MockClient((request) async {
          if (request.url.path.endsWith('/shifts/active')) {
            return json({
              'active_shift': {'id': 900, 'status': 'open'},
            });
          }
          sent[request.url.path] = jsonDecode(request.body) as Map;
          return request.url.path.endsWith('/shifts/open')
              ? json({
                  'message': 'يوجد بالفعل وردية مفتوحة لك في هذا الفرع.',
                }, 409)
              : json({
                  'order': {'id': 62, 'invoice_number': 'INV-62'},
                }, 201);
        });
        await SyncService.synchronize();
        expect(sent['/api/pos/orders']!['offline_shift_id'], 900);
        expect(
          (await SyncService.records()).map((row) => row['status']),
          everyElement('confirmed'),
        );
      },
    );

    test(
      'refused by the server, the sales made in it wait for review',
      () async {
        noNetwork();
        ApiClient.offline.value = true;
        final shift =
            (await ShiftService().openShift(
                  branchId: 3,
                  openingCash: 0,
                ))['shift']
                as Map<String, dynamic>;
        await sell(shift['id'], 'orphan');
        final sent = <String>[];
        ApiClient.client = MockClient((request) async {
          sent.add(request.url.path);
          return json({'message': 'الفرع غير موجود'}, 422);
        });
        await SyncService.synchronize();
        expect(sent, ['/api/shifts/open']);
        final records = await SyncService.records();
        expect(records.map((row) => row['status']), everyElement('rejected'));
        expect(
          records.firstWhere(
            (row) => row['endpoint'] == 'pos/orders',
          )['message'],
          contains('لم تُفتح الوردية المحلية'),
        );
      },
    );

    test(
      'a close the server already made does not hold back what follows',
      () async {
        noNetwork();
        ApiClient.offline.value = true;
        await ShiftService().closeShift(
          shiftId: 40,
          actualCash: 0,
          branchId: 3,
        );
        final next =
            (await ShiftService().openShift(
                  branchId: 3,
                  openingCash: 0,
                ))['shift']
                as Map<String, dynamic>;
        await sell(next['id'], 'after');
        final sent = <String>[];
        ApiClient.client = MockClient((request) async {
          sent.add(request.url.path);
          return switch (request.url.path.replaceFirst('/api/', '')) {
            'shifts/close' => json({
              'message': 'هذه الوردية مغلقة بالفعل.',
            }, 409),
            'shifts/open' => json({
              'shift': {'id': 41},
            }, 201),
            _ => json({
              'order': {'id': 63, 'invoice_number': 'INV-63'},
            }, 201),
          };
        });
        await SyncService.synchronize();
        expect(sent, [
          '/api/shifts/close',
          '/api/shifts/open',
          '/api/pos/orders',
        ]);
      },
    );
  });
}

class _FakeNetwork implements NetworkStatusSource {
  _FakeNetwork({required this.isAvailable});
  bool isAvailable;
  final _changes = StreamController<bool>.broadcast();

  void change(bool available) {
    isAvailable = available;
    _changes.add(available);
  }

  @override
  Future<bool> get available async => isAvailable;

  @override
  Stream<bool> get changes => _changes.stream;
}
