import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

abstract final class PdfTheme {
  static Future<pw.ThemeData>? _theme;
  static Future<pw.ThemeData> load() => _theme ??= _load();

  static Future<pw.ThemeData>? _receipt;

  /// The sales receipt prints in Tahoma, as the web receipt does, where Windows has it;
  /// elsewhere it falls back to the bundled fonts.
  static Future<pw.ThemeData> receipt() => _receipt ??= _loadReceipt();

  /// Forgets the loaded fonts, so a test loads them again with its own asset handler.
  @visibleForTesting
  static void reset() {
    _theme = null;
    _receipt = null;
  }

  // One at a time: Future.wait drops a bundle's synchronous results.
  static Future<List<ByteData>> _bundled() async => [
    await rootBundle.load('assets/fonts/Amiri-Regular.ttf'),
    await rootBundle.load('assets/fonts/Amiri-Bold.ttf'),
    await rootBundle.load('assets/fonts/NotoSansHebrew-Regular.ttf'),
  ];

  static Future<pw.ThemeData> _load() async {
    final fonts = await _bundled();
    return pw.ThemeData.withFont(
      base: pw.Font.ttf(fonts[0]),
      bold: pw.Font.ttf(fonts[1]),
      fontFallback: [pw.Font.ttf(fonts[2])],
    );
  }

  static Future<pw.ThemeData> _loadReceipt() async {
    try {
      if (Platform.isWindows) {
        final dir = '${Platform.environment['WINDIR'] ?? r'C:\Windows'}\\Fonts';
        final regular = File('$dir\\tahoma.ttf');
        final bold = File('$dir\\tahomabd.ttf');
        if (await regular.exists() && await bold.exists()) {
          return pw.ThemeData.withFont(
            base: pw.Font.ttf(
              ByteData.sublistView(await regular.readAsBytes()),
            ),
            bold: pw.Font.ttf(ByteData.sublistView(await bold.readAsBytes())),
            fontFallback: [
              pw.Font.ttf(
                await rootBundle.load(
                  'assets/fonts/NotoSansHebrew-Regular.ttf',
                ),
              ),
            ],
          );
        }
      }
    } catch (_) {
      /* Use the bundled fonts below. */
    }
    return load();
  }
}
