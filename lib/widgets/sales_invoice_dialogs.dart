import 'dart:async';

import 'package:flutter/material.dart';

import '../models/invoice_reference.dart';
import '../models/product_catalog.dart';
import '../models/sale_data.dart';

/// The web sales invoice's smaller windows: «حركة الصنف», «استبدال الصنف» and «المحذوفات».

String _money(Object? value) =>
    (SaleData.number(value) ?? 0).toStringAsFixed(2);

const _navy = Color(0xFF17243A);
const _muted = Color(0xFF5B6B80);
const _primary = Color(0xFF2463D9);

/// A table header row in the web's navy.
Widget _head(List<(String, int)> columns) => Container(
  color: _navy,
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  child: DefaultTextStyle.merge(
    style: const TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.bold,
      fontSize: 12,
    ),
    child: Row(
      children: [
        for (final (title, flex) in columns)
          Expanded(flex: flex, child: Text(title)),
      ],
    ),
  ),
);

Widget _cells(List<(String, int)> cells, {TextStyle? style}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
  child: Row(
    children: [
      for (final (text, flex) in cells)
        Expanded(
          flex: flex,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
    ],
  ),
);

/// «حركة الصنف — اسم الصنف»: the product's sales, returns and purchases, newest first.
Future<void> showProductMovement(
  BuildContext context, {
  required String productName,
  required Future<Map<String, dynamic>> Function() load,
}) {
  var future = load();
  return showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900, maxHeight: 600),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              key: const Key('product-movement'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'حركة الصنف — $productName',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('إغلاق'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _head(const [
                  ('التاريخ', 3),
                  ('النوع', 2),
                  ('الزبون / المورد', 4),
                  ('الكمية', 2),
                  ('السعر', 2),
                  ('الفاتورة', 2),
                ]),
                Flexible(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snapshot.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'تعذر تحميل حركة الصنف: ${snapshot.error}',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: () => update(() => future = load()),
                                child: const Text('إعادة المحاولة'),
                              ),
                            ],
                          ),
                        );
                      }
                      final rows = [
                        for (final row in snapshot.data?['rows'] as List? ?? [])
                          if (row is Map) row,
                      ];
                      if (rows.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'لا توجد حركة مسجلة لهذا الصنف.',
                            textAlign: TextAlign.center,
                          ),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          return _cells([
                            ('${row['date'] ?? ''}', 3),
                            ('${row['label'] ?? ''}', 2),
                            ('${row['party'] ?? ''}', 4),
                            (_money(row['quantity']), 2),
                            (_money(row['price']), 2),
                            (InvoiceReference.compact(row['reference']), 2),
                          ]);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// «استبدال الصنف»: picks the product that takes a line's place.
Future<Map<String, dynamic>?> showReplaceProduct(
  BuildContext context, {
  required String productName,
  required List<Map<String, dynamic>> products,
}) {
  final catalog = ProductCatalog([
    {'products': products},
  ]);
  var query = '';
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final matches = query.trim().isEmpty
            ? products.take(50).toList()
            : [
                for (final product in catalog.search(query, null).take(50))
                  Map<String, dynamic>.from(product),
              ];
        return Dialog(
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 560),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                key: const Key('replace-product'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'استبدال الصنف — $productName',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'تبقى الكمية والبونص كما هما، ويأخذ السطر سعر الصنف الجديد.',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('replace-product-search'),
                    autofocus: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search),
                      hintText: 'اسم الصنف أو رقمه أو الباركود...',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => update(() => query = value),
                    onSubmitted: (_) {
                      if (matches.isNotEmpty) {
                        Navigator.pop(context, matches.first);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  _head(const [
                    ('رقم الصنف', 2),
                    ('اسم الصنف', 5),
                    ('السعر', 2),
                    ('المخزون', 2),
                  ]),
                  Flexible(
                    child: matches.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'لا يوجد صنف مطابق.',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: matches.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final product = matches[index];
                              return InkWell(
                                key: ValueKey(
                                  'replace-product-${product['id']}',
                                ),
                                onTap: () => Navigator.pop(context, product),
                                child: _cells([
                                  (
                                    '${product['product_number'] ?? product['id']}',
                                    2,
                                  ),
                                  ('${product['name'] ?? ''}', 5),
                                  (_money(product['price']), 2),
                                  (_money(product['stock_quantity']), 2),
                                ]),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('إلغاء'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// What was picked in «المحذوفات»: the deleted invoice and whether it comes back
/// under its own number (`restore`) or as a new copy.
typedef DeletedPick = ({int id, bool restore});

/// «المحذوفات»: the deleted sales invoices; «استرجاع» brings one back under its own
/// number once saved, «نسخ» opens it as a new invoice.
Future<DeletedPick?> showDeletedSalesInvoices(
  BuildContext context, {
  required Future<List<Map<String, dynamic>>> Function(String search) load,
}) {
  var search = '';
  var future = load(search);
  Timer? debounce;
  return showDialog<DeletedPick>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980, maxHeight: 620),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              key: const Key('deleted-sales-invoices'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.delete_outline, color: _primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'فواتير المبيعات المحذوفة',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('إغلاق'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  '«استرجاع» يعيد الفاتورة برقمها بعد حفظها، و«نسخ» ينشئ فاتورة جديدة منها. يمكنك تغيير التاريخ قبل الحفظ.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('deleted-search'),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'رقم الفاتورة أو اسم الزبون...',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) {
                    search = value;
                    debounce?.cancel();
                    debounce = Timer(
                      const Duration(milliseconds: 350),
                      () => update(() => future = load(search)),
                    );
                  },
                ),
                const SizedBox(height: 10),
                _head(const [
                  ('رقم الفاتورة', 2),
                  ('الزبون', 4),
                  ('الفرع', 2),
                  ('التاريخ', 2),
                  ('الإجمالي', 2),
                  ('حُذفت في', 3),
                  ('', 4),
                ]),
                Flexible(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snapshot.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'تعذر تحميل الفواتير المحذوفة: ${snapshot.error}',
                            textAlign: TextAlign.center,
                          ),
                        );
                      }
                      final rows = snapshot.data ?? const [];
                      if (rows.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'لا توجد فواتير مبيعات محذوفة.',
                            textAlign: TextAlign.center,
                          ),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final id = SaleData.id(row['id']);
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                for (final (text, flex) in [
                                  ('${row['invoice_number'] ?? ''}', 2),
                                  ('${row['customer_name'] ?? '—'}', 4),
                                  ('${row['branch_name'] ?? '—'}', 2),
                                  ('${row['invoice_date'] ?? ''}', 2),
                                  (_money(row['total']), 2),
                                  ('${row['deleted_at'] ?? ''}', 3),
                                ])
                                  Expanded(
                                    flex: flex,
                                    child: Text(
                                      text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                Expanded(
                                  flex: 4,
                                  child: Wrap(
                                    spacing: 6,
                                    alignment: WrapAlignment.end,
                                    children: [
                                      FilledButton(
                                        key: ValueKey('deleted-restore-$id'),
                                        onPressed: id == null
                                            ? null
                                            : () => Navigator.pop(context, (
                                                id: id,
                                                restore: true,
                                              )),
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: const Text('استرجاع'),
                                      ),
                                      OutlinedButton(
                                        key: ValueKey('deleted-copy-$id'),
                                        onPressed: id == null
                                            ? null
                                            : () => Navigator.pop(context, (
                                                id: id,
                                                restore: false,
                                              )),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        child: const Text('نسخ'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
