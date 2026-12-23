import 'dart:async';

import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/management_service.dart';
import '../services/pos_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

String _quantity(Object? value) {
  final number = SaleData.number(value) ?? 0;
  return number == number.roundToDouble()
      ? '${number.toInt()}'
      : number.toStringAsFixed(3);
}

/// «تحويلات المخزون»: the branch's transfers, and a new transfer request. The stock moves
/// when the request is approved.
class StockTransfersScreen extends StatefulWidget {
  const StockTransfersScreen({
    super.key,
    required this.user,
    this.service = const ManagementService(),
    this.loadCategories,
  });
  final Map<String, dynamic> user;
  final ManagementService service;
  final Future<List<dynamic>> Function(int branchId)? loadCategories;

  @override
  State<StockTransfersScreen> createState() => _StockTransfersScreenState();
}

class _StockTransfersScreenState extends State<StockTransfersScreen> {
  final _list = GlobalKey<RecordListState>();

  static const _statuses = {
    'pending': ('بانتظار الاعتماد', Color(0xFFB45309)),
    'completed': ('مكتمل', Color(0xFF16A34A)),
    'cancelled': ('ملغى', Color(0xFFDC2626)),
  };

  Future<void> _add() async {
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => StockTransferEditor(
          branchId: SaleData.id(widget.user['branch_id']),
          service: widget.service,
          loadCategories:
              widget.loadCategories ??
              (branch) => PosService().fetchCategories(branch),
        ),
      ),
    );
    if (saved != null && mounted) _done(saved);
  }

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _answer(
    Map<String, dynamic> transfer, {
    required bool approve,
  }) async {
    var message = keptOnDevice;
    final done = await showRecordForm(
      context,
      title: approve
          ? 'اعتماد التحويل ونقل الكميات بين الفرعين؟'
          : transfer['status'] == 'completed'
          ? 'إلغاء التحويل وإرجاع الكميات إلى الفرع المرسل؟'
          : 'إلغاء طلب التحويل؟',
      saveLabel: approve ? 'اعتماد' : 'إلغاء التحويل',
      cancelLabel: 'تراجع',
      fields: const [],
      save: (_) async {
        final sent = await widget.service.answerTransfer(
          transfer,
          approve: approve,
        );
        if (sent != null) {
          message = approve
              ? 'اعتُمد التحويل وتحرك المخزون.'
              : 'أُلغي التحويل.';
        }
      },
    );
    if (done && mounted) _done(message);
  }

  static String _branch(Object? branch) =>
      branch is Map ? '${branch['name'] ?? ''}' : '—';

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('تحويلات المخزون'),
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
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('تحويل جديد'),
      ),
      body: RecordList(
        key: _list,
        load: (_) => widget.service.transfers(),
        listKey: 'transfers',
        empty: 'لا توجد تحويلات لهذا الفرع.',
        searchLabel: 'بحث برقم التحويل أو الفرع أو الصنف',
        searchText: (transfer) => [
          transfer['transfer_number'],
          _branch(transfer['from_branch']),
          _branch(transfer['to_branch']),
          for (final item in transfer['items'] as List? ?? const [])
            ((item as Map)['product'] as Map?)?['name'],
        ].join(' '),
        itemBuilder: (_, transfer) {
          final items = transfer['items'] as List? ?? const [];
          final (label, color) =
              _statuses[transfer['status']] ??
              ('${transfer['status']}', Colors.grey);
          return Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              title: Text(
                '${_branch(transfer['from_branch'])} ← ${_branch(transfer['to_branch'])}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${transfer['transfer_number'] ?? ''} · ${recordDay(transfer['transfer_date'])} · ${items.length} صنف',
              ),
              trailing: Text(
                label,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
              children: [
                for (final item in items.whereType<Map>())
                  ListTile(
                    dense: true,
                    title: Text(
                      '${(item['product'] as Map?)?['name'] ?? 'صنف ${item['product_id']}'}',
                    ),
                    trailing: Text(_quantity(item['quantity'])),
                  ),
                if ('${transfer['notes'] ?? ''}'.isNotEmpty)
                  ListTile(dense: true, title: Text('${transfer['notes']}')),
                if (transfer['offline_pending'] == true)
                  const ListTile(dense: true, title: Text(keptOnDevice))
                else if (SaleData.id(transfer['id']) != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        if (transfer['status'] == 'pending')
                          FilledButton.icon(
                            onPressed: () => _answer(transfer, approve: true),
                            icon: const Icon(Icons.check),
                            label: const Text('اعتماد'),
                          ),
                        if (transfer['status'] != 'cancelled')
                          OutlinedButton.icon(
                            onPressed: () => _answer(transfer, approve: false),
                            icon: const Icon(Icons.close),
                            label: const Text('إلغاء التحويل'),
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

/// A new transfer request: the two branches, the products and their quantities.
class StockTransferEditor extends StatefulWidget {
  const StockTransferEditor({
    super.key,
    required this.branchId,
    required this.service,
    required this.loadCategories,
  });
  final int? branchId;
  final ManagementService service;
  final Future<List<dynamic>> Function(int branchId) loadCategories;

  @override
  State<StockTransferEditor> createState() => _StockTransferEditorState();
}

class _StockTransferEditorState extends State<StockTransferEditor> {
  final _notes = TextEditingController();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _branches = [];
  ProductCatalog? _products;
  final _lines = <int, ({String name, double quantity})>{};
  int? _from, _to;
  bool _loading = true, _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBranches());
  }

  @override
  void dispose() {
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadBranches() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.service.branches();
      if (!mounted) return;
      _branches = [
        for (final branch in (data['branches'] as List? ?? const []))
          Map<String, dynamic>.from(branch as Map),
      ];
      final ids = _branches.map((branch) => SaleData.id(branch['id']));
      _from = ids.contains(widget.branchId) ? widget.branchId : ids.firstOrNull;
      await _loadProducts();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  /// The products of the branch the stock leaves, with its quantities.
  Future<void> _loadProducts() async {
    final from = _from;
    if (from == null) return setState(() => _loading = false);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final categories = await widget.loadCategories(from);
      if (!mounted || from != _from) return;
      setState(() {
        _products = ProductCatalog(categories);
        _loading = false;
      });
    } catch (error) {
      if (!mounted || from != _from) return;
      setState(() {
        _products = null;
        _loading = false;
        _error = '$error';
      });
    }
  }

  void _pickFrom(int? branch) {
    if (branch == null || branch == _from) return;
    setState(() {
      _from = branch;
      if (_to == branch) _to = null;
      // The quantities belonged to the other branch's stock.
      _lines.clear();
      _products = null;
    });
    unawaited(_loadProducts());
  }

  Iterable<Map> get _matches => _search.text.trim().isEmpty
      ? const []
      : _products?.search(_search.text, null).whereType<Map>().take(30) ??
            const [];

  Future<void> _setQuantity(int id, String name, {double? stock}) async {
    await showRecordForm(
      context,
      title: name,
      saveLabel: 'تم',
      fields: [
        RecordField(
          'quantity',
          stock == null ? 'الكمية' : 'الكمية (المتوفر ${_quantity(stock)})',
          initial: _lines[id] == null ? 1 : _quantity(_lines[id]!.quantity),
          number: true,
          positive: true,
          required: true,
        ),
      ],
      save: (values) async => setState(() {
        _lines[id] = (name: name, quantity: values['quantity'] as double);
        _search.clear();
      }),
    );
  }

  Future<void> _save() async {
    if (_saving || _from == null || _to == null || _lines.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final sent = await widget.service.addTransfer(
        {
          'from_branch_id': _from,
          'to_branch_id': _to,
          'items': [
            for (final line in _lines.entries)
              {'product_id': line.key, 'quantity': line.value.quantity},
          ],
          if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        },
        names: {
          'from_branch': _named(_from),
          'to_branch': _named(_to),
          'items': [
            for (final line in _lines.entries)
              {
                'product_id': line.key,
                'quantity': line.value.quantity,
                'product': {'name': line.value.name},
              },
          ],
        },
      );
      if (mounted) {
        Navigator.pop(
          context,
          sent == null
              ? keptOnDevice
              : 'أُنشئ طلب التحويل؛ يتحرك المخزون بعد اعتماده.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  Map<String, dynamic>? _named(int? id) =>
      _branches.where((branch) => SaleData.id(branch['id']) == id).firstOrNull;

  Widget _branchPicker(
    String label,
    int? value,
    ValueChanged<int?> onChanged, {
    int? except,
  }) => DropdownButtonFormField<int>(
    key: ValueKey('$label-$value-$except'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final branch in _branches)
        if (SaleData.id(branch['id']) case final id? when id != except)
          DropdownMenuItem(value: id, child: Text('${branch['name']}')),
    ],
    onChanged: _saving ? null : onChanged,
  );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('تحويل مخزون جديد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                key: const Key('transfer-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_error != null && _products == null)
            OutlinedButton(
              onPressed: _loading
                  ? null
                  : _branches.isEmpty
                  ? _loadBranches
                  : _loadProducts,
              child: const Text('إعادة المحاولة'),
            ),
          if (!_loading && _branches.length == 1)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'حسابك يرى فرعاً واحداً؛ إنشاء التحويل يحتاج حساباً يرى الفرعين.',
              ),
            ),
          _branchPicker('من فرع', _from, _pickFrom),
          const SizedBox(height: 12),
          _branchPicker(
            'إلى فرع',
            _to,
            (branch) => setState(() => _to = branch),
            except: _from,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('transfer-search'),
            controller: _search,
            enabled: !_saving && _products != null,
            decoration: const InputDecoration(
              labelText: 'أضف صنفاً بالاسم أو الباركود',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
          for (final product in _matches)
            if (SaleData.id(product['id']) case final id?)
              ListTile(
                key: ValueKey('transfer-product-$id'),
                dense: true,
                title: Text('${product['name']}'),
                trailing: Text(
                  'المتوفر ${_quantity(product['stock_quantity'])}',
                ),
                onTap: () => _setQuantity(
                  id,
                  '${product['name']}',
                  stock: SaleData.number(product['stock_quantity']),
                ),
              ),
          const SizedBox(height: 12),
          for (final line in _lines.entries)
            Card(
              child: ListTile(
                title: Text(line.value.name),
                subtitle: Text('الكمية ${_quantity(line.value.quantity)}'),
                onTap: _saving
                    ? null
                    : () => _setQuantity(line.key, line.value.name),
                trailing: IconButton(
                  tooltip: 'حذف',
                  onPressed: _saving
                      ? null
                      : () => setState(() => _lines.remove(line.key)),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: 'ملاحظات'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('transfer-save'),
            onPressed: _saving || _from == null || _to == null || _lines.isEmpty
                ? null
                : _save,
            child: Text(_saving ? 'جارٍ الحفظ…' : 'إنشاء طلب التحويل'),
          ),
        ],
      ),
    ),
  );
}
