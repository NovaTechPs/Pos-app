import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';

/// Only the selected customer is laid out on the sale screen.
class CustomerPicker extends StatelessWidget {
  const CustomerPicker({
    super.key,
    required this.customers,
    required this.value,
    required this.onChanged,
    this.placeholder = 'عميل نقدي',
    this.label,
    this.onRefresh,
    this.appearance,
    this.webDialog = false,
    this.clearable = false,
    this.allowNone = true,
  });

  /// Offers «عميل نقدي» (no customer) in the plain search dialog; off where an account is required.
  final bool allowNone;

  /// Shows an ✕ next to a picked customer that returns the sale to [placeholder] (cash).
  final bool clearable;

  /// Opens the web POS «اختيار الزبون» window instead of the plain search dialog.
  final bool webDialog;

  final List<dynamic> customers;
  final int? value;
  final ValueChanged<int?> onChanged;
  final String placeholder;
  final String? label;
  final Future<List<dynamic>> Function()? onRefresh;

  /// Draws the closed picker from the shown name and whether a customer is chosen (the desktop POS
  /// uses the web «إضافة زبون للفاتورة» button); the dropdown field is used when null.
  final Widget Function(String name, bool chosen)? appearance;

  /// Opens the search window as a tap on the picker does (the sales invoice's F8).
  Future<void> open(BuildContext context) => _open(context);

  Future<void> _open(BuildContext context) async {
    final refreshFuture = onRefresh?.call();
    var query = '';
    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => FutureBuilder<List<dynamic>>(
          future: refreshFuture,
          builder: (context, snapshot) {
            final entries = (snapshot.data ?? customers)
                .whereType<Map>()
                .map(_CustomerSearchEntry.fromMap)
                .toList(growable: false);
            final matches = _search(entries, query);
            final isRefreshing =
                snapshot.connectionState == ConnectionState.waiting;

            if (webDialog) {
              return _webPicker(
                context,
                matches: matches,
                refreshing: isRefreshing,
                failed: snapshot.hasError,
                onQuery: (value) => update(() => query = value),
              );
            }
            return AlertDialog(
              title: const Text('اختيار الزبون أو المورد'),
              content: SizedBox(
                width: 500,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        labelText: 'بحث بالاسم أو الرمز أو الهاتف',
                      ),
                      onChanged: (value) => update(() => query = value),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            Text(
                              'النتائج: ${matches.length} من ${entries.length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (isRefreshing) ...[
                              const SizedBox(width: 8),
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (snapshot.hasError)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'تعذر تحديث القائمة؛ تظهر النسخة المحفوظة.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    if (allowNone)
                      ListTile(
                        title: const Text('عميل نقدي'),
                        onTap: () => Navigator.pop(context, 0),
                      ),
                    Expanded(
                      child: ListView.builder(
                        itemExtent: 56,
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final customer = matches[index].customer;
                          final details = [
                            '${customer['code'] ?? ''}'.trim(),
                            '${customer['phone'] ?? ''}'.trim(),
                            _partyTypeLabel(customer['type']),
                          ].where((value) => value.isNotEmpty).join(' • ');
                          return ListTile(
                            title: Text(
                              '${customer['name']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(details, maxLines: 1),
                            onTap: () => Navigator.pop(
                              context,
                              SaleData.id(customer['id']),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('إلغاء'),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (chosen != null) onChanged(chosen == 0 ? null : chosen);
  }

  static const _slate900 = Color(0xFF0F172A);
  static const _slate500 = Color(0xFF64748B);
  static const _slate400 = Color(0xFF94A3B8);
  static const _slate100 = Color(0xFFF1F5F9);
  static const _blue200 = Color(0xFFBFDBFE);
  static const _blue500 = Color(0xFF3B82F6);
  static const _blue600 = Color(0xFF2563EB);

  /// The web POS customer window: title and hint, a close ×, a search box and
  /// rows of name · phone · «اختيار». «عميل نقدي», always first, leaves the sale without a customer.
  Widget _webPicker(
    BuildContext context, {
    required List<_CustomerSearchEntry> matches,
    required bool refreshing,
    required bool failed,
    required ValueChanged<String> onQuery,
  }) {
    Widget row({
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      Key? key,
    }) => ListTile(
      key: key,
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      hoverColor: const Color(0xFFEFF6FF),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w900,
          color: _slate900,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: _slate400,
        ),
      ),
      trailing: const Text(
        'اختيار',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: _blue600,
        ),
      ),
    );

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 576, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _slate100)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'اختيار الزبون',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: _slate900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          failed
                              ? 'تعذر تحديث القائمة؛ تظهر النسخة المحفوظة.'
                              : 'يمكنك ترك الفاتورة بدون زبون',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (refreshing)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: _slate400, size: 22),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: TextField(
                key: const Key('customer-picker-search'),
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: onQuery,
                style: const TextStyle(fontSize: 14, color: _slate900),
                decoration: InputDecoration(
                  hintText: 'ابحث باسم الزبون أو الهاتف...',
                  hintStyle: const TextStyle(fontSize: 14, color: _slate400),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _blue200),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _blue500, width: 1.4),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: row(
                key: const Key('customer-picker-none'),
                title: 'عميل نقدي',
                subtitle: 'فاتورة بدون زبون',
                onTap: () => Navigator.pop(context, 0),
              ),
            ),
            Flexible(
              child: matches.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'لا يوجد زبون مطابق',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: _slate400),
                      ),
                    )
                  : Scrollbar(
                      thumbVisibility: true,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                        itemExtent: 68,
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final customer = matches[index].customer;
                          final phone = '${customer['phone'] ?? ''}'.trim();
                          return row(
                            title: '${customer['name']}',
                            subtitle: phone.isEmpty ? 'بدون هاتف' : phone,
                            onTap: () => Navigator.pop(
                              context,
                              SaleData.id(customer['id']),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static List<_CustomerSearchEntry> _search(
    List<_CustomerSearchEntry> entries,
    String value,
  ) {
    final query = ProductCatalog.normalizeSearch(value);
    final digitQuery = _digitsOnly(value);
    if (query.isEmpty && digitQuery.isEmpty) {
      return entries;
    }

    final matches = entries
        .where((entry) => entry.matches(query, digitQuery))
        .toList(growable: false);
    matches.sort((left, right) {
      final rank = left
          .rank(query, digitQuery)
          .compareTo(right.rank(query, digitQuery));
      return rank != 0 ? rank : left.name.compareTo(right.name);
    });

    return matches;
  }

  static String _partyTypeLabel(Object? type) => switch (type) {
    'supplier' => 'مورد',
    'both' => 'زبون ومورد',
    _ => 'زبون',
  };

  static String _digitsOnly(String value) => value
      .replaceAll('٠', '0')
      .replaceAll('١', '1')
      .replaceAll('٢', '2')
      .replaceAll('٣', '3')
      .replaceAll('٤', '4')
      .replaceAll('٥', '5')
      .replaceAll('٦', '6')
      .replaceAll('٧', '7')
      .replaceAll('٨', '8')
      .replaceAll('٩', '9')
      .replaceAll('۰', '0')
      .replaceAll('۱', '1')
      .replaceAll('۲', '2')
      .replaceAll('۳', '3')
      .replaceAll('۴', '4')
      .replaceAll('۵', '5')
      .replaceAll('۶', '6')
      .replaceAll('۷', '7')
      .replaceAll('۸', '8')
      .replaceAll('۹', '9')
      .replaceAll(RegExp('[^0-9]'), '');

  @override
  Widget build(BuildContext context) {
    var name = value == null ? placeholder : 'عميل #$value';
    if (value != null) {
      for (final customer in customers) {
        if (SaleData.id(customer['id']) == value) {
          name = '${customer['name']}';
          break;
        }
      }
    }
    if (appearance != null) {
      return InkWell(
        onTap: () => _open(context),
        borderRadius: BorderRadius.circular(12),
        child: appearance!(name, value != null),
      );
    }
    return InkWell(
      onTap: () => _open(context),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (clearable && value != null)
              IconButton(
                key: const Key('customer-picker-clear'),
                tooltip: 'إزالة الزبون والرجوع إلى $placeholder',
                onPressed: () => onChanged(null),
                icon: const Icon(Icons.close, size: 20),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
              ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

class _CustomerSearchEntry {
  const _CustomerSearchEntry({
    required this.customer,
    required this.name,
    required this.searchText,
    required this.numericValues,
  });

  factory _CustomerSearchEntry.fromMap(Map customer) {
    final values = [
      '${customer['name'] ?? ''}',
      '${customer['code'] ?? ''}',
      '${customer['phone'] ?? ''}',
      '${customer['email'] ?? ''}',
      '${customer['tax_number'] ?? ''}',
      '${customer['id'] ?? ''}',
    ];

    return _CustomerSearchEntry(
      customer: customer,
      name: ProductCatalog.normalizeSearch('${customer['name'] ?? ''}'),
      searchText: ProductCatalog.normalizeSearch(values.join(' ')),
      numericValues: values
          .map(CustomerPicker._digitsOnly)
          .where((value) => value.isNotEmpty)
          .toList(growable: false),
    );
  }

  final Map customer;
  final String name;
  final String searchText;
  final List<String> numericValues;

  bool matches(String query, String digitQuery) =>
      (query.isNotEmpty && ProductCatalog.matchesWords(searchText, query)) ||
      (digitQuery.isNotEmpty &&
          numericValues.any((value) => value.contains(digitQuery)));

  int rank(String query, String digitQuery) {
    final exact =
        query.isNotEmpty && searchText == query ||
        digitQuery.isNotEmpty && numericValues.contains(digitQuery);
    if (exact) {
      return 0;
    }

    final startsWith =
        query.isNotEmpty && searchText.startsWith(query) ||
        digitQuery.isNotEmpty &&
            numericValues.any((value) => value.startsWith(digitQuery));
    return startsWith ? 1 : 2;
  }
}
