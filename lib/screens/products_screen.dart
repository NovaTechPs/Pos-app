import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/product_maintenance_service.dart';
import '../services/stock_service.dart';
import '../widgets/product_edit_dialog.dart';
import '../widgets/product_picker.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';
import 'barcode_scan_screen.dart';

/// «المنتجات»: the branch's products, their prices and stock. Adding and editing also work
/// without internet; the stock itself is corrected by a count («الجرد»).
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({
    super.key,
    required this.user,
    this.service = const StockService(),
  });
  final Map<String, dynamic> user;
  final StockService service;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _list = GlobalKey<RecordListState>();
  List<Map<String, dynamic>> _products = const [];
  List<Map<String, dynamic>> _categories = const [];
  int _category = 0;
  String _stock = 'all';

  static const _stocks = {
    'all': 'كل المخزون',
    'available': 'متوفر',
    'low': 'وصل حد التنبيه',
    'out': 'نافد',
    'unpriced': 'بلا سعر بيع',
  };

  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;

  Future<Map<String, dynamic>> _load(int _) async {
    final data = await widget.service.products(_branch);
    if (mounted) {
      setState(() {
        _products = (data['products'] as List).cast();
        _categories = (data['categories'] as List).cast();
      });
    }
    return data;
  }

  bool _shown(Map<String, dynamic> product) {
    if (_category != 0 && SaleData.id(product['category_id']) != _category) {
      return false;
    }
    final stock = SaleData.number(product['stock_quantity']) ?? 0;
    return switch (_stock) {
      'available' => stock > 0,
      'low' =>
        stock > 0 && stock <= (SaleData.number(product['alert_quantity']) ?? 0),
      'out' => stock <= 0,
      'unpriced' => (SaleData.number(product['retail_price']) ?? 0) <= 0,
      _ => true,
    };
  }

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _add([String barcode = '']) async {
    var message = keptOnDevice;
    final saved = await showRecordForm(
      context,
      title: 'إضافة منتج',
      fields: [
        const RecordField('name', 'الاسم', required: true),
        RecordField('barcode', 'الباركود', initial: barcode),
        RecordField(
          'category_id',
          'التصنيف',
          initial: _category == 0 ? null : _category,
          options: {
            for (final category in _categories)
              category['id'] as int: '${category['name']}',
          },
        ),
        for (final (name, label) in const [
          ('cost_price', 'سعر التكلفة'),
          ('retail_price', 'سعر المفرق'),
          ('wholesale_price', 'سعر الجملة'),
          ('stock_quantity', 'الكمية الافتتاحية'),
        ])
          RecordField(
            name,
            label,
            initial: 0,
            number: true,
            required: true,
            max: 999999999,
          ),
      ],
      save: (values) async {
        final sent = await widget.service.addProduct({
          'branch_id': _branch,
          ...values,
        });
        if (sent != null) message = 'تمت إضافة المنتج.';
      },
    );
    if (saved && mounted) _done(message);
  }

  Future<void> _edit(Map<String, dynamic> product) async {
    final id = SaleData.id(product['id']);
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('منتج جديد لم يُرسل بعد؛ يمكن تعديله بعد المزامنة.'),
        ),
      );
      return;
    }
    final saved = await showProductEditDialog(
      context,
      productId: id,
      branchId: _branch,
      service: ProductMaintenanceService(
        savedForm: StockService.savedForm(product, _branch, _categories),
      ),
    );
    if (saved == null || !mounted) return;
    _done(saved['offline_pending'] == true ? keptOnDevice : 'تم حفظ المنتج.');
  }

  Future<void> _delete(Map<String, dynamic> product) async {
    final deleted = await showRecordForm(
      context,
      title: 'حذف المنتج «${product['name']}» نهائياً؟',
      saveLabel: 'حذف',
      fields: const [],
      save: (_) => widget.service.deleteProduct(SaleData.id(product['id'])!),
    );
    if (deleted && mounted) _done('تم حذف المنتج.');
  }

  /// Opens the scanned product, or offers to add it.
  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScanScreen()),
    );
    final code = value?.trim().toLowerCase() ?? '';
    if (code.isEmpty || !mounted) return;
    final product = _products
        .where(
          (row) => (row['barcodes'] as List? ?? const []).any(
            (barcode) => '$barcode'.toLowerCase() == code,
          ),
        )
        .firstOrNull;
    await (product == null ? _add(value!.trim()) : _edit(product));
  }

  Widget _filters() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<int>(
            key: ValueKey('product-category-${_categories.length}'),
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'التصنيف'),
            items: [
              const DropdownMenuItem(value: 0, child: Text('كل التصنيفات')),
              for (final category in _categories)
                DropdownMenuItem(
                  value: category['id'] as int,
                  child: Text('${category['name']}'),
                ),
            ],
            onChanged: (value) => setState(() => _category = value ?? 0),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String>(
            key: const Key('product-stock'),
            initialValue: _stock,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'المخزون'),
            items: [
              for (final stock in _stocks.entries)
                DropdownMenuItem(value: stock.key, child: Text(stock.value)),
            ],
            onChanged: (value) => setState(() => _stock = value ?? 'all'),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('المنتجات'),
        actions: [
          if (scansWithCamera)
            IconButton(
              tooltip: 'مسح الباركود',
              onPressed: _scan,
              icon: const Icon(Icons.qr_code_scanner),
            ),
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('إضافة منتج'),
      ),
      body: RecordList(
        key: _list,
        load: _load,
        listKey: 'products',
        empty: 'لا توجد منتجات مطابقة.',
        header: _filters(),
        where: _shown,
        searchLabel: 'بحث بالاسم أو الباركود أو الرقم',
        searchText: (product) => [
          product['name'],
          product['product_number'] ?? '',
          ...product['barcodes'] as List? ?? const [],
        ].join(' '),
        itemBuilder: (context, product) {
          final stock = SaleData.number(product['stock_quantity']) ?? 0;
          final price = SaleData.number(product['retail_price']);
          return Card(
            child: ListTile(
              title: Text(
                '${product['name']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  if (product['category_name'] != null)
                    '${product['category_name']}',
                  if ((product['barcodes'] as List? ?? const []).isNotEmpty)
                    '${(product['barcodes'] as List).first}',
                  if (product['offline_pending'] == true) 'بانتظار الإرسال',
                ].join(' · '),
              ),
              onTap: () => _edit(product),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        price == null ? 'بلا سعر' : price.toStringAsFixed(2),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'المخزون ${stockQuantity(stock)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: stock <= 0
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                    ],
                  ),
                  if (SaleData.id(product['id']) != null)
                    IconButton(
                      tooltip: 'حذف',
                      onPressed: () => _delete(product),
                      icon: const Icon(Icons.delete_outline),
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
