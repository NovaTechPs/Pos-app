import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../services/pdf_theme.dart';
import '../services/printer_routing_service.dart';

/// The invoice, return, voucher or note behind an account-statement row, as
/// `/reports/statement/document` returns it: read-only, with a print button.
Future<void> showStatementDocument(
  BuildContext context,
  Future<Map<String, dynamic>> Function() load,
) => showDialog<void>(
  context: context,
  builder: (_) => _StatementDocumentDialog(load: load),
);

class _StatementDocumentDialog extends StatefulWidget {
  const _StatementDocumentDialog({required this.load});
  final Future<Map<String, dynamic>> Function() load;
  @override
  State<_StatementDocumentDialog> createState() =>
      _StatementDocumentDialogState();
}

class _StatementDocumentDialogState extends State<_StatementDocumentDialog> {
  late Future<Map<String, dynamic>> _document = widget.load();
  bool _printing = false;

  static List<Map> _maps(Object? value) =>
      value is List ? value.whereType<Map>().toList() : const [];

  static String _quantity(Object? value) {
    final number = num.tryParse('$value') ?? 0;
    return number == number.roundToDouble()
        ? '${number.toInt()}'
        : number.toStringAsFixed(2);
  }

  Future<void> _print(Map<String, dynamic> document) async {
    setState(() => _printing = true);
    try {
      await PrinterRoutingService.instance.printPdf(
        role: PrintRole.report,
        bytes: await _pdf(document),
        format: PdfPageFormat.a4,
        name: '${document['title'] ?? 'مستند'}',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('تعذرت الطباعة: $error')));
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  static Future<Uint8List> _pdf(Map<String, dynamic> document) async {
    final doc = pw.Document();
    final theme = await PdfTheme.load();
    final lines = _maps(document['lines']);
    final totals = _maps(document['totals']);
    doc.addPage(
      pw.MultiPage(
        theme: theme,
        textDirection: pw.TextDirection.rtl,
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Text(
            '${document['title'] ?? ''}',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text('الطرف: ${document['party'] ?? '—'}'),
          pw.Text('التاريخ: ${document['date'] ?? '—'}'),
          if ('${document['notes'] ?? ''}'.trim().isNotEmpty)
            pw.Text('ملاحظات: ${document['notes']}'),
          pw.SizedBox(height: 12),
          if (lines.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: ['الصنف', 'الكمية', 'السعر', 'المجموع'],
              data: [
                for (final line in lines)
                  [
                    '${line['name']}',
                    _quantity(line['quantity']),
                    '${line['price']}',
                    '${line['total']}',
                  ],
              ],
            ),
          pw.SizedBox(height: 12),
          for (final total in totals)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('${total['label']}'),
                pw.Text(
                  '${total['value']}',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
        ],
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _document,
    builder: (context, snapshot) {
      final document = snapshot.data;
      final loading = snapshot.connectionState != ConnectionState.done;
      return AlertDialog(
        title: Text(
          document == null ? 'المستند' : '${document['title'] ?? 'المستند'}',
        ),
        content: SizedBox(
          width: 560,
          child: loading
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    heightFactor: 1,
                    child: CircularProgressIndicator(),
                  ),
                )
              : snapshot.hasError
              ? Text(
                  // The invoice is read from the server: it opens only online.
                  'تعذر فتح المستند. الفواتير تُفتح من السيرفر، فتأكد من '
                  'الاتصال بالإنترنت ثم اضغط «إعادة المحاولة».\n${snapshot.error}',
                  key: const Key('statement-document-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              : _body(context, document!),
        ),
        actions: [
          if (snapshot.hasError)
            TextButton(
              // A block body: setState refuses a callback that returns the Future.
              onPressed: () => setState(() {
                _document = widget.load();
              }),
              child: const Text('إعادة المحاولة'),
            ),
          if (document != null)
            OutlinedButton.icon(
              onPressed: _printing ? null : () => _print(document),
              icon: const Icon(Icons.print_outlined),
              label: const Text('طباعة'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إغلاق'),
          ),
        ],
      );
    },
  );

  Widget _body(BuildContext context, Map<String, dynamic> document) {
    final lines = _maps(document['lines']);
    final totals = _maps(document['totals']);
    const muted = TextStyle(color: Color(0xFF64748B));
    final notes = '${document['notes'] ?? ''}'.trim();
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('الطرف: ${document['party'] ?? '—'}'),
          Text('التاريخ: ${document['date'] ?? '—'}', style: muted),
          if (notes.isNotEmpty) Text('ملاحظات: $notes', style: muted),
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final line in lines)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${line['name']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${_quantity(line['quantity'])} × ${line['price']}',
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${line['total']}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          for (final total in totals)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(child: Text('${total['label']}')),
                  Text(
                    '${total['value']}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
