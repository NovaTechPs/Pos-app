import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/invoice_pin.dart';
import 'package:waslapos_app/widgets/invoice_pin_dialog.dart';

void main() {
  const user = {'id': 7, 'tenant_id': 1, 'name': 'موظف'};

  /// What the server sends for [pin], as the website saves it.
  Map<String, String> serverPin(String pin, [String salt = 'salt-7']) => {
    'salt': salt,
    'hash': InvoicePin.hash(salt, pin),
  };

  /// The server's current answer on /invoice-pin; null: unreachable.
  Object? onServer;
  late int asked;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    InvoicePin.resetForTests();
    asked = 0;
    onServer = null;
    ApiClient.client = MockClient((request) async {
      if (!request.url.path.endsWith('/invoice-pin')) {
        return http.Response('{}', 404);
      }
      asked++;
      if (onServer == null) throw http.ClientException('offline');
      return http.Response(
        jsonEncode({'invoice_pin': onServer == 'none' ? null : onServer}),
        200,
      );
    });
  });
  tearDown(() => ApiClient.client = http.Client());

  /// Opens the code window; [result] gets whether the invoice may open.
  Future<void> open(WidgetTester tester, ValueChanged<bool> result) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result(await unlockPreviousInvoices(context, user)),
              child: const Text('السابقة'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('السابقة'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String pin) async {
    await tester.enterText(find.byKey(const Key('invoice-pin')), pin);
    await tester.pumpAndSettle();
  }

  testWidgets('without a code from the manager, previous invoices open', (
    tester,
  ) async {
    onServer = 'none';
    bool? opened;
    await open(tester, (value) => opened = value);
    expect(opened, isTrue);
    expect(find.text('الفواتير السابقة'), findsNothing);
  });

  testWidgets('the manager code opens them; a wrong one or cancel does not', (
    tester,
  ) async {
    onServer = serverPin('2468');
    bool? opened;
    await open(tester, (value) => opened = value);
    expect(asked, 1);
    expect(find.text('الفواتير السابقة'), findsOneWidget);
    await type(tester, '1111');
    expect(opened, isNull);
    expect(find.text('الرمز غير صحيح. باقي 4 محاولات.'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(opened, isFalse);

    await tester.tap(find.text('السابقة'));
    await tester.pumpAndSettle();
    await type(tester, '2468');
    expect(opened, isTrue);
  });

  testWidgets('offline, the code saved at the last connection still applies', (
    tester,
  ) async {
    await InvoicePin.remember(user, serverPin('2468'));
    onServer = null; // The server cannot be reached.
    bool? opened;
    await open(tester, (value) => opened = value);
    await type(tester, '2468');
    expect(opened, isTrue);
  });

  testWidgets('a code the manager changed replaces the old one', (
    tester,
  ) async {
    await InvoicePin.remember(user, serverPin('2468'));
    onServer = serverPin('1357', 'new-salt');
    bool? opened;
    await open(tester, (value) => opened = value);
    await type(tester, '2468');
    expect(opened, isNull);
    await type(tester, '1357');
    expect(opened, isTrue);
  });

  testWidgets('five wrong codes lock it for a minute, even the right one', (
    tester,
  ) async {
    onServer = serverPin('4321');
    var clock = DateTime(2026, 12, 9, 12);
    InvoicePin.now = () => clock;
    bool? opened;
    await open(tester, (value) => opened = value);
    for (var i = 0; i < InvoicePin.maxAttempts; i++) {
      await type(tester, '0000');
    }
    expect(find.textContaining('محاولات خاطئة كثيرة'), findsOneWidget);
    await type(tester, '4321');
    expect(opened, isNull);
    clock = clock.add(const Duration(minutes: 1, seconds: 1));
    await type(tester, '4321');
    expect(opened, isTrue);
  });

  testWidgets('«نسيت الرمز؟» sends the employee to the manager', (
    tester,
  ) async {
    onServer = serverPin('4321');
    await open(tester, (_) {});
    await tester.tap(find.text('نسيت الرمز؟'));
    await tester.pumpAndSettle();
    expect(find.textContaining('اطلب من المدير'), findsOneWidget);
  });

  test('another account on the device has its own code', () async {
    await InvoicePin.remember(user, serverPin('1234'));
    const other = {'id': 8, 'tenant_id': 1};
    expect(await InvoicePin.isSet(other), isFalse);
    await InvoicePin.remember(other, serverPin('9999', 'other'));
    expect(await InvoicePin.check(other, '1234'), isFalse);
    expect(await InvoicePin.check(user, '1234'), isTrue);
  });
}
