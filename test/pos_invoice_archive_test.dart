import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/models/sale_data.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/api_exception.dart';
import 'package:waslapos_app/services/pos_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const branch = 4;
  Map<String, dynamic> invoice(int id, String at) => {
    'id': id,
    'invoice_number': 'A-$id',
    'created_at': at,
    'editable_in_pos': true,
    'items': [
      {'product_id': 1, 'quantity': 1, 'unit_price': id},
    ],
  };
  final server = [
    invoice(10, '2026-12-01T09:00:00Z'),
    invoice(11, '2026-12-02T09:00:00Z'),
    invoice(12, '2026-12-03T09:00:00Z'),
  ];
  late int calls;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(
      token: 'token',
      session: {
        'user': {'id': 1, 'tenant_id': 1, 'branch_id': branch},
      },
    );
    calls = 0;
    ApiClient.client = MockClient((request) async {
      calls++;
      final json = {'content-type': 'application/json; charset=utf-8'};
      if (request.url.path.endsWith('/pos/invoices/recent')) {
        expect(request.url.queryParameters['branch_id'], '$branch');
        return http.Response(
          jsonEncode({'orders': server.reversed.toList()}),
          200,
          headers: json,
        );
      }
      expect(request.url.path, endsWith('/pos/invoices'));
      return http.Response(
        jsonEncode({'order': server.last}),
        200,
        headers: json,
      );
    });
  });

  tearDown(() => ApiClient.setWorkOffline(false));

  Future<Map<String, dynamic>> open({
    Map<String, dynamic>? current,
    bool newer = false,
    String? search,
  }) => PosService().fetchInvoice(
    branch,
    current: current,
    before: current == null || newer
        ? null
        : (current['id'] is int ? current['id'] as int : null),
    after: current != null && newer
        ? (current['id'] is int ? current['id'] as int : null)
        : null,
    search: search,
  );

  test(
    'without internet the saved invoices are browsed and searched',
    () async {
      expect(await PosService().downloadRecentInvoices(branch), 3);
      await ApiClient.setWorkOffline(true);
      final before = calls;

      final latest = await open();
      expect(latest['id'], 12);
      expect(
        latest['editable_in_pos'],
        isFalse,
        reason: 'editing needs the server',
      );
      final older = await open(current: latest);
      expect(older['id'], 11);
      expect((await open(current: older, newer: true))['id'], 12);
      expect((await open(search: 'a-10'))['id'], 10);
      await expectLater(
        open(current: await open(search: 'A-10')),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('لا توجد فاتورة أقدم'),
          ),
        ),
      );
      await expectLater(open(search: 'A-99'), throwsA(isA<ApiException>()));
      expect(calls, before, reason: 'nothing is asked of the server');
    },
  );

  test('a sale made on this device is in the timeline, newest first', () async {
    await PosService().downloadRecentInvoices(branch);
    await ApiClient.offlineStore!.saveOperation({
      'status': 'queued',
      'endpoint': 'pos/orders',
      'created_at': '2026-12-04T09:00:00Z',
      'payload': {
        'branch_id': branch,
        'operation_uuid': 'op-1',
        'customer_id': 7,
      },
      // As SyncService.enqueue keeps it: the lines sent to the server, without name or cost.
      'order': {
        'id': 'local:op-1',
        'invoice_number': 'OFF-1',
        'offline_pending': true,
        'items': [
          {'product_id': 5, 'quantity': 2, 'price': 2.5, 'is_gift': false},
        ],
      },
      'items': [
        {
          'product_id': 5,
          'name': 'شاي',
          'price': 3,
          'discount': .5,
          'quantity': 2,
          'cost_price': '1.75',
        },
      ],
    });
    await ApiClient.setWorkOffline(true);

    final local = await open();
    expect(local['invoice_number'], 'OFF-1');
    expect(local['customer_id'], 7);
    expect(local['items'], [
      {
        'product_id': 5,
        'name': 'شاي',
        'unit': null,
        'quantity': 2,
        'unit_price': 2.5,
        'is_gift': false,
        'cost_price': '1.75',
        'offer_quantity': null,
        'offer_price': null,
      },
    ]);
    // What the POS opens it into, and what the cost window reads.
    final line = SaleData.heldLines(local).single;
    expect(line['name'], 'شاي');
    expect(SaleData.number(line['cost_price']), 1.75);
    expect((await open(current: local))['id'], 12);
  });

  test('an invoice opened online is kept for later', () async {
    await open();
    await ApiClient.setWorkOffline(true);
    expect((await open())['id'], 12);
  });

  test('with nothing kept, it says how to keep invoices', () async {
    await ApiClient.setWorkOffline(true);
    await expectLater(
      open(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          contains('جهّز العمل دون اتصال'),
        ),
      ),
    );
  });
}
