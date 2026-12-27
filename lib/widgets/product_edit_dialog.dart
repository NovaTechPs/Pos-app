import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/sale_data.dart';
import '../services/product_maintenance_service.dart';

/// The web «تعديل المنتج» window. Returns the saved product, or null when closed.
/// Only the branches this user may price are editable; the server keeps the rest as they are.
Future<Map<String, dynamic>?> showProductEditDialog(
  BuildContext context, {
  required int productId,
  required int branchId,
  ProductMaintenanceService? service,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  barrierDismissible: false,
  builder: (_) => ProductEditDialog(
    productId: productId,
    branchId: branchId,
    service: service ?? const ProductMaintenanceService(),
  ),
);

class ProductEditDialog extends StatefulWidget {
  const ProductEditDialog({
    super.key,
    required this.productId,
    required this.branchId,
    required this.service,
  });

  final int productId, branchId;
  final ProductMaintenanceService service;

  @override
  State<ProductEditDialog> createState() => _ProductEditDialogState();
}

class _BranchPrice {
  _BranchPrice(Map branch)
    : id = SaleData.id(branch['id'])!,
      name = '${branch['name'] ?? 'فرع'}',
      current = branch['current'] == true,
      editable = branch['editable'] == true,
      retail = TextEditingController(text: _price(branch['retail_price'])),
      wholesale = TextEditingController(
        text: _price(branch['wholesale_price']),
      ),
      minWholesale = TextEditingController(
        text: '${SaleData.id(branch['min_wholesale_quantity']) ?? 1}',
      );

  final int id;
  final String name;
  final bool current, editable;
  final TextEditingController retail, wholesale, minWholesale;

  void dispose() {
    retail.dispose();
    wholesale.dispose();
    minWholesale.dispose();
  }
}

String _price(Object? value) {
  final number = SaleData.number(value);
  return number == null ? '' : number.toStringAsFixed(2);
}

String _quantity(Object? value) {
  final number = SaleData.number(value) ?? 0;
  return number == number.roundToDouble()
      ? number.toInt().toString()
      : number.toString();
}

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')} ${value.hour.toString().padLeft(2, '0')}:'
    '${value.minute.toString().padLeft(2, '0')}';

DateTime? _parseDate(String text) =>
    DateTime.tryParse(text.trim().replaceFirst(' ', 'T'));

class _ProductEditDialogState extends State<ProductEditDialog> {
  static const _slate900 = Color(0xFF0F172A);
  static const _slate500 = Color(0xFF64748B);
  static const _slate200 = Color(0xFFE2E8F0);
  static const _slate50 = Color(0xFFF8FAFC);
  static const _blue600 = Color(0xFF2563EB);
  static const _amber50 = Color(0xFFFFFBEB);
  static const _amber200 = Color(0xFFFDE68A);
  static const _red600 = Color(0xFFDC2626);

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _cost = TextEditingController();
  final _stock = TextEditingController();
  final _alert = TextEditingController();
  final _offerQuantity = TextEditingController();
  final _offerPrice = TextEditingController();
  final _offerStart = TextEditingController();
  final _offerEnd = TextEditingController();
  final List<TextEditingController> _barcodes = [];
  final List<_BranchPrice> _branches = [];

  /// What the form held when it opened: only what changed since is kept without internet.
  Map<String, dynamic> _opened = const {};
  bool _loading = true, _saving = false;
  String? _loadError, _saveError;
  int? _categoryId, _webCategoryId;
  bool _showInWebsite = true, _canAdjustStock = false, _offerHasEnd = false;
  List<Map> _categories = const [],
      _webCategories = const [],
      _offers = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _cost,
      _stock,
      _alert,
      _offerQuantity,
      _offerPrice,
      _offerStart,
      _offerEnd,
      ..._barcodes,
    ]) {
      controller.dispose();
    }
    for (final branch in _branches) {
      branch.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final data = await widget.service.loadEdit(
        widget.productId,
        widget.branchId,
      );
      if (!mounted) return;
      final product = Map<String, dynamic>.from(data['product'] as Map);
      final now = DateTime.now();
      setState(() {
        _name.text = '${product['name'] ?? ''}';
        _cost.text = _price(product['cost_price']);
        _categoryId = SaleData.id(product['category_id']);
        _webCategoryId = SaleData.id(product['web_category_id']);
        _showInWebsite = product['show_in_website'] != false;
        for (final branch in _branches) {
          branch.dispose();
        }
        _branches
          ..clear()
          ..addAll(
            (data['branches'] as List).whereType<Map>().map(_BranchPrice.new),
          );
        _stock.text = _quantity(data['stock_quantity']);
        _alert.text = _quantity(data['alert_quantity'] ?? 5);
        _canAdjustStock = data['can_adjust_stock'] == true;
        for (final controller in _barcodes) {
          controller.dispose();
        }
        _barcodes
          ..clear()
          ..addAll([
            for (final barcode in (product['barcodes'] as List? ?? const []))
              TextEditingController(text: '$barcode'),
          ]);
        if (_barcodes.isEmpty) _barcodes.add(TextEditingController());
        _categories = (data['categories'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        _webCategories = (data['web_categories'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        _offers = (data['offers'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        _offerStart.text = _date(now);
        _offerEnd.text = _date(now.add(const Duration(days: 7)));
        _opened = _payload();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '$error';
      });
    }
  }

  _BranchPrice? get _current =>
      _branches.where((branch) => branch.current).firstOrNull;

  bool get _hasOffer =>
      _offerQuantity.text.trim().isNotEmpty ||
      _offerPrice.text.trim().isNotEmpty;

  Map<String, dynamic> _payload() {
    final start = _parseDate(_offerStart.text);
    final end = _offerHasEnd ? _parseDate(_offerEnd.text) : null;
    return {
        'branch_id': widget.branchId,
        'name': _name.text.trim(),
        'category_id': _categoryId,
        'web_category_id': _webCategoryId,
        'cost_price': SaleData.number(_cost.text),
        'show_in_website': _showInWebsite,
        'barcodes': [
          for (final controller in _barcodes)
            if (controller.text.trim().isNotEmpty) controller.text.trim(),
        ],
        'branch_prices': {
          for (final branch in _branches)
            '${branch.id}': branch.current
                ? {
                    'retail_price': SaleData.number(branch.retail.text),
                    'wholesale_price': SaleData.number(branch.wholesale.text),
                    'min_wholesale_quantity':
                        SaleData.id(branch.minWholesale.text.trim()) ?? 1,
                  }
                : {'retail_price': SaleData.number(branch.retail.text)},
        },
        'stock_quantity': SaleData.number(_stock.text),
        'alert_quantity': SaleData.number(_alert.text),
        if (_hasOffer)
          'offer': {
            'quantity': SaleData.number(_offerQuantity.text),
            'price': SaleData.number(_offerPrice.text),
            if (start != null) 'start_at': '${_date(start)}:00',
            if (end != null) 'end_at': '${_date(end)}:00',
          },
    };
  }

  /// The fields that differ from the opened form; a branch's prices one by one.
  Map<String, dynamic> _changes(Map<String, dynamic> payload) {
    bool same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);
    final changes = {
      for (final entry in payload.entries)
        if (entry.key != 'branch_prices' &&
            !same(entry.value, _opened[entry.key]))
          entry.key: entry.value,
    };
    final prices = <String, dynamic>{};
    for (final branch in (payload['branch_prices'] as Map).entries) {
      final before = (_opened['branch_prices'] as Map?)?[branch.key] as Map?;
      final changed = {
        for (final price in (branch.value as Map).entries)
          if (!same(price.value, before?[price.key])) '${price.key}': price.value,
      };
      if (changed.isNotEmpty) prices['${branch.key}'] = changed;
    }
    if (prices.isNotEmpty) changes['branch_prices'] = prices;
    return changes;
  }

  Future<void> _save() async {
    if (_saving || _loading || _loadError != null) return;
    if (!_form.currentState!.validate()) return;
    final current = _current;
    if (current == null) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final payload = _payload();
    try {
      final product = await widget.service.update(
        widget.productId,
        payload,
        changes: _changes(payload),
      );
      if (mounted) Navigator.pop(context, product);
    } catch (error) {
      if (mounted) setState(() => _saveError = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _amount(String? text, {bool required = true, bool positive = false}) {
    if (!required && (text ?? '').trim().isEmpty) return null;
    final value = SaleData.number(text);
    if (value == null || value < 0 || value > 999999999) {
      return 'أدخل قيمة صحيحة غير سالبة';
    }
    if (positive && value <= 0) return 'أدخل قيمة أكبر من صفر';
    return null;
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    Key? key,
    bool enabled = true,
    bool required = true,
    bool positive = false,
    bool integer = false,
  }) => TextFormField(
    key: key,
    controller: controller,
    enabled: enabled && !_saving,
    textAlign: TextAlign.right,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: _decoration(label),
    validator: (text) {
      final error = _amount(text, required: required, positive: positive);
      if (error != null || !integer) return error;
      final value = SaleData.id((text ?? '').trim());
      return value == null || value < 1 ? 'أدخل عدداً صحيحاً من 1' : null;
    },
  );

  // A Material (not a coloured box) so the checkbox and switch rows can paint their ink.
  Widget _section(String title, List<Widget> children, {Color? color}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: color ?? Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: color == null ? _slate200 : _amber200),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: _slate900,
                  ),
                ),
                const SizedBox(height: 10),
                ...children,
              ],
            ),
          ),
        ),
      );

  Widget _pair(Widget first, Widget second) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 10),
        Expanded(child: second),
      ],
    ),
  );

  Widget _dropdown(
    String label,
    int? value,
    List<Map> items,
    ValueChanged<int?> onChanged, {
    Key? key,
  }) => DropdownButtonFormField<int?>(
    key: key,
    initialValue: items.any((item) => SaleData.id(item['id']) == value)
        ? value
        : null,
    isExpanded: true,
    decoration: _decoration(label),
    items: [
      const DropdownMenuItem<int?>(value: null, child: Text('بدون تصنيف')),
      for (final item in items)
        DropdownMenuItem<int?>(
          value: SaleData.id(item['id']),
          child: Text('${item['name']}', overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _saving ? null : onChanged,
  );

  List<Widget> _mainColumn() {
    final current = _current;
    return [
      _section('بيانات المنتج', [
        TextFormField(
          key: const Key('product-edit-name'),
          controller: _name,
          enabled: !_saving,
          decoration: _decoration('اسم المنتج'),
          validator: (text) =>
              (text ?? '').trim().isEmpty ? 'أدخل اسم المنتج' : null,
        ),
        const SizedBox(height: 10),
        _dropdown(
          'التصنيف',
          _categoryId,
          _categories,
          (value) => setState(() => _categoryId = value),
          key: const Key('product-edit-category'),
        ),
      ]),
      _section('الأسعار', [
        const Text(
          'تعديل أسعار الفروع المسموح لك بها؛ باقي الفروع تبقى كما هي.',
          style: TextStyle(fontSize: 12, color: _blue600),
        ),
        const SizedBox(height: 10),
        if (current != null) ...[
          _pair(
            _field('سعر التكلفة', _cost, key: const Key('product-edit-cost')),
            _field(
              'سعر التجزئة · ${current.name}',
              current.retail,
              key: const Key('product-edit-retail-current'),
              enabled: current.editable,
            ),
          ),
          _pair(
            _field(
              'سعر الجملة',
              current.wholesale,
              enabled: current.editable,
              required: false,
            ),
            _field(
              'أقل كمية للجملة',
              current.minWholesale,
              enabled: current.editable,
              integer: true,
            ),
          ),
          if (!current.editable)
            const Text(
              'لا تملك صلاحية تعديل أسعار هذا الفرع؛ تبقى أسعاره كما هي.',
              style: TextStyle(fontSize: 12, color: _slate500),
            ),
        ],
        for (final branch in _branches.where((branch) => !branch.current))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    branch.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _field(
                    'سعر التجزئة · ${branch.name}',
                    branch.retail,
                    key: Key('product-edit-retail-${branch.id}'),
                    enabled: branch.editable,
                    required: false,
                  ),
                ),
              ],
            ),
          ),
      ]),
      _section('المخزون', [
        _pair(
          _field(
            'كمية الفرع الحالي',
            _stock,
            key: const Key('product-edit-stock'),
            enabled: _canAdjustStock,
          ),
          _field('حد تنبيه النفاد', _alert),
        ),
        Text(
          _canAdjustStock
              ? 'تعديل الكمية يسجل حركة مخزون يدوية للفرع الحالي. حد التنبيه 0 يعني التنبيه عند النفاد فقط.'
              : 'لا تملك صلاحية تعديل كمية المخزون.',
          style: const TextStyle(fontSize: 12, color: _slate500),
        ),
      ]),
      _section('الباركود', [
        for (final (index, controller) in _barcodes.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: Key('product-edit-barcode-$index'),
                    controller: controller,
                    enabled: !_saving,
                    textDirection: TextDirection.ltr,
                    decoration: _decoration('الباركود'),
                  ),
                ),
                IconButton(
                  tooltip: 'حذف الباركود',
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          final removed = _barcodes.removeAt(index);
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => removed.dispose(),
                          );
                          if (_barcodes.isEmpty) {
                            _barcodes.add(TextEditingController());
                          }
                        }),
                  icon: const Icon(Icons.close, color: _red600),
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('product-edit-add-barcode'),
            onPressed: _saving
                ? null
                : () => setState(() => _barcodes.add(TextEditingController())),
            icon: const Icon(Icons.add),
            label: const Text('إضافة باركود'),
          ),
        ),
      ]),
    ];
  }

  List<Widget> _sideColumn() {
    final canOffer = _current?.editable == true;
    return [
      _section('إضافة عرض جديد لهذا الصنف', color: _amber50, [
        const Text(
          'اترك الحقول فارغة إذا لا تريد عرضاً.',
          style: TextStyle(fontSize: 12, color: _slate500),
        ),
        for (final offer in _offers)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${_quantity(offer['offer_quantity'])} بـ ${_price(offer['offer_price'])}'
              ' · ${offer['end_at'] == null ? 'بدون نهاية' : 'حتى ${_shortDate(offer['end_at'])}'}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        const SizedBox(height: 10),
        _pair(
          _field(
            'كمية العرض',
            _offerQuantity,
            key: const Key('product-edit-offer-quantity'),
            enabled: canOffer,
            required: false,
            positive: true,
          ),
          _field(
            'سعر العرض الإجمالي',
            _offerPrice,
            key: const Key('product-edit-offer-price'),
            enabled: canOffer,
            required: false,
          ),
        ),
        TextFormField(
          controller: _offerStart,
          enabled: canOffer && !_saving,
          textDirection: TextDirection.ltr,
          decoration: _decoration('بداية العرض', hint: 'yyyy-mm-dd hh:mm'),
          validator: (text) => _hasOffer && _parseDate(text ?? '') == null
              ? 'اكتب التاريخ مثل ${_date(DateTime.now())}'
              : null,
        ),
        CheckboxListTile(
          value: _offerHasEnd,
          onChanged: canOffer && !_saving
              ? (value) => setState(() => _offerHasEnd = value == true)
              : null,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('تحديد نهاية للعرض'),
        ),
        if (_offerHasEnd)
          TextFormField(
            controller: _offerEnd,
            enabled: canOffer && !_saving,
            textDirection: TextDirection.ltr,
            decoration: _decoration('نهاية العرض', hint: 'yyyy-mm-dd hh:mm'),
            validator: (text) {
              if (!_hasOffer) return null;
              final end = _parseDate(text ?? '');
              final start = _parseDate(_offerStart.text);
              if (end == null) {
                return 'اكتب التاريخ مثل ${_date(DateTime.now())}';
              }
              return start != null && end.isBefore(start)
                  ? 'النهاية قبل البداية'
                  : null;
            },
          ),
        if (!canOffer)
          const Text(
            'إضافة العروض تحتاج صلاحية تعديل أسعار هذا الفرع.',
            style: TextStyle(fontSize: 12, color: _slate500),
          ),
      ]),
      _section('الظهور في الموقع الإلكتروني', [
        SwitchListTile(
          key: const Key('product-edit-website'),
          value: _showInWebsite,
          onChanged: _saving
              ? null
              : (value) => setState(() => _showInWebsite = value),
          contentPadding: EdgeInsets.zero,
          title: const Text('يظهر في الموقع'),
        ),
        _dropdown(
          'قسم الويب',
          _webCategoryId,
          _webCategories,
          (value) => setState(() => _webCategoryId = value),
        ),
      ]),
    ];
  }

  static String _shortDate(Object? value) {
    final date = DateTime.tryParse('$value')?.toLocal();
    return date == null ? '$value' : _date(date);
  }

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _loadError!,
              key: const Key('product-edit-load-error'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: _red600),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _load,
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      );
    }
    return Form(
      key: _form,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          final main = _mainColumn();
          final side = _sideColumn();
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: Column(children: main)),
                      const SizedBox(width: 14),
                      Expanded(flex: 2, child: Column(children: side)),
                    ],
                  )
                : Column(children: [...main, ...side]),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f3): _save,
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (!_saving) Navigator.pop(context);
      },
    },
    child: Focus(
      autofocus: true,
      child: Dialog(
        key: const Key('product-edit-dialog'),
        backgroundColor: _slate50,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 820),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 8),
                child: Row(
                  children: [
                    const Icon(Icons.edit_outlined, color: _blue600),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'تعديل المنتج',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: _slate900,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق',
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(child: _body()),
              const Divider(height: 1),
              if (_saveError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: Text(
                    _saveError!,
                    key: const Key('product-edit-save-error'),
                    style: const TextStyle(color: _red600),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'F3 للحفظ',
                        style: TextStyle(fontSize: 12, color: _slate500),
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('إلغاء'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('product-edit-save'),
                      onPressed: _saving || _loading || _loadError != null
                          ? null
                          : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('حفظ التعديلات'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
