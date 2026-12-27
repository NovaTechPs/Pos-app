import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/stock_service.dart';
import '../widgets/product_picker.dart';
import '../widgets/record_filters.dart';
import '../widgets/record_list.dart';

/// «حركات المخزون»: every change of the branch's stock, with the balance before and after it.
class StockMovementsScreen extends StatefulWidget {
  const StockMovementsScreen({
    super.key,
    required this.user,
    this.service = const StockService(),
  });
  final Map<String, dynamic> user;
  final StockService service;

  @override
  State<StockMovementsScreen> createState() => _StockMovementsScreenState();
}

class _StockMovementsScreenState extends State<StockMovementsScreen> {
  final _list = GlobalKey<RecordListState>();
  Map<String, String> _filters = StockService.thisMonth();

  static const _sources = {
    'opening': 'رصيد افتتاحي',
    'manual': 'تعديل مخزون',
    'stock_in': 'سند إدخال',
    'stock_out': 'سند إخراج',
    'stock_voucher_reversal': 'عكس سند مخزون',
    'order': 'فاتورة مبيعات',
    'purchase': 'فاتورة مشتريات',
    'sales_return': 'مردود مبيعات',
    'purchase_return': 'مردود مشتريات',
    'stock_transfer': 'تحويل مخزون',
    'stock_count': 'جرد',
    'transfer_reversal': 'عكس تحويل',
    'sale_reversal': 'عكس فاتورة',
    'sync': 'مزامنة',
  };

  static String _document(Map<String, dynamic> movement) {
    final reference = '${movement['source_reference'] ?? ''}';
    final id = movement['source_id'];
    return [
      _sources[movement['source_type']] ?? 'حركة',
      if (reference.isNotEmpty) reference else if (id != null) '#$id',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('حركات المخزون'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RecordList(
        key: _list,
        query: _filters,
        load: (page) => widget.service.movements(
          SaleData.id(widget.user['branch_id']) ?? 0,
          page,
          filters: _filters,
        ),
        listKey: 'movements',
        empty: 'لا توجد حركات ضمن البحث الحالي.',
        header: RecordFilters(
          filters: _filters,
          onChanged: (filters) => setState(() => _filters = filters),
          searchLabel: 'اسم الصنف أو رقمه أو الباركود، ثم Enter',
          choiceKey: 'source_type',
          choiceLabel: 'مصدر الحركة',
          choices: _sources,
        ),
        itemBuilder: (context, movement) {
          final quantity = SaleData.number(movement['quantity']) ?? 0;
          return Card(
            child: ListTile(
              title: Text(
                '${movement['name'] ?? 'صنف ${movement['product_id']}'}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${_document(movement)}\n${movement['time'] ?? ''}',
              ),
              isThreeLine: true,
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${quantity > 0 ? '+' : ''}${stockQuantity(quantity)}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: quantity > 0
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFDC2626),
                    ),
                  ),
                  Text(
                    'قبل ${stockQuantity(movement['quantity_before'])} · بعد ${stockQuantity(movement['quantity_after'])}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
