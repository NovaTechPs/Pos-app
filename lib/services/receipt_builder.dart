import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/sale_data.dart';
import '../models/payment_summary.dart';
import '../models/invoice_reference.dart';
import 'pdf_theme.dart';
import 'receipt_voucher_layout.dart';

abstract final class ReceiptBuilder {
  /// An 80 mm thermal roll prints only about 72 mm (576 dots); a wider page loses its right edge.
  static const double printableWidthMm = 72;

  /// Names that mean "no customer account" and are not printed on the invoice.
  static const _walkInNames = {'عميل نقدي', 'زبون نقدي', 'زبون عام'};

  /// The printed invoice shows a product once: lines with the same product, name, unit,
  /// gift flag and unit price add up their quantities, in the order they were first added.
  static List<Map<String, dynamic>> mergeLines(
    List<Map<String, dynamic>> items,
  ) {
    double total(Map<String, dynamic> item) =>
        SaleData.number(item['promotion_total']) ??
        (SaleData.number(item['quantity']) ?? 0) *
            (SaleData.number(item['price']) ?? 0);
    final merged = <String, Map<String, dynamic>>{};
    for (final item in items) {
      final count = SaleData.number(item['quantity']) ?? 0;
      final unitPrice = count == 0
          ? SaleData.number(item['price']) ?? 0
          : total(item) / count;
      final gift = item['gift'] == true || item['is_gift'] == true;
      final key = [
        item['product_id'] ?? item['id'],
        item['name'],
        item['unit'],
        gift,
        unitPrice.toStringAsFixed(4),
      ].join('|');
      final existing = merged[key];
      if (existing == null) {
        merged[key] = Map<String, dynamic>.from(item);
        continue;
      }
      final sum = total(existing) + total(item);
      existing['quantity'] = double.parse(
        ((SaleData.number(existing['quantity']) ?? 0) + count).toStringAsFixed(
          6,
        ),
      );
      if (existing['promotion_total'] != null ||
          item['promotion_total'] != null) {
        existing['promotion_total'] = double.parse(sum.toStringAsFixed(2));
      }
    }
    return merged.values.toList(growable: false);
  }

  static Future<Uint8List> build({
    required Map<String, dynamic> order,
    required List<Map<String, dynamic>> items,
    required String cashierName,
    DateTime? printedAt,
  }) async {
    order = PaymentSummary.saved(order, receipt: order['type'] == 'receipt');
    items = mergeLines(items);
    final theme = order['type'] == 'receipt'
        ? await PdfTheme.load()
        : await PdfTheme.receipt();
    final invoice = InvoiceReference.receipt(order);
    // «عرض سعر»: a quotation saved as a customer order; it is not paid nor on the account.
    final quote = order['type'] == 'quote';
    final doc = pw.Document(
      title: quote ? 'عرض سعر $invoice' : 'فاتورة $invoice',
    );
    final currency = order['currency']?.toString() ?? '₪';
    String amount(Object? value) =>
        (SaleData.number(value) ?? 0).toStringAsFixed(2);
    String quantity(Object? value) {
      final number = SaleData.number(value) ?? 0;
      return number == number.roundToDouble() ? '${number.toInt()}' : '$number';
    }

    double lineTotal(Map<String, dynamic> item) =>
        SaleData.number(item['promotion_total']) ??
        (SaleData.number(item['quantity']) ?? 0) *
            (SaleData.number(item['price']) ?? 0);
    pw.Widget text(
      String value, {
      double size = 11,
      bool bold = true,
      PdfColor? color,
      pw.TextDirection? direction,
    }) => pw.Text(
      value,
      textAlign: pw.TextAlign.center,
      textDirection: direction,
      style: pw.TextStyle(
        color: color,
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    );
    // Sizes follow the web receipt's CSS pixels (thermal-receipt.blade.php): 1px = .75pt.
    double px(double value) => value * .75;
    // Web cells: «padding: 3px 2px», a 1px black border, centred, regular weight.
    pw.Widget cell(String value, {bool heading = false}) => pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: px(2), vertical: px(3)),
      child: text(
        value,
        size: px(heading ? 13 : 12),
        bold: heading,
        color: PdfColors.black,
        direction: heading ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      ),
    );
    const lines = PdfColors.black;
    // As on the web receipt: each total sits centred in its own framed row with a bold
    // value, «الصافي للدفع» bold in a 2px frame.
    pw.Widget summary(
      String label,
      String value, {
      bool prominent = false,
      String? unit,
    }) => pw.Container(
      margin: pw.EdgeInsets.symmetric(vertical: px(prominent ? 4 : 3)),
      padding: pw.EdgeInsets.symmetric(
        vertical: px(prominent ? 4 : 3),
        horizontal: px(6),
      ),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: lines, width: px(prominent ? 2 : 1)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          text(label, size: px(prominent ? 13 : 12), bold: prominent),
          // A bracketed unit inside Arabic text flips its brackets.
          if (unit != null)
            text(
              ' ($unit)',
              size: px(prominent ? 13 : 12),
              bold: prominent,
              direction: pw.TextDirection.ltr,
            ),
          text(' : ', size: px(prominent ? 13 : 12), bold: prominent),
          text(
            value,
            size: px(prominent ? 14 : 12),
            direction: pw.TextDirection.ltr,
          ),
        ],
      ),
    );
    // The web prints a long item name on one line, cut with «…» (text-overflow: ellipsis).
    const contentWidth = (printableWidthMm - 3) * PdfPageFormat.mm;
    final nameWidth = contentWidth * .47 - px(2) * 2 - 1;
    final nameStyle = pw.TextStyle(fontSize: px(13));
    pw.Widget itemName(String name) => pw.Builder(
      builder: (context) {
        double width(String value) {
          final probe = pw.Text(
            value,
            style: nameStyle,
            softWrap: false,
            textDirection: pw.TextDirection.rtl,
          );
          probe.layout(context, const pw.BoxConstraints());
          return probe.box!.width;
        }

        var fitted = name;
        if (width(name) > nameWidth) {
          var low = 0, high = name.length;
          while (low < high) {
            final mid = (low + high + 1) ~/ 2;
            if (width('${name.substring(0, mid).trimRight()}…') <= nameWidth) {
              low = mid;
            } else {
              high = mid - 1;
            }
          }
          fitted = '${name.substring(0, low).trimRight()}…';
        }
        return pw.Text(
          fitted,
          softWrap: false,
          maxLines: 1,
          overflow: pw.TextOverflow.clip,
          textDirection: pw.TextDirection.rtl,
          textAlign: pw.TextAlign.right,
          style: nameStyle,
        );
      },
    );
    String date(DateTime value) =>
        '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}';
    String time(DateTime value) =>
        '${(value.hour % 12 == 0 ? 12 : value.hour % 12).toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')} ${value.hour >= 12 ? 'PM' : 'AM'}';
    final created = DateTime.tryParse('${order['created_at']}')?.toLocal();
    final printed = printedAt ?? DateTime.now();
    final subtotal =
        SaleData.number(order['subtotal']) ??
        items.fold<double>(0, (sum, item) => sum + lineTotal(item));
    final total =
        SaleData.number(order['total'] ?? order['total_amount']) ?? subtotal;
    final paid = SaleData.number(
      order['type'] == 'receipt'
          ? order['paid_amount']
          : order['collected_amount'] ?? order['paid_amount'],
    );
    final invoiceBalance = order['type'] == 'receipt' || paid == null
        ? null
        : total - paid;
    final currentBalance =
        SaleData.number(order['current_balance']) ??
        SaleData.number(order['party']?['current_balance']);
    final customer = order['party']?['name'] ?? order['customer_name'];
    // A delivery sale prints «معلومات التوصيل» as on the web receipt; its note leaves the invoice notes.
    const deliveryPrefix = 'ملاحظة التوصيل: ';
    var invoiceNotes = '${order['notes'] ?? ''}'.trim();
    var deliveryNote = '${order['delivery_notes'] ?? ''}'.trim();
    final deliveryAt = invoiceNotes.indexOf(deliveryPrefix);
    if (deliveryAt >= 0) {
      if (deliveryNote.isEmpty) {
        deliveryNote = invoiceNotes
            .substring(deliveryAt + deliveryPrefix.length)
            .trim();
      }
      invoiceNotes = invoiceNotes.substring(0, deliveryAt).trim();
    }
    final isDelivery =
        order['type'] != 'receipt' &&
        ((SaleData.number(order['delivery_fee']) ?? 0) > 0 ||
            order['delivery_party_id'] != null) &&
        (order['delivery_party_id'] != null || deliveryNote.isNotEmpty);
    String field(String deliveryKey, String orderKey) =>
        '${order[deliveryKey] ?? order[orderKey] ?? ''}'.trim();
    final delivery = isDelivery
        ? [
            ('الاسم', field('delivery_customer_name', 'customer_name')),
            ('الهاتف', field('delivery_customer_phone', 'customer_phone')),
            ('العنوان', field('delivery_customer_address', 'customer_address')),
            ('ملاحظة التوصيل', deliveryNote),
          ].where((row) => row.$2.isNotEmpty).toList()
        : const <(String, String)>[];
    final discount =
        SaleData.number(order['discount'] ?? order['discount_amount']) ?? 0;
    final deliveryFee = order['type'] == 'receipt'
        ? 0.0
        : SaleData.number(order['delivery_fee']) ?? 0;
    // As on the web: the sale's «الزبون» line is for a customer account only; a typed
    // recipient or delivery name is not one.
    final printedCustomer =
        customer != null &&
            !_walkInNames.contains('$customer'.trim()) &&
            (order['type'] == 'purchase' ||
                order['party'] != null ||
                order['customer_id'] != null)
        ? customer
        : null;
    final balanceDirection = order['party']?['type'] == 'supplier' ? -1 : 1;
    final previousBalance = currentBalance == null
        ? null
        : SaleData.number(order['previous_balance']) ??
              currentBalance - balanceDirection * (invoiceBalance ?? 0);
    final storeName =
        (order['store_name'] ??
                order['branch']?['name'] ??
                order['branch_name'])
            ?.toString()
            .trim();
    final isReturn =
        order['type'] == 'return' || (order['type'] != 'receipt' && total < 0);
    final title = quote
        ? 'عرض سعر'
        : order['type'] == 'receipt'
        ? 'سند قبض'
        : order['type'] == 'purchase'
        ? 'فاتورة مشتريات'
        : (isReturn ? 'فاتورة مرتجع' : 'فاتورة بيع');
    final quantities = items.fold<double>(
      0,
      (sum, item) => sum + (SaleData.number(item['quantity']) ?? 0),
    );
    // Code 128 carries ASCII only; a reference outside it prints without a barcode.
    final barcodeData = RegExp(r'^[\x20-\x7E]+$').hasMatch(invoice)
        ? invoice
        : null;
    const cartIcon =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">'
        '<path d="M2.5 3.5h2.4l2.5 11.2h10.4l2.2-7.7H6.2"/>'
        '<circle cx="9.3" cy="19.2" r="1.6" fill="#000"/><circle cx="16.6" cy="19.2" r="1.6" fill="#000"/></svg>';
    doc.addPage(
      pw.Page(
        theme: theme,
        textDirection: pw.TextDirection.rtl,
        pageFormat: PdfPageFormat(
          ReceiptBuilder.printableWidthMm * PdfPageFormat.mm,
          double.infinity,
          marginLeft: 1.5 * PdfPageFormat.mm,
          marginRight: 1.5 * PdfPageFormat.mm,
        ),
        build: (_) => order['type'] == 'receipt'
            ? ReceiptVoucherLayout.build(
                storeName: storeName?.isNotEmpty == true
                    ? storeName!
                    : 'Wasla POS',
                reference: invoice,
                customer: customer?.toString() ?? 'غير محدد',
                date: DateTime.tryParse('${order['payment_date']}') != null
                    ? date(DateTime.parse('${order['payment_date']}'))
                    : created == null
                    ? 'غير متوفر'
                    : date(created),
                time: created == null ? 'غير متوفر' : time(created),
                currency: currency,
                amount: SaleData.number(order['amount']) ?? total,
                previousBalance: SaleData.number(order['previous_balance']),
                currentBalance: currentBalance,
                notes: '${order['notes'] ?? ''}'.trim(),
                cartSvg: cartIcon,
                title: '${order['document_title'] ?? 'سند قبض'}',
                partyLabel: '${order['party_label'] ?? 'اسم الزبون'}',
                amountLabel: '${order['amount_label'] ?? 'الدفعة المستلمة:'}',
                showBalances: order['show_balances'] != false,
              )
            // The invoice is the web receipt (thermal-receipt.blade.php) block for block:
            // store, notice, title; number / date / time; customer; delivery details;
            // the lines table; framed totals; notes; barcode; printing time.
            : pw.Column(
                mainAxisSize: pw.MainAxisSize.min,
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  text(
                    storeName?.isNotEmpty == true ? storeName! : 'نقطة البيع',
                    size: px(12),
                  ),
                  for (final line in [
                    '${order['store_address'] ?? ''}'.trim(),
                    '${order['store_phone'] ?? ''}'.trim(),
                  ])
                    if (line.isNotEmpty)
                      text(
                        line,
                        size: px(9),
                        bold: false,
                        direction: line == '${order['store_phone']}'.trim()
                            ? pw.TextDirection.ltr
                            : null,
                      ),
                  text(
                    '${order['notice'] ?? ''}'.trim().isNotEmpty
                        ? '${order['notice']}'.trim()
                        : 'شكراً لتعاملكم معنا',
                    size: px(9),
                    bold: false,
                  ),
                  pw.SizedBox(height: px(1)),
                  text(title, size: px(10)),
                  pw.SizedBox(height: px(4)),
                  pw.Padding(
                    padding: pw.EdgeInsets.symmetric(horizontal: px(2)),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        text(
                          invoice,
                          size: px(11),
                          bold: false,
                          direction: pw.TextDirection.ltr,
                        ),
                        text(
                          created == null ? '' : date(created),
                          size: px(11),
                          bold: false,
                          direction: pw.TextDirection.ltr,
                        ),
                        text(
                          created == null ? '' : time(created),
                          size: px(11),
                          bold: false,
                          direction: pw.TextDirection.ltr,
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: px(3)),
                  if (printedCustomer != null) ...[
                    pw.Padding(
                      padding: pw.EdgeInsets.symmetric(horizontal: px(2)),
                      child: pw.Text(
                        '${order['type'] == 'purchase' ? 'المورد' : 'الزبون'}: $printedCustomer',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(fontSize: px(11)),
                      ),
                    ),
                    pw.SizedBox(height: px(3)),
                  ],
                  if (delivery.isNotEmpty)
                    pw.Container(
                      margin: pw.EdgeInsets.only(bottom: px(5)),
                      padding: pw.EdgeInsets.symmetric(
                        horizontal: px(6),
                        vertical: px(4),
                      ),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(
                          color: lines,
                          width: px(1),
                          style: pw.BorderStyle.dashed,
                        ),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                        children: [
                          text('معلومات التوصيل', size: px(13)),
                          pw.SizedBox(height: px(2)),
                          for (final row in delivery)
                            pw.Text(
                              '${row.$1}: ${row.$2}',
                              textAlign: pw.TextAlign.right,
                              style: pw.TextStyle(
                                fontSize: px(13),
                                lineSpacing: px(13) * .5,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (order['offline_rejected'] == true)
                    text('فاتورة محلية غير معتمدة - تحتاج مراجعة', bold: true)
                  else if (order['offline_pending'] == true)
                    text('نسخة محلية - بانتظار المزامنة', size: 8),
                  // Columns are listed left to right: مبلغ | سعر | ك | الصنف | #, at the web's widths.
                  pw.Table(
                    border: pw.TableBorder.all(color: lines, width: px(1)),
                    defaultVerticalAlignment:
                        pw.TableCellVerticalAlignment.middle,
                    columnWidths: const {
                      0: pw.FlexColumnWidth(19),
                      1: pw.FlexColumnWidth(17),
                      2: pw.FlexColumnWidth(9),
                      3: pw.FlexColumnWidth(47),
                      4: pw.FlexColumnWidth(8),
                    },
                    children: [
                      pw.TableRow(
                        children: [
                          cell('مبلغ', heading: true),
                          cell('سعر', heading: true),
                          cell('ك', heading: true),
                          cell('الصنف', heading: true),
                          cell('#', heading: true),
                        ],
                      ),
                      ...items.asMap().entries.map((entry) {
                        final item = entry.value;
                        final count = SaleData.number(item['quantity']) ?? 0;
                        final sum = lineTotal(item);
                        final price = count > 0
                            ? sum / count
                            : SaleData.number(item['price']) ?? 0;
                        final name =
                            "${item['name'] ?? 'منتج'}${item['gift'] == true || item['is_gift'] == true ? ' (هدية)' : ''}";
                        return pw.TableRow(
                          children: [
                            cell(amount(sum)),
                            cell(amount(price)),
                            cell(quantity(count)),
                            pw.Padding(
                              padding: pw.EdgeInsets.symmetric(
                                vertical: px(3),
                                horizontal: px(2),
                              ),
                              child: itemName(name),
                            ),
                            cell('${entry.key + 1}'),
                          ],
                        );
                      }),
                    ],
                  ),
                  pw.SizedBox(height: px(4)),
                  summary('مجموع الكميات', quantity(quantities)),
                  summary(
                    'المجموع',
                    amount(
                      SaleData.number(order['subtotal']) ??
                          total + discount - deliveryFee,
                    ),
                  ),
                  if (discount.abs() > .001) summary('الخصم', amount(discount)),
                  if (deliveryFee.abs() > .001)
                    summary('التوصيل', amount(deliveryFee)),
                  summary(
                    quote ? 'الإجمالي' : 'الصافي للدفع',
                    amount(total),
                    prominent: true,
                    unit: currency,
                  ),
                  // A customer account also prints the payment and its balances.
                  if (currentBalance != null && !quote) ...[
                    summary('دفعة', amount(paid ?? 0)),
                    summary('رصيد سابق', amount(previousBalance ?? 0)),
                    summary('رصيد جديد', amount(currentBalance)),
                  ],
                  if (invoiceNotes.isNotEmpty)
                    pw.Padding(
                      padding: pw.EdgeInsets.symmetric(vertical: px(3)),
                      child: text(
                        'ملاحظات : $invoiceNotes',
                        size: px(11),
                        bold: false,
                      ),
                    ),
                  pw.SizedBox(height: px(8)),
                  if (barcodeData != null)
                    pw.Center(
                      // The web draws the bars 32px high, each module as wide as the
                      // 40-unit-high view box allows, at most 80% of the roll.
                      child: pw.BarcodeWidget(
                        barcode: pw.Barcode.code128(),
                        data: barcodeData,
                        drawText: false,
                        width: math.min(
                          contentWidth * .8,
                          px(32) * (11 * (barcodeData.length + 3) + 2) / 40,
                        ),
                        height: px(32),
                      ),
                    ),
                  pw.SizedBox(height: px(2)),
                  text(
                    'تاريخ ووقت الطباعة ${date(printed)} ${time(printed)}',
                    size: px(9),
                    bold: false,
                    direction: pw.TextDirection.rtl,
                  ),
                ],
              ),
      ),
    );
    return doc.save();
  }
}
