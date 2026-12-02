import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/api_exception.dart';
import '../services/checkout_service.dart';
import '../services/customer_service.dart';
import '../services/printer_service.dart';
import '../services/purchase_service.dart';
import '../services/wholesale_service.dart';
import '../widgets/customer_picker.dart';

/// «فاتورة مشتريات» for the Windows app, as on the web purchases page: a supplier, the items
/// bought at cost (with bonus units and a line discount), the payment to the supplier and notes.
/// Saved invoices are browsed with «السابقة/التالية» and edited after «تعديل» (online only).
/// A new invoice saved without a connection waits on the device and is sent when it returns.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({
    super.key,
    required this.user,
    this.purchases,
    this.products,
    this.customers,
  });

  final Map<String, dynamic> user;
  final PurchaseService? purchases;
  final WholesaleService? products;
  final CustomerService? customers;

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  late final _purchases = widget.purchases ?? PurchaseService();
  late final _productService = widget.products ?? WholesaleService();
  late final _customerService = widget.customers ?? CustomerService();
  late final CheckoutService _checkout;

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _reference = TextEditingController();
  final _discount = TextEditingController();
  final _paid = TextEditingController();
  final _notes = TextEditingController();

  List<Map<String, dynamic>> _products = [];
  ProductCatalog _catalog = ProductCatalog(const []);
  List<dynamic> _parties = [];
  final List<Map<String, dynamic>> _lines = [];
  int? _supplierId;
  DateTime _date = DateTime.now();
  String _paymentMethod = 'cash';
  String _query = '';
  bool _loading = true, _saving = false;
  String? _loadError;

  /// The saved invoice on screen: read-only until «تعديل» sets [_editingId].
  Map<String, dynamic>? _viewing;
  int? _editingId;

  int get _branchId =>
      int.tryParse(widget.user['branch_id']?.toString() ?? '') ?? 0;

  @override
  void initState() {
    super.initState();
    _checkout = CheckoutService(
      scope: [
        ApiConfig.baseUrl,
        widget.user['tenant_id'],
        widget.user['id'],
        _branchId,
        'purchase-invoice',
      ].join('|'),
      resultKey: 'purchase',
      offlineEndpoint: 'pos/purchases',
      requireOfflineShift: false,
      send: (payload) => ApiClient.post(
        Uri.parse('${ApiConfig.baseUrl}/pos/purchases'),
        body: payload,
      ),
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final controller in [_search, _reference, _discount, _paid, _notes]) {
      controller.dispose();
    }
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        _productService.fetchProducts(_branchId),
        _customerService.fetchWholesaleParties(),
      ]);
      if (!mounted) return;
      final products = results[0]
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      setState(() {
        _products = products;
        _catalog = ProductCatalog([
          {'products': products},
        ]);
        // Suppliers first, then accounts that are both, then customers, as the web list.
        _parties = [...results[1]]
          ..sort((a, b) => _partyRank(a).compareTo(_partyRank(b)));
        _loading = false;
      });
      _searchFocus.requestFocus();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '$error';
        });
      }
    }
  }

  static int _partyRank(dynamic party) => switch ('${(party as Map)['type']}') {
    'supplier' => 0,
    'both' => 1,
    _ => 2,
  };

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          backgroundColor: error ? Colors.red.shade700 : null,
          // Floats above the totals so the save buttons stay usable while it shows.
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 150),
        ),
      );
  }

  bool get _readOnly => _viewing != null;

  double _number(TextEditingController controller) =>
      SaleData.number(controller.text) ?? 0;

  static double lineTotal(Map line) {
    final quantity = SaleData.number(line['quantity']) ?? 0;
    final price = SaleData.number(line['price']) ?? 0;
    final discount = SaleData.number(line['discount']) ?? 0;
    final total = price * quantity - discount;
    return total < 0 ? 0 : double.parse(total.toStringAsFixed(2));
  }

  double get _subtotal =>
      _lines.fold<double>(0, (sum, line) => sum + lineTotal(line));
  double get _invoiceDiscount => _number(_discount).clamp(0, _subtotal);
  double get _total =>
      double.parse((_subtotal - _invoiceDiscount).toStringAsFixed(2));
  double get _paidAmount => _number(_paid).clamp(0, double.infinity);
  double get _remaining => _total - _paidAmount;

  Map? get _supplier => _parties
      .whereType<Map>()
      .where((party) => SaleData.id(party['id']) == _supplierId)
      .firstOrNull;

  /// A product bought again adds to its line; a new one starts at its cost price.
  void _addProduct(Map<String, dynamic> product) {
    if (_readOnly) {
      _message('اضغط «تعديل» أولاً لتغيير فاتورة محفوظة.', error: true);
      return;
    }
    final id = SaleData.id(product['id']);
    final existing = _lines.where((line) => line['product_id'] == id);
    setState(() {
      if (existing.isNotEmpty) {
        existing.first['quantity'] =
            (SaleData.number(existing.first['quantity']) ?? 0) + 1;
      } else {
        _lines.add({
          'product_id': id,
          'name': '${product['name'] ?? 'صنف'}',
          'product_number': product['product_number'] ?? product['id'],
          'quantity': 1.0,
          'bonus': 0.0,
          'price': SaleData.number(product['cost_price']) ?? 0.0,
          'discount': 0.0,
        });
      }
      _search.clear();
      _query = '';
    });
    _searchFocus.requestFocus();
  }

  /// Enter adds the product whose barcode or number was typed or scanned, or the only result.
  void _submitSearch(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    final scanned = _catalog.findBarcode(text);
    if (scanned != null) return _addProduct(scanned);
    final results = _catalog.search(text, null);
    final exact = results.where(
      (product) =>
          '${(product as Map)['product_number'] ?? ''}'.toLowerCase() ==
          text.toLowerCase(),
    );
    if (exact.length == 1) {
      return _addProduct(Map<String, dynamic>.from(exact.single as Map));
    }
    if (results.length == 1) {
      return _addProduct(Map<String, dynamic>.from(results.single as Map));
    }
    _message(
      results.isEmpty
          ? 'لا يوجد صنف بهذا الباركود أو الاسم.'
          : 'اختر الصنف من القائمة.',
      error: results.isEmpty,
    );
  }

  void _clearInvoice() {
    setState(() {
      _lines.clear();
      _viewing = null;
      _editingId = null;
      _supplierId = null;
      _date = DateTime.now();
      _paymentMethod = 'cash';
      for (final controller in [_reference, _discount, _paid, _notes]) {
        controller.clear();
      }
    });
    _searchFocus.requestFocus();
  }

  Future<void> _newInvoice() async {
    if (_saving) return;
    if (!_readOnly && _lines.isNotEmpty && !await _confirmDiscard()) return;
    _clearInvoice();
  }

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('فاتورة جديدة'),
          content: const Text(
            'سيتم إفراغ فاتورة المشتريات الحالية. هل تريد المتابعة؟',
          ),
          actions: [
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('نعم'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('لا'),
            ),
          ],
        ),
      ) ??
      false;

  /// «السابقة»/«التالية» walk saved invoices; «بحث» opens one by its number.
  Future<void> _browse({bool next = false, String? search}) async {
    if (_saving) return;
    final current = SaleData.id(_viewing?['id']) ?? _editingId;
    if (next && current == null) {
      _message('لا توجد فاتورة مشتريات أحدث.');
      return;
    }
    if (!_readOnly && _lines.isNotEmpty && !await _confirmDiscard()) return;
    try {
      final purchase = await _purchases.fetch(
        _branchId,
        before: search == null && !next ? current : null,
        after: search == null && next ? current : null,
        search: search,
      );
      if (!mounted) return;
      _show(purchase);
    } catch (error) {
      _message(
        error is ApiException && error.message == PurchaseService.latestOffline
            ? error.message
            : search != null
            ? 'تعذر العثور على فاتورة المشتريات: $error'
            : 'لا توجد فاتورة مشتريات ${next ? 'أحدث' : 'أقدم'}.',
        error: true,
      );
    }
  }

  Future<void> _searchByNumber() async {
    final controller = TextEditingController();
    final number = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('البحث عن فاتورة مشتريات'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'رقم الفاتورة'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('بحث'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (number == null || number.trim().isEmpty || !mounted) return;
    await _browse(search: number.trim());
  }

  void _show(Map<String, dynamic> purchase) {
    setState(() {
      _viewing = purchase;
      _editingId = null;
      _supplierId = SaleData.id(purchase['supplier_id']);
      _reference.text = '${purchase['reference_number'] ?? ''}';
      _date =
          DateTime.tryParse('${purchase['invoice_date']}') ?? DateTime.now();
      _discount.clear();
      _paid.text = _money(SaleData.number(purchase['paid_amount']) ?? 0);
      _notes.text = '${purchase['notes'] ?? ''}';
      _lines
        ..clear()
        ..addAll([
          for (final item in purchase['items'] as List? ?? [])
            {
              'product_id': SaleData.id(item['product_id']),
              'name': '${item['name'] ?? 'صنف'}',
              'product_number': item['product_number'],
              'quantity': SaleData.number(item['quantity']) ?? 0.0,
              'bonus': SaleData.number(item['bonus']) ?? 0.0,
              'price': SaleData.number(item['price']) ?? 0.0,
              'discount': SaleData.number(item['discount']) ?? 0.0,
            },
        ]);
    });
  }

  /// As on the web, «تعديل» unlocks a saved invoice; editing needs the server.
  Future<void> _unlock() async {
    final purchase = _viewing;
    if (purchase == null) return;
    if (purchase['editable'] == false) {
      _message(
        'لا يمكن تعديل هذه الفاتورة (عليها مرتجعات أو لا تملك صلاحية التعديل).',
        error: true,
      );
      return;
    }
    if (ApiClient.offline.value && !await ApiClient.reachServer(_branchId)) {
      _message('اتصل بالخادم لتعديل فاتورة مشتريات محفوظة.', error: true);
      return;
    }
    if (!mounted || !identical(_viewing, purchase)) return;
    setState(() {
      _editingId = SaleData.id(purchase['id']);
      _viewing = null;
    });
    _message(
      'تعديل فاتورة المشتريات ${purchase['reference_number']}؛ الحفظ يحدّث نفس الفاتورة.',
    );
  }

  static String _money(double value) => value.toStringAsFixed(2);
  static String _day(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _save({bool print = false}) async {
    if (_saving) return;
    if (_readOnly) {
      if (print) return _print(_viewing!);
      return _unlock();
    }
    final problem = _supplierId == null
        ? 'لا يمكن حفظ فاتورة المشتريات بدون اسم المورد.'
        : _lines.isEmpty
        ? 'أضف مادة واحدة على الأقل إلى الفاتورة.'
        : _lines.any((line) => (SaleData.number(line['quantity']) ?? 0) <= 0)
        ? 'كمية كل صنف يجب أن تكون أكبر من صفر.'
        : _lines.any((line) => (SaleData.number(line['price']) ?? -1) < 0)
        ? 'أدخل سعر شراء صحيحاً لكل صنف.'
        : null;
    if (problem != null) {
      _message(problem, error: true);
      return;
    }
    final editing = _editingId;
    if (editing != null &&
        ApiClient.offline.value &&
        !await ApiClient.reachServer(_branchId)) {
      _message('اتصل بالخادم لحفظ تعديل فاتورة المشتريات.', error: true);
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        'branch_id': _branchId,
        'supplier_id': _supplierId,
        'purchase_id': ?editing,
        if (_reference.text.trim().isNotEmpty)
          'reference_number': _reference.text.trim(),
        'invoice_date': _day(_date),
        'items': [
          for (final line in _lines)
            {
              'product_id': line['product_id'],
              'quantity': SaleData.number(line['quantity']),
              'bonus': SaleData.number(line['bonus']) ?? 0,
              'price': SaleData.number(line['price']),
              'discount': SaleData.number(line['discount']) ?? 0,
            },
        ],
        'discount': _invoiceDiscount,
        'discount_type': 'fixed',
        'paid_amount': double.parse(_paidAmount.toStringAsFixed(2)),
        'payment_method': _paymentMethod,
        'notes': _notes.text.trim(),
        // Used by the device's queue when it saves the invoice offline.
        'total_amount': _total,
      };
      final supplierName = '${_supplier?['name'] ?? ''}';
      final result = await _checkout.checkout(
        payload: payload,
        receiptItems: [
          for (final line in _lines)
            {
              'name': line['name'],
              'quantity': line['quantity'],
              'price': line['price'],
            },
        ],
        cashierName: '${widget.user['name'] ?? ''}',
        customerName: supplierName,
        // An edit is never queued: it changes a saved invoice on the server.
        probeWhenOffline: true,
      );
      if (!mounted) return;
      if (result['success'] != true) {
        _message(
          '${result['message'] ?? 'تعذر حفظ فاتورة المشتريات.'}',
          error: true,
        );
        return;
      }
      final saved = Map<String, dynamic>.from(result['order'] as Map);
      final queued = result['queued'] == true;
      _clearInvoice();
      _message(
        queued
            ? 'حُفظت فاتورة المشتريات على الجهاز دون إنترنت، وستُرسل تلقائياً عند عودة الاتصال.'
            : editing != null
            ? 'تم تعديل فاتورة المشتريات ${saved['reference_number'] ?? ''}.'
            : 'تم حفظ فاتورة المشتريات ${saved['reference_number'] ?? saved['invoice_number'] ?? ''}.',
      );
      if (print) {
        await _print({
          ...saved,
          'supplier_name': saved['supplier_name'] ?? supplierName,
          'items': saved['items'] ?? payload['items'],
        });
      }
    } catch (error) {
      _message('تعذر حفظ فاتورة المشتريات: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _print(Map<String, dynamic> purchase) async {
    final names = {for (final p in _products) SaleData.id(p['id']): p['name']};
    try {
      await PrinterService.printReceipt(
        order: {
          ...purchase,
          'type': 'purchase',
          'invoice_number':
              purchase['reference_number'] ?? purchase['invoice_number'],
          'customer_name': purchase['supplier_name'],
          'collected_amount': purchase['paid_amount'],
          'store_name':
              widget.user['tenant']?['name'] ??
              widget.user['tenant_name'] ??
              'Wasla POS',
        },
        items: [
          for (final item in purchase['items'] as List? ?? [])
            {
              'name': item['name'] ?? names[SaleData.id(item['product_id'])],
              'quantity':
                  (SaleData.number(item['quantity']) ?? 0) +
                  (SaleData.number(item['bonus']) ?? 0),
              'price':
                  // Bonus units come free: the printed price spreads the line total over all.
                  ((SaleData.number(item['quantity']) ?? 0) +
                          (SaleData.number(item['bonus']) ?? 0)) >
                      0
                  ? lineTotal(item) /
                        ((SaleData.number(item['quantity']) ?? 0) +
                            (SaleData.number(item['bonus']) ?? 0))
                  : 0,
            },
        ],
        cashierName: '${widget.user['name'] ?? ''}',
      );
    } catch (error) {
      _message('تعذرت الطباعة: $error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f3): () => _save(),
      const SingleActivator(LogicalKeyboardKey.f6): () => _save(print: true),
      const SingleActivator(LogicalKeyboardKey.f4): _newInvoice,
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('تعذر تحميل الأصناف والموردين: $_loadError'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 360, child: _catalogPanel()),
                          const SizedBox(width: 12),
                          Expanded(child: _invoicePanel()),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    ),
  );

  Widget _header() {
    final status = _viewing != null
        ? 'فاتورة مشتريات محفوظة ${_viewing!['reference_number']} — للقراءة فقط'
        : _editingId != null
        ? 'تعديل فاتورة المشتريات #$_editingId'
        : 'فاتورة مشتريات جديدة';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // The tab is already titled «فاتورة مشتريات»; the status says which invoice this is.
            Chip(
              key: const Key('purchase-status'),
              avatar: Icon(
                _viewing != null ? Icons.lock_outline : Icons.circle,
                size: 14,
                color: _viewing != null
                    ? Colors.amber.shade800
                    : Colors.green.shade700,
              ),
              label: Text(status),
              backgroundColor: _viewing != null
                  ? Colors.amber.shade50
                  : Colors.green.shade50,
            ),
            SizedBox(
              width: 260,
              child: IgnorePointer(
                ignoring: _readOnly,
                child: CustomerPicker(
                  key: const Key('purchase-supplier'),
                  customers: _parties,
                  value: _supplierId,
                  label: 'المورد',
                  placeholder: 'اختر المورد',
                  onRefresh: _customerService.fetchWholesaleParties,
                  onChanged: (value) => setState(() => _supplierId = value),
                ),
              ),
            ),
            SizedBox(
              width: 200,
              child: TextField(
                key: const Key('purchase-reference'),
                controller: _reference,
                enabled: !_readOnly,
                decoration: const InputDecoration(
                  labelText: 'رقم فاتورة المورد (اختياري)',
                  isDense: true,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _readOnly
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _date = picked);
                    },
              icon: const Icon(Icons.calendar_month),
              label: Text(_day(_date)),
            ),
            OutlinedButton.icon(
              onPressed: _browse,
              icon: const Icon(Icons.arrow_forward),
              label: const Text('السابقة'),
            ),
            OutlinedButton.icon(
              onPressed: () => _browse(next: true),
              icon: const Icon(Icons.arrow_back),
              label: const Text('التالية'),
            ),
            OutlinedButton.icon(
              onPressed: _searchByNumber,
              icon: const Icon(Icons.search),
              label: const Text('بحث'),
            ),
            FilledButton.tonalIcon(
              onPressed: _newInvoice,
              icon: const Icon(Icons.add),
              label: const Text('فاتورة جديدة (F4)'),
            ),
            IconButton(
              tooltip: 'تحديث الأصناف والموردين',
              onPressed: _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ),
    );
  }

  Widget _catalogPanel() {
    final results = _query.trim().isEmpty
        ? const <dynamic>[]
        : _catalog.search(_query, null).take(60).toList();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('purchase-search'),
              controller: _search,
              focusNode: _searchFocus,
              enabled: !_readOnly,
              decoration: const InputDecoration(
                hintText: 'اسم الصنف، رقمه أو امسح الباركود',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _query = value),
              onSubmitted: _submitSearch,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text(
                        _query.trim().isEmpty
                            ? 'اكتب اسم الصنف أو امسح باركوده لإضافته.'
                            : 'لا توجد أصناف مطابقة',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                    )
                  : ListView.separated(
                      itemCount: results.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final product = Map<String, dynamic>.from(
                          results[index] as Map,
                        );
                        return ListTile(
                          key: ValueKey('purchase-product-${product['id']}'),
                          dense: true,
                          enabled: !_readOnly,
                          onTap: () => _addProduct(product),
                          title: Text('${product['name']}'),
                          subtitle: Text(
                            'رقم: ${product['product_number'] ?? product['id']} · المتوفر ${_money(SaleData.number(product['stock_quantity']) ?? 0)}',
                          ),
                          trailing: Text(
                            'التكلفة ${_money(SaleData.number(product['cost_price']) ?? 0)}',
                            textDirection: TextDirection.rtl,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _invoicePanel() => Card(
    margin: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: const Color(0xFF1E293B),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          // merge keeps the app's font; only the colour and weight change.
          child: DefaultTextStyle.merge(
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
            child: const Row(
              children: [
                Expanded(flex: 5, child: Text('الصنف')),
                Expanded(
                  flex: 2,
                  child: Text('الكمية', textAlign: TextAlign.center),
                ),
                Expanded(
                  flex: 2,
                  child: Text('بونص', textAlign: TextAlign.center),
                ),
                Expanded(
                  flex: 2,
                  child: Text('سعر الشراء', textAlign: TextAlign.center),
                ),
                Expanded(
                  flex: 2,
                  child: Text('خصم', textAlign: TextAlign.center),
                ),
                Expanded(
                  flex: 2,
                  child: Text('الإجمالي', textAlign: TextAlign.center),
                ),
                SizedBox(width: 40),
              ],
            ),
          ),
        ),
        Expanded(
          child: _lines.isEmpty
              ? const Center(child: Text('أضف الأصناف المشتراة من البحث.'))
              : ListView.separated(
                  itemCount: _lines.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) => _PurchaseLine(
                    key: ObjectKey(_lines[index]),
                    line: _lines[index],
                    enabled: !_readOnly,
                    onChanged: () => setState(() {}),
                    onRemove: () => setState(() => _lines.removeAt(index)),
                  ),
                ),
        ),
        const Divider(height: 1),
        _summary(),
      ],
    ),
  );

  Widget _summary() {
    Widget amount(String label, double value, {bool bold = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(
          _money(value),
          key: ValueKey('purchase-$label'),
          style: TextStyle(
            fontSize: bold ? 20 : 16,
            fontWeight: bold ? FontWeight.w900 : FontWeight.bold,
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          amount('المجموع', _subtotal),
          SizedBox(
            width: 130,
            child: TextField(
              key: const Key('purchase-discount'),
              controller: _discount,
              enabled: !_readOnly,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'خصم الفاتورة',
                hintText: '0',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          amount('الإجمالي', _total, bold: true),
          SizedBox(
            width: 120,
            child: TextField(
              key: const Key('purchase-paid'),
              controller: _paid,
              enabled: !_readOnly && _editingId == null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'المدفوع للمورد',
                hintText: '0.00',
                isDense: true,
                helperText: _editingId != null ? 'من سندات الصرف' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          TextButton(
            onPressed: _readOnly || _editingId != null
                ? null
                : () => setState(() => _paid.text = _money(_total)),
            child: const Text('كامل المبلغ'),
          ),
          SizedBox(
            width: 130,
            child: DropdownButtonFormField<String>(
              key: ValueKey('purchase-method-$_paymentMethod'),
              initialValue: _paymentMethod,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'طريقة الدفع',
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                DropdownMenuItem(
                  value: 'bank_transfer',
                  child: Text('تحويل بنكي'),
                ),
                DropdownMenuItem(value: 'cheque', child: Text('شيك')),
              ],
              onChanged: _readOnly || _editingId != null
                  ? null
                  : (value) => setState(() => _paymentMethod = value!),
            ),
          ),
          amount('المتبقي للمورد', _remaining),
          SizedBox(
            width: 220,
            child: TextField(
              key: const Key('purchase-notes'),
              controller: _notes,
              enabled: !_readOnly,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'ملاحظات',
                isDense: true,
                counterText: '',
              ),
            ),
          ),
          FilledButton.icon(
            key: const Key('purchase-save'),
            onPressed: _saving ? null : () => _save(),
            icon: Icon(_readOnly ? Icons.edit : Icons.save),
            label: Text(_readOnly ? 'تعديل (F3)' : 'حفظ (F3)'),
          ),
          FilledButton.icon(
            key: const Key('purchase-save-print'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.green.shade700,
            ),
            onPressed: _saving ? null : () => _save(print: true),
            icon: const Icon(Icons.print),
            label: Text(_readOnly ? 'طباعة (F6)' : 'حفظ وطباعة (F6)'),
          ),
        ],
      ),
    );
  }
}

/// One purchase line: quantity, bonus units, cost price and a line discount, edited in place.
class _PurchaseLine extends StatefulWidget {
  const _PurchaseLine({
    super.key,
    required this.line,
    required this.enabled,
    required this.onChanged,
    required this.onRemove,
  });

  final Map<String, dynamic> line;
  final bool enabled;
  final VoidCallback onChanged, onRemove;

  @override
  State<_PurchaseLine> createState() => _PurchaseLineState();
}

class _PurchaseLineState extends State<_PurchaseLine> {
  late final _fields = {
    for (final key in ['quantity', 'bonus', 'price', 'discount'])
      key: TextEditingController(text: _format(widget.line[key])),
  };

  static String _format(Object? value) {
    final number = SaleData.number(value) ?? 0;
    return number == number.roundToDouble()
        ? '${number.toInt()}'
        : number.toStringAsFixed(2);
  }

  @override
  void didUpdateWidget(covariant _PurchaseLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A scan that adds to this line changes its quantity from outside.
    for (final entry in _fields.entries) {
      if (SaleData.number(entry.value.text) !=
          SaleData.number(widget.line[entry.key])) {
        entry.value.text = _format(widget.line[entry.key]);
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _field(String key) => Expanded(
    flex: 2,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: TextField(
        key: ValueKey('purchase-line-${widget.line['product_id']}-$key'),
        controller: _fields[key],
        enabled: widget.enabled,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          isDense: true,
          border: OutlineInputBorder(),
        ),
        onChanged: (value) {
          widget.line[key] = SaleData.number(value) ?? 0.0;
          widget.onChanged();
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Row(
      children: [
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.line['name']}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                'رقم: ${widget.line['product_number'] ?? widget.line['product_id']}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        _field('quantity'),
        _field('bonus'),
        _field('price'),
        _field('discount'),
        Expanded(
          flex: 2,
          child: Text(
            _PurchaseScreenState.lineTotal(widget.line).toStringAsFixed(2),
            key: ValueKey('purchase-line-${widget.line['product_id']}-total'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        SizedBox(
          width: 40,
          child: IconButton(
            tooltip: 'حذف الصنف',
            onPressed: widget.enabled ? widget.onRemove : null,
            icon: const Icon(Icons.close, color: Colors.red),
          ),
        ),
      ],
    ),
  );
}
