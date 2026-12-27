import 'dart:async';

import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/accounts_service.dart';
import '../services/customer_service.dart';
import '../services/stock_service.dart';
import '../widgets/customer_picker.dart';
import '../widgets/product_picker.dart';
import '../widgets/record_filters.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

const _methods = {
  'cash': 'نقداً',
  'card': 'بطاقة',
  'bank_transfer': 'تحويل بنكي',
  'cheque': 'شيك',
};

String _money(Object? value) =>
    (SaleData.number(value) ?? 0).toStringAsFixed(2);

/// «مردود المشتريات»: goods sent back to a supplier. New returns also work without internet;
/// changing or deleting a saved one needs the server.
class PurchaseReturnsScreen extends StatefulWidget {
  const PurchaseReturnsScreen({
    super.key,
    required this.user,
    this.service = const AccountsService(),
    this.stock = const StockService(),
    this.parties,
  });
  final Map<String, dynamic> user;
  final AccountsService service;
  final StockService stock;

  /// Replaces reading the customers and suppliers (tests).
  final Future<List<dynamic>> Function()? parties;

  @override
  State<PurchaseReturnsScreen> createState() => _PurchaseReturnsScreenState();
}

class _PurchaseReturnsScreenState extends State<PurchaseReturnsScreen> {
  final _list = GlobalKey<RecordListState>();
  Map<String, String> _filters = const {};

  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _open([Map<String, dynamic>? saved]) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PurchaseReturnEditor(
          branchId: _branch,
          service: widget.service,
          stock: widget.stock,
          parties: widget.parties ?? CustomerService().fetchWholesaleParties,
          saved: saved,
        ),
      ),
    );
    if (message != null && mounted) _done(message);
  }

  Future<void> _delete(Map<String, dynamic> saved) async {
    final deleted = await showRecordForm(
      context,
      title:
          'حذف المردود ${saved['reference_number'] ?? ''} وعكس أثره على المخزون والرصيد؟',
      saveLabel: 'حذف',
      fields: const [],
      save: (_) => widget.service.deletePurchaseReturn(
        _branch,
        SaleData.id(saved['id'])!,
      ),
    );
    if (deleted && mounted) {
      _done('حُذف المردود وعُكس أثره على المخزون والرصيد.');
    }
  }

  Widget _card(Map<String, dynamic> saved) {
    final items = (saved['items'] as List? ?? const []).whereType<Map>();
    final known = SaleData.id(saved['id']) != null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(
          '${saved['party_name'] ?? 'حساب غير محدد'}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            if (known) '${saved['reference_number'] ?? ''}',
            '${saved['date'] ?? ''}',
            '${items.length} صنف',
            if (!known) 'بانتظار الإرسال',
          ].join(' · '),
        ),
        trailing: Text(
          _money(saved['total']),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        children: [
          for (final item in items)
            ListTile(
              dense: true,
              title: Text('${item['name'] ?? 'صنف ${item['product_id']}'}'),
              subtitle: Text(
                [
                  '${stockQuantity(item['quantity'])} × ${_money(item['price'])}',
                  if ((SaleData.number(item['bonus']) ?? 0) > 0)
                    'بونص ${stockQuantity(item['bonus'])}',
                ].join(' · '),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if ((SaleData.number(saved['paid']) ?? 0) > 0)
                  Text(
                    'المقبوض ${_money(saved['paid'])} ${_methods[saved['payment_method']] ?? ''}',
                  ),
                if ('${saved['notes'] ?? ''}'.isNotEmpty)
                  Text('${saved['notes']}'),
                if (known && saved['can_change'] == true)
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _open(saved),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('تعديل'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _delete(saved),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('حذف'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مردود المشتريات'),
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
        label: const Text('مردود جديد'),
      ),
      body: RecordList(
        key: _list,
        query: _filters,
        load: (page) =>
            widget.service.purchaseReturns(_branch, page, filters: _filters),
        listKey: 'returns',
        empty: 'لا توجد مردودات مطابقة.',
        header: RecordFilters(
          filters: _filters,
          onChanged: (filters) => setState(() => _filters = filters),
          searchLabel: 'رقم المردود أو المورد، ثم Enter',
          choiceKey: 'payment_method',
          choiceLabel: 'طريقة الدفع',
          choices: _methods,
        ),
        itemBuilder: (_, saved) => _card(saved),
      ),
    ),
  );
}

class _Line {
  _Line(this.id, this.name, Object? quantity, Object? bonus, Object? price)
    : quantity = TextEditingController(text: stockQuantity(quantity)),
      bonus = TextEditingController(text: stockQuantity(bonus)),
      price = TextEditingController(text: _money(price));
  final int id;
  final String name;
  final TextEditingController quantity, bonus, price;

  /// Rounded to two decimals, as the server saves them.
  static double? _value(TextEditingController text) {
    final number = text.text.trim().isEmpty ? 0.0 : SaleData.number(text.text);
    return number == null || number < 0
        ? null
        : double.parse(number.toStringAsFixed(2));
  }

  double? get count {
    final number = _value(quantity);
    return number == 0 ? null : number;
  }

  double? get free => _value(bonus);
  double? get cost => _value(price);
  double get leaving => (count ?? 0) + (free ?? 0);
  double get total =>
      double.parse(((count ?? 0) * (cost ?? 0)).toStringAsFixed(2));

  void dispose() {
    quantity.dispose();
    bonus.dispose();
    price.dispose();
  }
}

/// A new purchase return, or changing a saved one.
class PurchaseReturnEditor extends StatefulWidget {
  const PurchaseReturnEditor({
    super.key,
    required this.branchId,
    required this.service,
    required this.stock,
    required this.parties,
    this.saved,
  });
  final int branchId;
  final AccountsService service;
  final StockService stock;
  final Future<List<dynamic>> Function() parties;
  final Map<String, dynamic>? saved;

  @override
  State<PurchaseReturnEditor> createState() => _PurchaseReturnEditorState();
}

class _PurchaseReturnEditorState extends State<PurchaseReturnEditor> {
  late final int? _id = SaleData.id(widget.saved?['id']);
  late int? _party = SaleData.id(widget.saved?['party_id']);
  late DateTime _date =
      DateTime.tryParse('${widget.saved?['date'] ?? ''}') ?? DateTime.now();
  late bool _percent = widget.saved?['discount_type'] == 'percentage';
  late String _method = '${widget.saved?['payment_method'] ?? 'cash'}';
  late final _discount = _text(widget.saved?['discount_rate']);
  late final _tax = _text(widget.saved?['tax_percent']);
  late final _paid = _text(widget.saved?['paid']);
  late final _notes = TextEditingController(
    text: '${widget.saved?['notes'] ?? ''}',
  );
  late final List<_Line> _lines = [
    for (final item
        in (widget.saved?['items'] as List? ?? const []).whereType<Map>())
      _Line(
        SaleData.id(item['product_id'])!,
        '${item['name'] ?? 'صنف ${item['product_id']}'}',
        item['quantity'],
        item['bonus'],
        item['price'],
      ),
  ];

  List<dynamic> _parties = const [];
  ProductCatalog? _products;

  /// The branch's stock, with what the edited return took from it.
  final _available = <int, double>{};
  Map<String, dynamic>? _limits;
  bool _loading = true, _saving = false, _changed = false;
  String? _error;

  static TextEditingController _text(Object? value) {
    final number = SaleData.number(value) ?? 0;
    return TextEditingController(text: number == 0 ? '' : _trim(number));
  }

  static String _trim(double number) => number == number.roundToDouble()
      ? '${number.toInt()}'
      : number.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final text in [_discount, _tax, _paid, _notes]) {
      text.dispose();
    }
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
      final (data, parties) = await (
        widget.stock.products(widget.branchId),
        widget.parties(),
      ).wait;
      if (!mounted) return;
      final rows = [
        for (final row in (data['products'] as List).whereType<Map>())
          if (SaleData.id(row['id']) != null) row,
      ];
      setState(() {
        _available
          ..clear()
          ..addAll({
            for (final row in rows)
              SaleData.id(row['id'])!:
                  SaleData.number(row['stock_quantity']) ?? 0,
          });
        for (final item
            in (widget.saved?['items'] as List? ?? const []).whereType<Map>()) {
          final id = SaleData.id(item['product_id'])!;
          _available[id] =
              (_available[id] ?? 0) +
              (SaleData.number(item['quantity']) ?? 0) +
              (SaleData.number(item['bonus']) ?? 0);
        }
        _products = ProductCatalog([
          {'products': rows},
        ]);
        int rank(dynamic party) => (party as Map)['type'] == 'customer' ? 1 : 0;
        _parties = [...parties]..sort((a, b) => rank(a).compareTo(rank(b)));
      });
      await _loadLimits();
    } on ParallelWaitError catch (error) {
      final errors = error.errors as (AsyncError?, AsyncError?);
      if (mounted) {
        setState(() => _error = '${(errors.$1 ?? errors.$2)?.error}');
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// What the chosen account may take back, and its last prices.
  Future<void> _loadLimits() async {
    final party = _party;
    if (party == null) return;
    try {
      final limits = await widget.service.returnable(
        widget.branchId,
        party,
        except: _id,
      );
      if (mounted && _party == party) setState(() => _limits = limits);
    } catch (error) {
      if (mounted && _party == party) setState(() => _error = '$error');
    }
  }

  /// Another account has other limits and prices, so the lines start again, as on the web.
  void _pickParty(int? party) {
    if (party == null || party == _party) return;
    setState(() {
      _party = party;
      _limits = null;
      _error = null;
      for (final line in _lines) {
        line.dispose();
      }
      _lines.clear();
    });
    unawaited(_loadLimits());
  }

  void _add(Map product, {required bool scanned}) {
    final id = SaleData.id(product['id'])!;
    final index = _lines.indexWhere((line) => line.id == id);
    setState(() {
      _changed = true;
      _error = null;
      if (index < 0) {
        _lines.insert(
          0,
          _Line(
            id,
            '${product['name']}',
            1,
            0,
            (_limits?['costs'] as Map?)?[id] ?? product['cost_price'],
          ),
        );
        return;
      }
      final line = _lines.removeAt(index);
      if (scanned) line.quantity.text = stockQuantity((line.count ?? 0) + 1);
      _lines.insert(0, line);
    });
  }

  static double _number(TextEditingController text) =>
      SaleData.number(text.text) ?? 0;

  static double _round(double value) => double.parse(value.toStringAsFixed(2));

  double get _subtotal =>
      _round(_lines.fold(0, (sum, line) => sum + line.total));
  double get _discountAmount => _round(
    _percent ? _subtotal * _number(_discount) / 100 : _number(_discount),
  );
  double get _total => _round(_subtotal - _discountAmount);

  String? _problem() {
    if (_party == null) return 'اختر المورد.';
    if (_lines.any(
      (line) => line.count == null || line.free == null || line.cost == null,
    )) {
      return 'أدخل كمية أكبر من صفر وسعراً وبونصاً صحيحين لكل صنف.';
    }
    for (final text in [_discount, _tax, _paid]) {
      if (text.text.trim().isNotEmpty &&
          (SaleData.number(text.text) ?? -1) < 0) {
        return 'أدخل أرقاماً صحيحة في الخصم والضريبة والمقبوض.';
      }
    }
    if (_total < 0 || _number(_paid) > _total) {
      return 'المقبوض أو الخصم أكبر من قيمة المردود.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_problem() case final problem?) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final items = [
      for (final line in _lines)
        {
          'product_id': line.id,
          'quantity': line.count,
          'bonus': line.free,
          'price': line.cost,
        },
    ];
    final values = {
      'branch_id': widget.branchId,
      'party_id': _party,
      'date': StockService.day(_date),
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      'items': items,
      'discount_type': _percent ? 'percentage' : 'fixed',
      'discount_rate': _number(_discount),
      'tax_percent': _number(_tax),
      'paid': _round(_number(_paid)),
      'payment_method': _method,
    };
    try {
      var message = 'حُفظ المردود وعُدّل المخزون والرصيد.';
      if (_id case final id?) {
        await widget.service.updatePurchaseReturn(id, values);
      } else {
        final party = _parties.whereType<Map>().firstWhere(
          (row) => SaleData.id(row['id']) == _party,
          orElse: () => const {},
        );
        final sent = await widget.service.addPurchaseReturn(
          values,
          shown: {
            'party_name': party['name'],
            'total': _total,
            'items': [
              for (final (index, line) in _lines.indexed)
                {...items[index], 'name': line.name},
            ],
          },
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

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _changed = true;
      });
    }
  }

  /// Leaving with unsaved lines asks first.
  Future<void> _leave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الخروج دون حفظ المردود؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('متابعة المردود'),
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

  Widget _field(String key, String label, TextEditingController controller) =>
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

  /// Why the server would refuse this line, as far as this device knows.
  String? _warning(_Line line) {
    final stock = _available[line.id];
    if (stock != null && line.leaving > stock + .0005) {
      return 'المتوفر في الفرع ${stockQuantity(stock)}؛ يرفض الخادم إرجاع أكثر منه.';
    }
    final limits = _limits;
    if (limits == null || limits['unlimited'] == true) return null;
    final left = (limits['remaining'] as Map)[line.id] as double? ?? 0;
    return line.leaving > left + .0005
        ? 'المتبقي من مشتريات هذا الحساب ${stockQuantity(left < 0 ? 0 : left)}؛ يرفض الخادم إرجاع أكثر منه.'
        : null;
  }

  Widget _lineCard(_Line line) {
    final warning = _warning(line);
    return Card(
      key: ValueKey('return-line-${line.id}'),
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
                Text(_money(line.total)),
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
            if (warning != null)
              Text(
                warning,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                _field('return-quantity-${line.id}', 'الكمية', line.quantity),
                const SizedBox(width: 8),
                _field('return-bonus-${line.id}', 'بونص', line.bonus),
                const SizedBox(width: 8),
                _field('return-price-${line.id}', 'السعر', line.price),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _top() => [
    if (_loading) const LinearProgressIndicator(),
    if (!_loading && _products == null)
      OutlinedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
    IgnorePointer(
      ignoring: _saving || _products == null,
      child: CustomerPicker(
        key: const Key('return-party'),
        customers: _parties,
        value: _party,
        placeholder: 'اختر المورد',
        label: 'المورد',
        onChanged: _pickParty,
      ),
    ),
    const SizedBox(height: 8),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: OutlinedButton.icon(
        onPressed: _saving ? null : _pickDate,
        icon: const Icon(Icons.event, size: 18),
        label: Text(StockService.day(_date)),
      ),
    ),
    const SizedBox(height: 8),
    ProductPicker(
      products: _products,
      enabled: !_saving && _party != null,
      onPicked: _add,
    ),
    if (_party != null && _limits == null && !_loading)
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text(
          'ما اشتُري من هذا الحساب غير معروف على الجهاز الآن؛ يتحقق الخادم من الكميات عند الإرسال.',
          style: TextStyle(fontSize: 12),
        ),
      ),
    const SizedBox(height: 12),
  ];

  List<Widget> _bottom() => [
    const SizedBox(height: 12),
    Row(
      children: [
        _field('return-discount', 'الخصم', _discount),
        const SizedBox(width: 8),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('₪')),
            ButtonSegment(value: true, label: Text('%')),
          ],
          selected: {_percent},
          onSelectionChanged: _saving
              ? null
              : (picked) => setState(() {
                  _percent = picked.single;
                  _changed = true;
                }),
        ),
        if (_limits?['show_tax'] == true) ...[
          const SizedBox(width: 8),
          _field('return-tax', 'ضريبة مشمولة %', _tax),
        ],
      ],
    ),
    const SizedBox(height: 8),
    Row(
      children: [
        _field('return-paid', 'المقبوض من المورد', _paid),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _methods.containsKey(_method) ? _method : 'cash',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'طريقة الدفع'),
            items: [
              for (final method in _methods.entries)
                DropdownMenuItem(value: method.key, child: Text(method.value)),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _method = value!;
                    _changed = true;
                  }),
          ),
        ),
      ],
    ),
    const SizedBox(height: 8),
    TextField(
      controller: _notes,
      enabled: !_saving,
      decoration: const InputDecoration(labelText: 'ملاحظات'),
      onChanged: (_) => _changed = true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final top = _top(), bottom = _bottom();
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
                  ? 'مردود مشتريات جديد'
                  : 'تعديل المردود ${widget.saved?['reference_number'] ?? ''}',
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Beside the button, so it is seen wherever the page is scrolled.
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        key: const Key('return-error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  FilledButton(
                    key: const Key('return-save'),
                    onPressed: _saving || _lines.isEmpty ? null : _save,
                    child: Text(
                      _saving
                          ? 'جارٍ الحفظ…'
                          : 'حفظ المردود · ${_total.toStringAsFixed(2)}',
                    ),
                  ),
                ],
              ),
            ),
          ),
          body: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: top.length + _lines.length + bottom.length,
            itemBuilder: (_, index) {
              if (index < top.length) return top[index];
              final line = index - top.length;
              return line < _lines.length
                  ? _lineCard(_lines[line])
                  : bottom[line - _lines.length];
            },
          ),
        ),
      ),
    );
  }
}
