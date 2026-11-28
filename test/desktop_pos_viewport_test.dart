import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/widgets/desktop_pos_viewport.dart';

void main() {
  Future<Size> layoutSize(
    WidgetTester tester, {
    required Size physical,
    required double density,
    required double displaySize,
  }) async {
    tester.view.physicalSize = physical;
    tester.view.devicePixelRatio = density;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DesktopPosViewport.displaySize.value = displaySize;
    addTearDown(() => DesktopPosViewport.displaySize.value = 1.0);
    late Size seen;
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopPosViewport(
          child: Builder(
            builder: (context) {
              seen = MediaQuery.sizeOf(context);
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return seen;
  }

  testWidgets('at 125% Windows zoom the UI keeps its real size by default', (
    tester,
  ) async {
    final size = await layoutSize(
      tester,
      physical: const Size(1920, 1001),
      density: 1.25,
      displaySize: 1.0,
    );
    expect(size.width, closeTo(1536, .5));
    expect(find.byType(FittedBox), findsNothing);
  });

  testWidgets('a smaller display size never goes below one screen pixel', (
    tester,
  ) async {
    final small = await layoutSize(
      tester,
      physical: const Size(1920, 1001),
      density: 1.25,
      displaySize: 0.8,
    );
    // 0.8 of 125% is exactly 100%: one design pixel per screen pixel.
    expect(small.width, closeTo(1920, .5));
    final atHundred = await layoutSize(
      tester,
      physical: const Size(1920, 1001),
      density: 1.0,
      displaySize: 0.8,
    );
    expect(atHundred.width, closeTo(1920, .5));
    expect(find.byType(FittedBox), findsNothing);
  });

  testWidgets('a short window is still shrunk so nothing is cut off', (
    tester,
  ) async {
    final size = await layoutSize(
      tester,
      physical: const Size(1920, 900),
      density: 1.5,
      displaySize: 1.0,
    );
    expect(size.height, closeTo(DesktopPosViewport.minHeight, .5));
  });
}
