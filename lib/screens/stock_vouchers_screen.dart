import 'dart:async';

import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/stock_service.dart';
import '../widgets/product_picker.dart';
import '../widgets/record_filters.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

const _types = {'in': 'سند إدخال', 'out': 'سند إخراج'};

/// «سندات المخزون»: stock brought in or taken out without an invoice. New vouchers also work
/// without internet; changing or deleting a saved one needs the server.
class StockVouchersScreen extends StatefulWidget {
  const StockVouchersScreen({
    super.key,
    required this.user,
    this.service = const StockService(),
  });
  final Map<String, dynamic> user;
  final StockService service;

  @override
  State<StockVouchersScreen> createState() => _StockVouchersScreenState();
}

class _StockVouchersScreenState extends State<StockVouchersScreen> {
  final _list = GlobalKey<RecordListState>();
  Map<String, String> _filters = const {};

  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _open([Map<String, dynamic>? voucher]) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => StockVoucherEditor(
          branchId: _branch,
          service: widget.service,
          voucher: voucher,
        ),
      ),
    );
    if (message != null && mounted) _done(message);
  }

  Future<void> _delete(Map<String, dynamic> voucher) async {
    final deleted = await showRecordForm(
      context,
      title:
          'حذف السند ${voucher['voucher_number'] ?? ''} وعكس أثره على المخزون؟',
      saveLabel: 'حذف',
      fields: const [],
      save: (_) =>
          widget.service.deleteVoucher(_branch, SaleData.id(voucher['id'])!),
    );
    if (deleted && mounted) _done('حُذف السند وعُكس أثره على المخزون.');
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سندات المخزون'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _open,
        icon: const Icon(Icons.add),
        label: const Text('سند جديد'),
      ),
      body: RecordList(
        key: _list,
        query: _filters,
        load: (page) =>
            widget.service.vouchers(_branch, page, filters: _filters),
        listKey: 'vouchers',
        empty: 'لا توجد سندات مطابقة.',
        header: RecordFilters(
          filters: _filters,
          onChanged: (filters) => setState(() => _filters = filters),
          searchLabel: 'رقم السند أو الصنف، ثم Enter',
          choiceKey: 'type',
          choiceLabel: 'النوع',
          choices: _types,
        ),
        itemBuilder: (_, voucher) {
          final items = (voucher['items'] as List? ?? const [])
              .whereType<Map>();
          final incoming = voucher['type'] == 'in';
          final known = SaleData.id(voucher['id']) != null;
          return Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: Icon(
                incoming ? Icons.south_west : Icons.north_east,
                color: incoming
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFDC2626),
              ),
              title: Text(
                '${_types[voucher['type']]} ${voucher['voucher_number'] ?? ''}'
                    .trim(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  recordDay(voucher['created_at']),
                  '${items.length} صنف',
                  if ('${voucher['notes'] ?? ''}'.isNotEmpty)
                    '${voucher['notes']}',
                  if (!known) 'بانتظار الإرسال',
                ].join(' · '),
              ),
              children: [
                for (final item in items)
                  ListTile(
                    dense: true,
                    title: Text(
                      '${(item['product'] as Map?)?['name'] ?? 'صنف ${item['product_id']}'}',
                    ),
                    subtitle: Text(
                      'التكلفة ${(SaleData.number(item['unit_cost']) ?? 0).toStringAsFixed(2)}',
                    ),
                    trailing: Text(stockQuantity(item['quantity'])),
                  ),
                if (known)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _open(voucher),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('تعديل'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _delete(voucher),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('حذف'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _Line {
  _Line(this.id, this.name, Object? quantity, Object? cost)
    : quantity = TextEditingController(text: stockQuantity(quantity)),
      cost = TextEditingController(
        text: (SaleData.number(cost) ?? 0).toStringAsFixed(2),
      );
  final int id;
  final String name;
  final TextEditingController quantity, cost;

  double? get count {
    final number = SaleData.number(quantity.text);
    return number == null || number <= 0 ? null : number;
  }

  double? get price {
    final number = SaleData.number(cost.text);
    return number == null || number < 0 ? null : number;
  }

  void dispose() {
    quantity.dispose();
    cost.dispose();
  }
}

/// A new stock voucher, or changing a saved one.
class StockVoucherEditor extends StatefulWidget {
  const StockVoucherEditor({
    super.key,
    required this.branchId,
    required this.service,
    this.voucher,
  });
  final int branchId;
  final StockService service;
  final Map<String, dynamic>? voucher;

  @override
  State<StockVoucherEditor> createState() => _StockVoucherEditorState();
}

class _StockVoucherEditorState extends State<StockVoucherEditor> {
  /// The server's limit for one voucher.
  static const _maxLines = 100;

  late final int? _id = SaleData.id(widget.voucher?['id']);
  late String _type = '${widget.voucher?['type'] ?? 'in'}';
  late final _notes = TextEditingController(
    text: '${widget.voucher?['notes'] ?? ''}',
  );
  late final List<_Line> _lines = [
    for (final item
        in (widget.voucher?['items'] as List? ?? const []).whereType<Map>())
      _Line(
        SaleData.id(item['product_id'])!,
        '${(item['product'] as Map?)?['name'] ?? 'صنف ${item['product_id']}'}',
        item['quantity'],
        item['unit_cost'],
      ),
  ];

  /// What could leave the branch: its stock, without what the edited voucher did to it.
  final _available = <int, double>{};
  ProductCatalog? _products;
  bool _loading = true, _saving = false, _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.service.products(widget.branchId);
      if (!mounted) return;
      final rows = [
        for (final row in (data['products'] as List).whereType<Map>())
          if (SaleData.id(row['id']) != null) row,
      ];
      setState(() {
        for (final row in rows) {
          _available[SaleData.id(row['id'])!] =
              SaleData.number(row['stock_quantity']) ?? 0;
        }
        for (final item
            in (widget.voucher?['items'] as List? ?? const [])
                .whereType<Map>()) {
          final id = SaleData.id(item['product_id'])!;
          final quantity = SaleData.number(item['quantity']) ?? 0;
          _available[id] =
              (_available[id] ?? 0) +
              (widget.voucher?['type'] == 'in' ? -quantity : quantity);
        }
        _products = ProductCatalog([
          {'products': rows},
        ]);
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _add(Map product, {required bool scanned}) {
    final id = SaleData.id(product['id'])!;
    final index = _lines.indexWhere((line) => line.id == id);
    if (index < 0 && _lines.length >= _maxLines) {
      setState(() => _error = 'السند الواحد يتسع لـ $_maxLines صنف.');
      return;
    }
    setState(() {
      _changed = true;
      _error = null;
      if (index < 0) {
        _lines.insert(
          0,
          _Line(id, '${product['name']}', 1, product['cost_price']),
        );
        return;
      }
      final line = _lines.removeAt(index);
      if (scanned) line.quantity.text = stockQuantity((line.count ?? 0) + 1);
      _lines.insert(0, line);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_lines.any((line) => line.count == null || line.price == null)) {
      setState(() => _error = 'أدخل كمية أكبر من صفر وتكلفة صحيحة لكل صنف.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final voucher = {
      'branch_id': widget.branchId,
      'type': _type,
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      'items': [
        for (final line in _lines)
          {
            'product_id': line.id,
            'quantity': line.count,
            'unit_cost': line.price,
          },
      ],
    };
    try {
      var message = 'حُفظ السند وعُدّل المخزون.';
      if (_id case final id?) {
        await widget.service.updateVoucher(id, voucher);
      } else {
        final sent = await widget.service.addVoucher(
          voucher,
          names: {for (final line in _lines) line.id: line.name},
        );
        if (sent == null) message = keptOnDevice;
      }
      if (mounted) Navigator.pop(context, message);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  /// Leaving with unsaved lines asks first.
  Future<void> _leave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الخروج دون حفظ السند؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('متابعة السند'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('خروج دون حفظ'),
            ),
          ],
        ),
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  Widget _number(String key, String label, TextEditingController controller) =>
      Expanded(
        child: TextField(
          key: ValueKey(key),
          controller: controller,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
          onChanged: (_) => setState(() => _changed = true),
        ),
      );

  Widget _lineCard(_Line line) {
    final available = _available[line.id];
    final tooMuch =
        _type == 'out' &&
        available != null &&
        (line.count ?? 0) > available + .0005;
    return Card(
      key: ValueKey('voucher-line-${line.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'إزالة',
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _lines.remove(line);
                          _changed = true;
                        }),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (available != null)
              Text(
                tooMuch
                    ? 'المتوفر ${stockQuantity(available)}؛ يرفض الخادم إخراج أكثر من المتوفر.'
                    : 'المتوفر ${stockQuantity(available)}',
                style: TextStyle(
                  fontSize: 12,
                  color: tooMuch ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                _number('voucher-quantity-${line.id}', 'الكمية', line.quantity),
                const SizedBox(width: 8),
                _number('voucher-cost-${line.id}', 'تكلفة الوحدة', line.cost),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = [
      if (_loading) const LinearProgressIndicator(),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            _error!,
            key: const Key('voucher-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (!_loading && _products == null)
        OutlinedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
      SegmentedButton<String>(
        segments: [
          for (final type in _types.entries)
            ButtonSegment(value: type.key, label: Text(type.value)),
        ],
        selected: {_type},
        onSelectionChanged: _saving
            ? null
            : (picked) => setState(() {
                _type = picked.single;
                _changed = true;
              }),
      ),
      const SizedBox(height: 12),
      ProductPicker(products: _products, enabled: !_saving, onPicked: _add),
      const SizedBox(height: 12),
      TextField(
        controller: _notes,
        enabled: !_saving,
        maxLength: 1000,
        decoration: const InputDecoration(
          labelText: 'ملاحظات',
          counterText: '',
        ),
        onChanged: (_) => _changed = true,
      ),
      const SizedBox(height: 12),
    ];
    return PopScope(
      canPop: !_saving && (!_changed || _lines.isEmpty),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_saving) unawaited(_leave());
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              _id == null
                  ? 'سند مخزون جديد'
                  : 'تعديل السند ${widget.voucher?['voucher_number'] ?? ''}',
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                key: const Key('voucher-save'),
                onPressed: _saving || _lines.isEmpty ? null : _save,
                child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ ${_types[_type]}'),
              ),
            ),
          ),
          body: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: top.length + _lines.length,
            itemBuilder: (_, index) => index < top.length
                ? top[index]
                : _lineCard(_lines[index - top.length]),
          ),
        ),
      ),
    );
  }
}
