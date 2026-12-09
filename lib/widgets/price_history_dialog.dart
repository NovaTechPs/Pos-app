import 'package:flutter/material.dart';

import '../models/sale_data.dart';

/// A product's previous sale prices: to the chosen customer, and to every customer.
class PriceHistory {
  const PriceHistory({required this.customer, required this.all});

  /// Reads `/wholesale/price-history`: «history» for the customer, «sales» for all.
  factory PriceHistory.fromJson(Map data) =>
      PriceHistory(customer: _rows(data['history']), all: _rows(data['sales']));

  final List<Map> customer, all;

  static List<Map> _rows(Object? rows) =>
      (rows is List ? rows : const []).whereType<Map>().toList()..sort(
        (a, b) =>
            '${b['created_at'] ?? ''}'.compareTo('${a['created_at'] ?? ''}'),
      );

  /// The customer's newest valid sale price, or null.
  double? get lastCustomerPrice {
    final price = SaleData.number(customer.firstOrNull?['unit_price']);
    return price == null || price < 0 ? null : price;
  }
}

String _date(Object? value) {
  final text = '${value ?? ''}';
  return text.length > 10 ? text.substring(0, 10) : text;
}

/// «أسعار البيع»: this customer's prices, then every customer's. Tapping a row
/// returns its price (null when [canApply] is false, or the window is closed).
Future<double?> showPriceHistory(
  BuildContext context, {
  required String productName,
  required Future<PriceHistory> Function() load,
  String? customerName,
  bool hasCustomer = true,
  bool canApply = true,
}) {
  final future = load();
  return showDialog<double>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('أسعار البيع — $productName'),
      content: SizedBox(
        width: 460,
        child: FutureBuilder<PriceHistory>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  heightFactor: 1,
                  child: CircularProgressIndicator(),
                ),
              );
            }
            if (snapshot.hasError) {
              return const Text(
                'تعذر تحميل أسعار البيع. تحقق من الاتصال وحاول مجدداً.',
              );
            }
            final history = snapshot.data!;
            Widget section(
              String title,
              List<Map> rows,
              String empty, {
              bool showCustomer = false,
            }) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      empty,
                      style: const TextStyle(color: Color(0xFF68717C)),
                    ),
                  ),
                for (final row in rows)
                  Builder(
                    builder: (context) {
                      final price = SaleData.number(row['unit_price']);
                      final usable = canApply && price != null && price >= 0;
                      final details = [
                        if (showCustomer)
                          '${row['customer_name'] ?? 'زبون نقدي'}',
                        'الكمية ${row['quantity'] ?? '—'}',
                        _date(row['created_at']),
                        if (row['invoice_number'] != null)
                          '${row['invoice_number']}',
                      ];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '₪ ${price?.toStringAsFixed(2) ?? '—'}',
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(details.join(' • ')),
                        trailing: usable
                            ? const Icon(Icons.check, color: Color(0xFF10883D))
                            : null,
                        onTap: usable ? () => Navigator.pop(ctx, price) : null,
                      );
                    },
                  ),
              ],
            );
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  section(
                    'أسعار البيع لهذا الزبون${customerName == null ? '' : ' — $customerName'}',
                    history.customer,
                    hasCustomer
                        ? 'لا توجد مبيعات سابقة لهذا الصنف لهذا الزبون'
                        : 'اختر الزبون أولاً لعرض آخر سعر بيع له',
                  ),
                  const Divider(height: 20),
                  section(
                    'أسعار البيع لكل الزبائن',
                    history.all,
                    'لا توجد مبيعات سابقة لهذا الصنف',
                    showCustomer: true,
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إغلاق'),
        ),
      ],
    ),
  );
}
