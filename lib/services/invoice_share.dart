import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Saves or sends a saved invoice's PDF (the server's A4 copy, as the web prints it).
abstract final class InvoiceShare {
  /// «WaslaPOS-number.pdf», with only safe characters in the name.
  static String fileName(Object? reference) =>
      'WaslaPOS-${'${reference ?? 'invoice'}'.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}.pdf';

  /// With [message] the PDF goes through the system share sheet, where WhatsApp is picked;
  /// without it the PDF is saved: a «Save as» dialog on the desktop, the share sheet on phones.
  static Future<void> share(
    Uint8List bytes,
    String fileName, {
    String? message,
  }) async {
    if (message == null) {
      await Printing.sharePdf(bytes: bytes, filename: fileName);
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        title: 'إرسال فاتورة WaslaPOS',
        text: message,
        files: [
          XFile.fromData(bytes, mimeType: 'application/pdf', name: fileName),
        ],
        fileNameOverrides: [fileName],
      ),
    );
  }
}
