import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:waslapos_app/services/api_client.dart';
import 'package:waslapos_app/services/update_service.dart';
import 'package:waslapos_app/screens/update_screen.dart';
import 'package:waslapos_app/widgets/update_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  final apk = utf8.encode('new android build');

  http.Response latest(int build, {String? hash}) => http.Response(
    jsonEncode({
      'latest': {
        'platform': 'android',
        'version': '1.0.$build',
        'build': build,
        'file': 'WaslaPOS-1.0.$build-build$build.apk',
        'size': apk.length,
        'sha256': hash ?? '${sha256.convert(apk)}',
      },
    }),
    200,
  );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await ApiClient.initialize();
    await ApiClient.saveSession(
      token: 'token',
      session: {
        'user': {'id': 1, 'tenant_id': 1, 'branch_id': 1},
      },
    );
    folder = await Directory.systemTemp.createTemp('wasla-update');
    UpdateService.platformOverride = 'android';
    UpdateService.currentBuildOverride = 70;
    UpdateService.downloadDirectoryOverride = folder;
    UpdateService.available.value = null;
    PackageInfo.setMockInitialValues(
      appName: 'WaslaPOS',
      packageName: 'waslapos',
      version: '1.0.70',
      buildNumber: '70',
      buildSignature: '',
    );
  });

  tearDown(() async {
    ApiClient.client = http.Client();
    await folder.delete(recursive: true);
  });

  test('only a newer build on the server is offered', () async {
    var build = 70;
    ApiClient.client = MockClient((request) async {
      expect(request.url.path, endsWith('/app-update'));
      expect(request.url.queryParameters['platform'], 'android');
      expect(request.headers['Authorization'], 'Bearer token');
      return latest(build);
    });
    expect(await UpdateService.check(), isNull);
    build = 71;
    expect((await UpdateService.check())?.version, '1.0.71');
    expect(UpdateService.available.value?.build, 71);
  });

  test('no internet means no update, without an error', () async {
    ApiClient.client = MockClient(
      (_) async => throw http.ClientException('offline'),
    );
    expect(await UpdateService.check(), isNull);
    await expectLater(UpdateService.check(quiet: false), throwsStateError);
  });

  test(
    'the downloaded file is kept only when it matches the announced one',
    () async {
      ApiClient.client = MockClient((request) async {
        if (request.url.path.endsWith('/download')) {
          return http.Response.bytes(apk, 200);
        }
        return latest(71);
      });
      final update = (await UpdateService.check())!;
      final file = await UpdateService.download(update);
      expect(await file.readAsBytes(), apk);
      expect(UpdateService.progress.value, isNull);

      ApiClient.client = MockClient(
        (_) async => http.Response.bytes(utf8.encode('broken'), 200),
      );
      await file.delete();
      await expectLater(UpdateService.download(update), throwsStateError);
      expect(folder.listSync(), isEmpty);
    },
  );

  /// The check runs real I/O (the saved session), so it is let finish outside fake time.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
  }

  testWidgets(
    'the updates page asks only when opened and says when there is none',
    (tester) async {
      var asked = 0;
      ApiClient.client = MockClient((_) async {
        asked++;
        return latest(70);
      });
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: UpdateScreen())),
      );
      await settle(tester);
      expect(asked, 1);
      expect(find.text('لا توجد تحديثات'), findsOneWidget);
      expect(find.text('الإصدار الحالي: 1.0.70'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-now')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('update-check-again')));
      await settle(tester);
      expect(asked, 2);
    },
  );

  testWidgets(
    'the updates page shows a newer version and its dialog says the data stays',
    (tester) async {
      ApiClient.client = MockClient((_) async => latest(71));
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: UpdateScreen())),
      );
      await settle(tester);
      expect(find.text('يوجد تحديث: الإصدار 1.0.71'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('update-now')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('كل بيانات الجهاز تبقى'), findsOneWidget);
      await tester.tap(find.text('لاحقاً'));
      await tester.pumpAndSettle();
      expect(find.byType(UpdateDialog), findsNothing);
    },
  );
}
