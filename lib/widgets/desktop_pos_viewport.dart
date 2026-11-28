import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the dense desktop workspace inside the window at Windows display zoom.
///
/// By default the UI is drawn at the Windows zoom the user chose, so text is as
/// big and sharp as in other apps. «عرض ← حجم العرض» can draw it smaller to fit
/// more rows, but never below one screen pixel per design pixel: that is what made
/// text look foggy. It is also shrunk when the window is smaller than
/// [minWidth]×[minHeight], so nothing is cut off.
class DesktopPosViewport extends StatelessWidget {
  const DesktopPosViewport({super.key, required this.child});
  final Widget child;

  static const minWidth = 1280.0, minHeight = 740.0;

  /// Display sizes offered in the «عرض» menu, as a fraction of the Windows size.
  static final sizes = <double, String>{
    1.0: 'كبير — بحجم ويندوز (الأوضح)',
    0.9: 'متوسط',
    0.8: 'صغير — أصناف أكثر',
  };

  static final displaySize = ValueNotifier<double>(1.0);
  static const _key = 'desktop_display_size';
  static const _storage = FlutterSecureStorage();

  static Future<void> load() async {
    try {
      final saved = double.tryParse(await _storage.read(key: _key) ?? '');
      if (saved != null && sizes.containsKey(saved)) displaySize.value = saved;
    } catch (_) {
      // No saved choice: keep the Windows size.
    }
  }

  static Future<void> choose(double size) async {
    if (!sizes.containsKey(size)) return;
    displaySize.value = size;
    try {
      await _storage.write(key: _key, value: '$size');
    } catch (_) {
      // The choice still applies until the app closes.
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: displaySize,
    builder: (context, zoom, _) => LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 1050) return child;
        final media = MediaQuery.of(context);
        // A smaller display size never draws a design pixel below a screen pixel.
        final chosen = math.min(
          1 / zoom,
          math.max(1.0, media.devicePixelRatio),
        );
        final scale = math.max(
          chosen,
          math.max(
            minWidth / constraints.maxWidth,
            minHeight / constraints.maxHeight,
          ),
        );
        if (scale <= 1.0) return child;
        final size = Size(
          constraints.maxWidth * scale,
          constraints.maxHeight * scale,
        );
        return SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.contain,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: MediaQuery(
                data: media.copyWith(size: size),
                child: child,
              ),
            ),
          ),
        );
      },
    ),
  );
}
