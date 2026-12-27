import 'dart:async';

import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/stock_service.dart';
import '../widgets/product_picker.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

/// «الجرد»: the branch's counts. A new count is made on the device, by search or barcode, and
/// approved with or without internet.
class StockCountsScreen extends StatefulWidget {
  const StockCountsScreen({
    super.key,
    required this.user,
    this.service = const StockService(),
  });
  final Map<String, dynamic> user;
  final StockService service;

  @override
  State<StockCountsScreen> createState() => _StockCountsScreenState();
}

class _StockCountsScreenState extends State<StockCountsScreen> {
  final _list = GlobalKey<RecordListState>();
  bool _unfinished = false;

  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;

  @override
  void initState() {
    super.initState();
    unawaited(_checkDraft());
  }

  Future<void> _checkDraft() async {
    final draft = await widget.service.localDraft(_branch);
    if (mounted) setState(() => _unfinished = draft != null);
  }

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _count() async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            StockCountEditor(branchId: _branch, service: widget.service),
      ),
    );
    if (!mounted) return;
    unawaited(_checkDraft());
    if (message != null) _done(message);
  }

  Future<void> _open(Map<String, dynamic> count) => showDialog<void>(
    context: context,
    builder: (_) => _CountDetails(
      load: widget.service.count(_branch, SaleData.id(count['id'])!),
    ),
  );

  Future<void> _draft(
    Map<String, dynamic> count, {
    required bool approve,
  }) async {
    final id = SaleData.id(count['id'])!;
    final done = await showRecordForm(
      context,
      title: approve
          ? 'اعتماد الجرد وتعديل المخزون حسب الكميات المعدودة؟'
          : 'حذف مسودة الجرد؟',
      saveLabel: approve ? 'اعتماد' : 'حذف',
      fields: const [],
      save: (_) => approve
          ? widget.service.approveDraft(_branch, id)
          : widget.service.deleteDraft(_branch, id),
    );
    if (done && mounted) {
      _done(approve ? 'اعتُمد الجرد وعُدّل المخزون.' : 'حُذفت مسودة الجرد.');
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('الجرد'),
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
        onPressed: _count,
        icon: Icon(_unfinished ? Icons.edit_outlined : Icons.add),
        label: Text(_unfinished ? 'متابعة الجرد' : 'جرد جديد'),
      ),
      body: RecordList(
        key: _list,
        load: (page) => widget.service.counts(_branch, page),
        listKey: 'counts',
        empty: 'لا يوجد جرد لهذا الفرع.',
        itemBuilder: (_, count) {
          final known = SaleData.id(count['id']) != null;
          final pending = count['offline_pending'] == true;
          final draft = known && count['status'] == 'draft';
          return Card(
            child: Column(
              children: [
                ListTile(
                  title: Text(
                    known ? 'جرد رقم ${count['id']}' : 'جرد على هذا الجهاز',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      recordDay(count['created_at']),
                      '${count['items_count'] ?? 0} صنف',
                      if (count['creator'] is Map)
                        '${(count['creator'] as Map)['name']}',
                    ].join(' · '),
                  ),
                  trailing: Text(
                    pending
                        ? 'بانتظار الإرسال'
                        : draft
                        ? 'مسودة'
                        : 'معتمد',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: pending || draft
                          ? const Color(0xFFB45309)
                          : const Color(0xFF16A34A),
                    ),
                  ),
                  onTap: known ? () => _open(count) : null,
                ),
                if (draft)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => _draft(count, approve: true),
                          child: const Text('اعتماد'),
                        ),
                        OutlinedButton(
                          onPressed: () => _draft(count, approve: false),
                          child: const Text('حذف المسودة'),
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

class _CountDetails extends StatelessWidget {
  const _CountDetails({required this.load});
  final Future<Map<String, dynamic>> load;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: AlertDialog(
      title: const Text('تفاصيل الجرد'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: FutureBuilder<Map<String, dynamic>>(
          future: load,
          builder: (_, answer) {
            if (answer.hasError) return Center(child: Text('${answer.error}'));
            final items = answer.data?['items'] as List?;
            if (items == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
              children: [
                for (final item in items.whereType<Map>())
                  ListTile(
                    dense: true,
                    title: Text('${item['name']}'),
                    subtitle: Text(
                      'المعدود ${stockQuantity(item['counted_quantity'])} · النظام ${stockQuantity(item['system_quantity'])}',
                    ),
                    trailing: Text(
                      'الفرق ${stockQuantity(item['difference'])}',
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إغلاق'),
        ),
      ],
    ),
  );
}

class _Line {
  _Line(this.id, this.name, this.quantity)
    : text = TextEditingController(text: stockQuantity(quantity));
  final int id;
  final String name;
  double? quantity;
  final TextEditingController text;

  void set(double value) {
    quantity = value;
    text.text = stockQuantity(value);
  }
}

/// The count being made. It is kept on the device after every change until it is approved, so
/// leaving the page or closing the app loses nothing.
class StockCountEditor extends StatefulWidget {
  const StockCountEditor({
    super.key,
    required this.branchId,
    required this.service,
  });
  final int branchId;
  final StockService service;

  @override
  State<StockCountEditor> createState() => _StockCountEditorState();
}

class _StockCountEditorState extends State<StockCountEditor> {
  final _notes = TextEditingController();

  /// The last counted product first.
  final _lines = <_Line>[];
  final _stock = <int, double>{};
  ProductCatalog? _products;
  Timer? _saveSoon;
  Future<void> _write = Future.value();
  bool _loading = true, _saving = false, _approved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    if (_saveSoon?.isActive ?? false) _keep();
    _saveSoon?.cancel();
    _notes.dispose();
    for (final line in _lines) {
      line.text.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final draft = _lines.isEmpty
          ? await widget.service.localDraft(widget.branchId)
          : null;
      if (!mounted) return;
      setState(() {
        for (final line in (draft?['lines'] as List? ?? const [])) {
          final row = line as Map;
          _lines.add(
            _Line(
              SaleData.id(row['id'])!,
              '${row['name']}',
              SaleData.number(row['quantity']) ?? 0,
            ),
          );
        }
        if (draft != null) _notes.text = '${draft['notes'] ?? ''}';
      });
      final data = await widget.service.products(widget.branchId);
      if (!mounted) return;
      final rows = [
        for (final row in (data['products'] as List).whereType<Map>())
          if (SaleData.id(row['id']) != null) row,
      ];
      setState(() {
        _stock.addAll({
          for (final row in rows)
            SaleData.id(row['id'])!:
                SaleData.number(row['stock_quantity']) ?? 0,
        });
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

  void _keep() {
    if (_approved) return;
    final lines = [
      for (final line in _lines)
        {'id': line.id, 'name': line.name, 'quantity': line.quantity},
    ];
    final notes = _notes.text;
    _write = _write
        .then(
          (_) => widget.service.saveLocalDraft(widget.branchId, lines, notes),
        )
        .catchError((Object error) {
          if (mounted) {
            setState(() => _error = 'تعذر حفظ الجرد على الجهاز: $error');
          }
        });
  }

  void _changed() {
    _saveSoon?.cancel();
    _saveSoon = Timer(const Duration(milliseconds: 400), _keep);
  }

  /// Every scan of a product counts one more of it; picked by name, it starts at zero.
  void _addProduct(Map product, {required bool scanned}) {
    final id = SaleData.id(product['id'])!;
    setState(() {
      final index = _lines.indexWhere((line) => line.id == id);
      final line = index < 0
          ? _Line(id, '${product['name']}', 0)
          : _lines.removeAt(index);
      if (scanned) line.set((line.quantity ?? 0) + 1);
      _lines.insert(0, line);
      _error = null;
    });
    _changed();
  }

  Future<void> _approve() async {
    if (_saving) return;
    if (_lines.any((line) => line.quantity == null)) {
      setState(() => _error = 'أدخل كمية صحيحة لكل الأصناف.');
      return;
    }
    setState(() => _saving = true);
    var message = keptOnDevice;
    final done = await showRecordForm(
      context,
      title:
          'اعتماد جرد ${_lines.length} صنف؟ يصبح مخزونها كما عُدّ، ولا يتغير مخزون بقية الأصناف.',
      saveLabel: 'اعتماد',
      fields: const [],
      save: (_) async {
        final sent = await widget.service.approveCount(widget.branchId, {
          for (final line in _lines) line.id: line.quantity!,
        }, notes: _notes.text);
        // From here the count is saved: nothing may offer to approve it again.
        _saveSoon?.cancel();
        _approved = true;
        if (sent != null) message = 'اعتُمد الجرد وعُدّل المخزون.';
        await _write;
        try {
          await widget.service.saveLocalDraft(widget.branchId, const [], '');
        } catch (_) {
          message = '$message تعذر حذف مسودته من الجهاز؛ لا تعتمدها مرة أخرى.';
        }
      },
    );
    if (!mounted) return;
    if (done) {
      Navigator.pop(context, message);
    } else {
      setState(() => _saving = false);
    }
  }

  Widget _lineCard(_Line line) {
    final stock = _stock[line.id];
    final quantity = line.quantity;
    final difference = stock == null || quantity == null
        ? null
        : double.parse((quantity - stock).toStringAsFixed(3));
    return Card(
      key: ValueKey('count-line-${line.id}'),
      child: ListTile(
        title: Text(line.name),
        subtitle: Text(
          [
            if (stock != null) 'النظام ${stockQuantity(stock)}',
            if (difference != null)
              difference == 0
                  ? 'مطابق'
                  : 'الفرق ${difference > 0 ? '+' : ''}${stockQuantity(difference)}',
          ].join(' · '),
          style: TextStyle(
            color: difference == null || difference == 0
                ? null
                : Theme.of(context).colorScheme.error,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 84,
              child: TextField(
                key: ValueKey('count-quantity-${line.id}'),
                controller: line.text,
                enabled: !_saving,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'المعدود'),
                onChanged: (text) {
                  final number = SaleData.number(text);
                  setState(
                    () => line.quantity = number == null || number < 0
                        ? null
                        : number,
                  );
                  _changed();
                },
              ),
            ),
            IconButton(
              tooltip: 'إزالة من الجرد',
              onPressed: _saving
                  ? null
                  : () {
                      setState(() => _lines.remove(line));
                      line.text.dispose();
                      _changed();
                    },
              icon: const Icon(Icons.delete_outline),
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
            key: const Key('count-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (!_loading && _products == null)
        OutlinedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
      ProductPicker(
        products: _products,
        enabled: !_saving,
        onPicked: _addProduct,
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _notes,
        enabled: !_saving,
        decoration: const InputDecoration(labelText: 'ملاحظات'),
        onChanged: (_) => _changed(),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          _lines.isEmpty
              ? 'أضف الأصناف التي تعدّها؛ كل مسحة باركود تزيد واحداً.'
              : 'الأصناف المعدودة: ${_lines.length} (محفوظة على الجهاز حتى الاعتماد)',
        ),
      ),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('جرد جديد')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              key: const Key('count-approve'),
              onPressed: _saving || _lines.isEmpty ? null : _approve,
              child: const Text('اعتماد الجرد'),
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
    );
  }
}
