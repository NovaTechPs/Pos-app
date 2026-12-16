import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/screens/dashboard_screen.dart';
import 'package:waslapos_app/screens/pos_screen.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/api_config.dart';
import 'package:waslapos_app/services/api_exception.dart';
import 'package:waslapos_app/services/dashboard_service.dart';
import 'package:waslapos_app/services/report_center_service.dart';
import 'package:waslapos_app/services/saved_copy.dart';
import 'package:waslapos_app/services/sync_service.dart';
import 'package:waslapos_app/services/visit_service.dart';
import 'package:waslapos_app/widgets/pos_workspace.dart';

/// Pages that are only read open from their last copy without internet, and the cashier's
/// quick expense and receipt are kept on the device and sent later.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = <String, dynamic>{'id': 1, 'tenant_id': 1, 'branch_id': 3};
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(token: 'token-1', session: {'user': user});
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
    (_) async => throw http.ClientException('Failed host lookup'),
  );
  const reports = ReportCenterService();
  void reportServer() => ApiClient.client = MockClient((request) async {
    final query = request.url.queryParameters;
    return json({
      'title': 'كشف حساب',
      'party': query['party_id'],
      'from': query['from'],
      'to': query['to'],
    });
  });
  Map<String, String> statement(String party, String day) => {
    'from': day,
    'to': day,
    'party_id': party,
  };

  test('a report opened online opens again without internet, dated', () async {
    reportServer();
    final online = await reports.show(
      'statement',
      statement('7', '2026-12-15'),
    );
    expect(SavedCopy.savedAt(online), isNull);

    noNetwork();
    final saved = await reports.show('statement', statement('7', '2026-12-15'));
    expect(saved['party'], '7');
    expect(SavedCopy.savedAt(saved), isNotNull);
    expect(saved.containsKey(SavedCopy.otherPeriodKey), isFalse);
    // Reading a report never switches the selling screens to offline.
    expect(ApiClient.offline.value, isFalse);
  });

  test('another period shows the latest copy and says so; another party never does', () async {
    reportServer();
    await reports.show('statement', statement('7', '2026-12-14'));
    await reports.show('statement', statement('7', '2026-12-15'));
    await reports.show('statement', statement('8', '2026-12-15'));

    noNetwork();
    final other = await reports.show('statement', statement('7', '2026-12-16'));
    expect(other['party'], '7');
    expect(other['from'], '2026-12-15');
    expect(other[SavedCopy.otherPeriodKey], isTrue);
    for (final open in [
      () => reports.show('statement', statement('9', '2026-12-15')),
      () => reports.show('sales', {'from': '2026-12-15', 'to': '2026-12-15'}),
      () => reports.show('statement', statement('7', '2026-12-16'), page: 2),
    ]) {
      await expectLater(open(), throwsA(isA<ApiException>()));
    }
  });

  test('a refusal or a server error is never hidden by a saved copy', () async {
    reportServer();
    await reports.show('statement', statement('7', '2026-12-15'));
    for (final code in [403, 500]) {
      ApiClient.client = MockClient((_) async => json({'message': 'x'}, code));
      await expectLater(
        reports.show('statement', statement('7', '2026-12-15')),
        throwsA(isA<ApiException>()),
      );
    }
  });

  test('another account on the device never sees the saved pages', () async {
    reportServer();
    await reports.show('statement', statement('7', '2026-12-15'));
    await ApiClient.saveSession(
      token: 'token-2',
      session: {
        'user': {...user, 'id': 2},
      },
    );
    noNetwork();
    await expectLater(
      reports.show('statement', statement('7', '2026-12-15')),
      throwsA(isA<ApiException>()),
    );
  });

  test('the oldest pages are dropped past the limit', () async {
    reportServer();
    for (var party = 1; party <= SavedCopy.limit + 1; party++) {
      await reports.show('statement', statement('$party', '2026-12-15'));
    }
    noNetwork();
    await expectLater(
      reports.show('statement', statement('1', '2026-12-15')),
      throwsA(isA<ApiException>()),
    );
    final kept = await reports.show('statement', statement('2', '2026-12-15'));
    expect(kept['party'], '2');
  });

  test('accounts are picked from the device list without internet', () async {
    ApiClient.client = MockClient(
      (_) async => json({
        'customers': [
          {'id': 7, 'name': 'أحمد', 'phone': '0591', 'type': 'customer'},
          {'id': 8, 'name': 'مورد أحمد', 'type': 'supplier'},
          {'id': 9, 'name': 'سعيد', 'type': 'customer'},
        ],
      }),
    );
    await ApiClient.get(
      Uri.parse('${ApiConfig.baseUrl}/customers'),
      cacheForOffline: true,
    );
    noNetwork();
    final found = await reports.parties('أحمد', type: 'customer');
    expect(found.map((party) => party['id']), [7]);
    expect(await reports.parties('0591'), hasLength(1));
  });

  test('the visits of another day are never shown as the asked day', () async {
    ApiClient.client = MockClient(
      (_) async => json({
        'visits': [
          {'id': 1, 'outcome': null},
        ],
      }),
    );
    final visits = VisitService();
    final day = DateTime(2026, 12, 15);
    await visits.fetch(day);
    await visits.keep(day, [
      {'id': 1, 'outcome': 'sale'},
    ]);
    expect(visits.savedPage, isNull);

    noNetwork();
    final saved = await visits.fetch(day);
    expect(saved.single['outcome'], 'sale');
    expect(visits.savedPage, isNotNull);
    expect(visits.dayMissing, isFalse);
    expect(await visits.fetch(DateTime(2026, 12, 16)), isEmpty);
    expect(visits.dayMissing, isTrue);
  });

  testWidgets('the dashboard shows its last copy with a notice', (
    tester,
  ) async {
    ApiClient.client = MockClient(
      (_) async => json({
        'summary': {'total_sales_count': 12, 'date': '2026-12-15'},
      }),
    );
    await DashboardService().fetchSummary(3);
    noNetwork();
    await tester.pumpWidget(
      const MaterialApp(home: DashboardScreen(user: user)),
    );
    await tester.pumpAndSettle();
    expect(find.text('12 فواتير'), findsOneWidget);
    expect(find.byKey(const Key('saved-copy-notice')), findsOneWidget);
  });

  testWidgets(
    'a quick expense without internet is kept on the device, then sent once',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var online = true;
      final sent = <Map<String, dynamic>>[];
      ApiClient.client = MockClient((request) async {
        if (!online) throw http.ClientException('Failed host lookup');
        final path = request.url.path;
        if (path.endsWith('/shifts/active')) {
          return json({
            'active_shift': {'id': 1, 'opening_cash': 0},
            'offline_contract_version': 1,
          });
        }
        // The server has no result for an operation it never received.
        if (path.contains('/sale-operations/')) return json({}, 404);
        if (path.endsWith('/expenses')) {
          sent.add(jsonDecode(request.body) as Map<String, dynamic>);
          return json({
            'expense': {'id': 5, 'voucher_number': 'EXP-5', 'amount': 20},
          }, 201);
        }
        return json({
          'theme': 'blue',
          'customers': <Object>[],
          'categories': <Object>[],
          'orders': <Object>[],
        });
      });
      await tester.pumpWidget(const MaterialApp(home: PosScreen(user: user)));
      await tester.pumpAndSettle();

      online = false;
      ApiClient.offline.value = true;
      tester
          .widget<PosWorkspace>(find.byType(PosWorkspace))
          .actions['تسجيل مصروف']!();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'المبلغ المصروف'),
        '20',
      );
      await tester.tap(find.text('تأكيد'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('حُفظت العملية على هذا الجهاز'),
        findsOneWidget,
      );
      expect(sent, isEmpty);
      final kept = (await SyncService.pendingRecords()).single;
      expect(kept['endpoint'], 'expenses');

      online = true;
      await SyncService.synchronize();
      await SyncService.synchronize();
      expect(sent, hasLength(1));
      expect(sent.single['amount'], 20);
      expect(sent.single['offline_sold_at'], kept['created_at']);
      expect(await SyncService.pendingRecords(), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    },
  );
}
