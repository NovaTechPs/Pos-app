import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/product_maintenance_service.dart';

class MissingBarcodeDialog extends StatefulWidget {
  const MissingBarcodeDialog({
    super.key,
    required this.barcode,
    required this.branchId,
    required this.categories,
    required this.products,
  });
  final String barcode;
  final int branchId;
  final List<dynamic> categories, products;
  @override
  State<MissingBarcodeDialog> createState() => _MissingBarcodeDialogState();
}

class _MissingBarcodeDialogState extends State<MissingBarcodeDialog> {
  String _stage = 'choice';
  bool _busy = false;
  String? _error;
  String _query = '';
  int? _category;
  final _form = GlobalKey<FormState>();
  final _choiceFocus = FocusNode();
  final _name = TextEditingController();
  final _cost = TextEditingController(text: '0');
  final _retail = TextEditingController();
  final _wholesale = TextEditingController(text: '0');
  final _stock = TextEditingController(text: '0');
  late final _catalog = ProductCatalog([
    {'products': widget.products},
  ]);

  /// «نعم / لا / إلغاء»: the arrow keys move between them, as on the web.
  final _actions = List.generate(3, (_) => FocusNode());
  final _searchFocus = FocusNode();
  final _search = TextEditingController();

  /// One node per shown result, reused as the list changes (at most 40 results).
  final List<FocusNode> _resultNodes = [];
  FocusNode _resultNode(int index) {
    while (_resultNodes.length <= index) {
      _resultNodes.add(FocusNode());
    }
    return _resultNodes[index];
  }

  @override
  void dispose() {
    _choiceFocus.dispose();
    _searchFocus.dispose();
    _search.dispose();
    for (final node in [..._actions, ..._resultNodes]) {
      node.dispose();
    }
    for (final controller in [_name, _cost, _retail, _wholesale, _stock]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Arrow keys on the action row: ↓/← go to the next button, ↑/→ to the previous one; from the
  /// dialog itself (just opened by a scan) the first arrow lands on «نعم».
  KeyEventResult _actionKeys(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final forward =
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft;
    final backward =
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowRight;
    if (!forward && !backward) return KeyEventResult.ignored;
    final current = _actions.indexWhere((node) => node.hasPrimaryFocus);
    if (current < 0) {
      if (!_choiceFocus.hasPrimaryFocus) return KeyEventResult.ignored;
      _actions.first.requestFocus();
      return KeyEventResult.handled;
    }
    final next = (current + (forward ? 1 : -1)) % _actions.length;
    _actions[next < 0 ? next + _actions.length : next].requestFocus();
    return KeyEventResult.handled;
  }

  void _openAttach() {
    setState(() => _stage = 'attach');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  String _amountText(double? value) =>
      value == null ? '—' : value.toStringAsFixed(2);

  /// ↓ from the search goes to the first result; ↑/↓ move through the results and back.
  KeyEventResult _resultKeys(int index, int count, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      (index + 1 < count ? _resultNode(index + 1) : _searchFocus)
          .requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      (index > 0 ? _resultNode(index - 1) : _searchFocus).requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The web «اختر الصنف الموجود» box: a search and result cards with «ربط».
  Widget _attachPanel(List<dynamic> results) {
    const indigo = Color(0xFF4F46E5);
    const slate = Color(0xFF64748B);
    return Container(
      key: const Key('missing-barcode-attach'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        border: Border.all(color: const Color(0xFFE0E7FF)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'اختر الصنف الموجود',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0E7FF),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'ربط الباركود',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: indigo,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.arrowDown &&
                  results.isNotEmpty) {
                _resultNode(0).requestFocus();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              key: const Key('missing-barcode-search'),
              controller: _search,
              focusNode: _searchFocus,
              maxLength: 100,
              decoration: InputDecoration(
                hintText: 'اسم الصنف أو رقمه أو باركوده...',
                counterText: '',
                filled: true,
                fillColor: Colors.white,
                prefixIcon: const Icon(Icons.search, color: Color(0xFF818CF8)),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح بحث الأصناف',
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                          _searchFocus.requestFocus();
                        },
                        icon: const Icon(Icons.close, color: slate),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'اختر الصنف من النتائج لإضافة الباركود إليه.',
            style: TextStyle(fontSize: 12, color: slate),
          ),
          const SizedBox(height: 10),
          if (results.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFE2E8F0)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _query.trim().isEmpty
                    ? 'ابدأ بكتابة اسم الصنف أو رقمه للبحث.'
                    : 'لا توجد أصناف مطابقة. جرّب اسمًا أو رقمًا آخر.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF94A3B8)),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 230),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: results.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final product = results[index] as Map;
                  final productId = SaleData.id(product['id']);
                  final price = SaleData.retailPrice(
                    product,
                    SaleData.id(product['pricing_branch_id']) ??
                        widget.branchId,
                  );
                  final stock = SaleData.number(product['stock_quantity']);
                  return Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: (_, event) =>
                        _resultKeys(index, results.length, event),
                    child: Material(
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      child: InkWell(
                        key: ValueKey('missing-barcode-product-$productId'),
                        focusNode: _resultNode(index),
                        borderRadius: BorderRadius.circular(12),
                        hoverColor: const Color(0xFFEEF2FF),
                        focusColor: const Color(0xFFE0E7FF),
                        onTap: _busy || productId == null
                            ? null
                            : () => _save(productId: productId),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${product['name']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF1E293B),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 16,
                                      runSpacing: 2,
                                      children: [
                                        Text(
                                          'رقم الصنف: ${product['product_number'] ?? product['id']}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                        Text.rich(
                                          TextSpan(
                                            text: 'السعر: ',
                                            children: [
                                              TextSpan(
                                                text: _amountText(price),
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF047857),
                                                ),
                                              ),
                                            ],
                                          ),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                        Text.rich(
                                          TextSpan(
                                            text: 'الكمية المتبقية: ',
                                            children: [
                                              TextSpan(
                                                text: _amountText(stock),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color:
                                                      stock != null &&
                                                          stock <= 0
                                                      ? const Color(0xFFE11D48)
                                                      : const Color(0xFF334155),
                                                ),
                                              ),
                                            ],
                                          ),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'ربط',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: indigo,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _save({int? productId}) async {
    if (_busy || (productId == null && !_form.currentState!.validate())) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final product = await ProductMaintenanceService().save(
        productId == null ? 'pos/products' : 'pos/product-barcodes',
        {
          'branch_id': widget.branchId,
          'barcode': widget.barcode,
          'product_id': ?productId,
          if (productId == null) ...{
            'name': _name.text.trim(),
            'category_id': _category,
            'cost_price': SaleData.number(_cost.text),
            'retail_price': SaleData.number(_retail.text),
            'wholesale_price': SaleData.number(_wholesale.text),
            'stock_quantity': SaleData.number(_stock.text),
          },
        },
      );
      if (mounted) Navigator.pop(context, product);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _amount(String label, TextEditingController controller) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      validator: (value) {
        final number = SaleData.number(value);
        return number == null || number < 0 || number > 999999999
            ? 'أدخل قيمة صحيحة غير سالبة'
            : null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final results = _query.trim().isEmpty
        ? const <dynamic>[]
        : _catalog.search(_query, null).take(40).toList();
    return PopScope(
      canPop: !_busy,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_busy) Navigator.pop(context);
          },
        },
        child: Dialog(
          // White like the web window, without the theme's tint.
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFD9B45C)),
          ),
          child: Focus(
            focusNode: _choiceFocus,
            autofocus: true,
            skipTraversal: true,
            // A scanner's trailing Enter never picks an answer; the first arrow lands on «نعم».
            onKeyEvent: (node, event) =>
                _stage == 'choice' &&
                    _choiceFocus.hasPrimaryFocus &&
                    (event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.numpadEnter)
                ? KeyEventResult.handled
                : _stage != 'create'
                ? _actionKeys(node, event)
                : KeyEventResult.ignored,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820, maxHeight: 720),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '⚠ الباركود غير موجود',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SelectableText(
                      widget.barcode,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Flexible(
                      child: SingleChildScrollView(
                        child: _stage != 'create'
                            // As on the web, «لا» keeps the explanation and the
                            // buttons and opens the link box beneath them.
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final line in const [
                                    'رقم الباركود المدخل غير موجود في ملف الأصناف.',
                                    'اضغط نعم لإضافته لصنف جديد.',
                                    'اضغط لا لإضافة الباركود لصنف موجود مسبقاً.',
                                    'اضغط إلغاء لإنهاء العملية والرجوع لحقل الباركود في نقطة البيع.',
                                  ])
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Text(
                                        line,
                                        style: const TextStyle(
                                          color: Color(0xFF334155),
                                          height: 1.6,
                                        ),
                                      ),
                                    ),
                                  if (_stage == 'attach') ...[
                                    const SizedBox(height: 12),
                                    _attachPanel(results),
                                  ],
                                ],
                              )
                            : Form(
                                key: _form,
                                child: Column(
                                  children: [
                                    TextFormField(
                                      autofocus: true,
                                      controller: _name,
                                      decoration: const InputDecoration(
                                        labelText: 'اسم الصنف',
                                      ),
                                      validator: (value) =>
                                          value == null || value.trim().isEmpty
                                          ? 'أدخل اسم الصنف'
                                          : null,
                                    ),
                                    const SizedBox(height: 12),
                                    DropdownButtonFormField<int>(
                                      initialValue: _category,
                                      decoration: const InputDecoration(
                                        labelText: 'التصنيف',
                                      ),
                                      items: [
                                        const DropdownMenuItem<int>(
                                          value: null,
                                          child: Text('بدون تصنيف'),
                                        ),
                                        for (final category
                                            in widget.categories)
                                          if ((SaleData.id(category['id']) ??
                                                  0) >
                                              0)
                                            DropdownMenuItem(
                                              value: SaleData.id(
                                                category['id'],
                                              ),
                                              child: Text(
                                                '${category['name']}',
                                              ),
                                            ),
                                      ],
                                      onChanged: _busy
                                          ? null
                                          : (value) => setState(
                                              () => _category = value,
                                            ),
                                    ),
                                    _amount('سعر التكلفة', _cost),
                                    _amount('سعر البيع', _retail),
                                    _amount('سعر الجملة', _wholesale),
                                    _amount(
                                      'الرصيد الافتتاحي في الفرع الحالي',
                                      _stock,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    const SizedBox(height: 24),
                    if (_stage != 'create')
                      // Web: green «نعم», indigo «لا», outlined «إلغاء»; arrows move between them.
                      Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: _actionKeys,
                        child: Row(
                          textDirection: TextDirection.rtl,
                          children: [
                            Expanded(
                              child: FilledButton(
                                key: const Key('missing-barcode-yes'),
                                focusNode: _actions[0],
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  minimumSize: const Size.fromHeight(48),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => setState(() => _stage = 'create'),
                                child: const Text(
                                  'نعم',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                key: const Key('missing-barcode-no'),
                                focusNode: _actions[1],
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F46E5),
                                  minimumSize: const Size.fromHeight(48),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _busy ? null : _openAttach,
                                child: const Text(
                                  'لا',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                key: const Key('missing-barcode-cancel'),
                                focusNode: _actions[2],
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                  foregroundColor: const Color(0xFF334155),
                                  side: const BorderSide(
                                    color: Color(0xFFCBD5E1),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => Navigator.pop(context),
                                child: const Text(
                                  'إلغاء',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => Navigator.pop(context),
                              child: const Text('إلغاء'),
                            ),
                          ),
                          if (_stage == 'create') ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: _busy ? null : () => _save(),
                                child: const Text('حفظ الصنف'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 12),
                    const Text(
                      'إضافة الصنف تفتح هنا داخل نقطة البيع مع الاحتفاظ بالفاتورة الحالية.',
                      textAlign: TextAlign.right,
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
