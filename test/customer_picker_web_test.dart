import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/theme/app_theme.dart';
import 'package:waslapos_app/widgets/customer_picker.dart';

void main() {
  setUpAll(() async {
    if (!const bool.fromEnvironment('WRITE_UI_PREVIEWS')) return;
    final font = File(r'C:\Windows\Fonts\segoeui.ttf');
    final arabic = FontLoader('PreviewArabic')
      ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
    await arabic.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf')
                .readAsBytesSync(),
          ),
        ),
      );
    await icons.load();
  });

  const customers = [
    {'id': 59, 'name': 'ابراهيم استيتيه / نابلس', 'code': 'S00000059'},
    {'id': 12, 'name': 'ابراهيم هواش', 'code': 'S00000012'},
    {'id': 146, 'name': 'ابو اسلام - قبلان', 'phone': '0599 111 222'},
  ];

  Future<void> open(
    WidgetTester tester,
    int? value,
    ValueChanged<int?> onChanged,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: const bool.fromEnvironment('WRITE_UI_PREVIEWS')
            ? AppTheme.light.copyWith(
                textTheme: AppTheme.light.textTheme.apply(
                  fontFamily: 'PreviewArabic',
                ),
              )
            : AppTheme.light,
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: RepaintBoundary(key: const Key('preview'), child: child),
        ),
        home: Scaffold(
          body: CustomerPicker(
            customers: customers,
            value: value,
            placeholder: 'إضافة زبون للفاتورة',
            webDialog: true,
            onChanged: onChanged,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
  }

  testWidgets('the POS customer window looks like the web one and selects', (
    tester,
  ) async {
    int? selected = -1;
    await open(tester, null, (value) => selected = value);
    expect(find.text('اختيار الزبون'), findsOneWidget);
    expect(find.text('يمكنك ترك الفاتورة بدون زبون'), findsOneWidget);
    expect(find.text('اختيار'), findsNWidgets(4));
    expect(find.text('بدون هاتف'), findsNWidgets(2));
    expect(find.text('0599 111 222'), findsOneWidget);
    // «عميل نقدي» is always offered, even before a customer is chosen.
    expect(find.text('عميل نقدي'), findsOneWidget);
    if (const bool.fromEnvironment('WRITE_UI_PREVIEWS')) {
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('preview')),
        );
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory('tmp/ui').createSync(recursive: true);
        File('tmp/ui/customer-picker.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
    await tester.enterText(
      find.byKey(const Key('customer-picker-search')),
      'هواش',
    );
    await tester.pumpAndSettle();
    expect(find.text('ابراهيم استيتيه / نابلس'), findsNothing);
    await tester.tap(find.text('ابراهيم هواش'));
    await tester.pumpAndSettle();
    expect(selected, 12);
  });

  testWidgets(
    'a chosen customer can be removed, and × closes without a change',
    (tester) async {
      int? selected = -1;
      await open(tester, 12, (value) => selected = value);
      await tester.tap(find.byTooltip('إغلاق'));
      await tester.pumpAndSettle();
      expect(selected, -1);
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customer-picker-none')));
      await tester.pumpAndSettle();
      expect(selected, isNull);
    },
  );
}
