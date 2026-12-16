import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/invoice_pin_dialog.dart';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';

import '../models/offline_balance.dart';
import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/api_exception.dart';
import '../services/checkout_service.dart';
import '../services/customer_service.dart';
import '../services/printer_routing_service.dart';
import '../services/invoice_share.dart';
import '../services/printer_service.dart';
import '../services/receipt_builder.dart';
import '../services/sales_invoice_service.dart';
import '../services/wholesale_service.dart';
import '../widgets/customer_picker.dart';
import '../widgets/price_history_dialog.dart';
import '../widgets/sales_invoice_dialogs.dart';

/// «فاتورة مبيعات» on Windows, laid out as the web sales invoices page: a toolbar with the
/// invoice's state and actions, a header with the number, date, customer and balance, the
/// items table with its entry row under the last line, and the totals bar with the final total.
/// It saves the same invoice as the web page: bonus units, prices that include the tax, a
/// receipt voucher for what is paid. Saved invoices are browsed with «السابقة/التالية» or
/// «استعلام», edited after «تعديل», settled from «سندات القبض» and deleted (online only).
/// A new invoice saved without a connection waits on the device.
class SalesInvoiceScreen extends StatefulWidget {
  const SalesInvoiceScreen({
    super.key,
    required this.user,
    this.invoices,
    this.products,
    this.customers,
    this.printPdf,
    this.sharePdf,
    this.customerOrder,
    this.availableOnly = false,
    this.openInvoice,
  });

  final Map<String, dynamic> user;

  /// A «طلبية» to turn into this invoice: its customer and lines fill the new invoice,
  /// saving it closes the order, and the screen then returns to the orders list.
  final Map<String, dynamic>? customerOrder;

  /// «فوترة المتوفر»: only what is in stock now of each line; the rest stays on the order.
  final bool availableOnly;

  /// A saved invoice to open ready for editing (a report row tapped), as the server sent it.
  final Map<String, dynamic>? openInvoice;
  final SalesInvoiceService? invoices;
  final WholesaleService? products;
  final CustomerService? customers;

  /// Prints a PDF; tests replace the printer.
  final Future<void> Function(Uint8List bytes, String paper)? printPdf;

  /// Saves the PDF, or sends it with a message (WhatsApp); tests replace the share sheet.
  final Future<void> Function(
    Uint8List bytes,
    String fileName, {
    String? message,
  })?
  sharePdf;

  @override
  State<SalesInvoiceScreen> createState() => _SalesInvoiceScreenState();
}

/// The web page's colours (`--color-wp-*`).
abstract final class _Wp {
  static const navy = Color(0xFF17243A);
  static const navySoft = Color(0xFF22324D);
  static const primary = Color(0xFF2463D9);
  static const primarySoft = Color(0xFFEAF1FF);
  static const success = Color(0xFF07966B);
  static const successSoft = Color(0xFFE6F5EF);
  static const warning = Color(0xFFB45309);
  static const warningSoft = Color(0xFFFFF4E0);
  static const danger = Color(0xFFB91C1C);
  static const dangerSoft = Color(0xFFFDECEC);
  static const border = Color(0xFFDCE3EC);
  static const borderStrong = Color(0xFFC3CDD9);
  static const muted = Color(0xFF5B6B80);
  static const text = Color(0xFF17243A);
  static const surfaceAlt = Color(0xFFF8FAFC);
  static const bg = Color(0xFFF1F4F8);
}

const _methods = {
  'cash': 'نقدي',
  'card': 'بطاقة',
  'bank_transfer': 'تحويل بنكي',
  'cheque': 'شيك',
};

class _SalesInvoiceScreenState extends State<SalesInvoiceScreen> {
  late final _invoices = widget.invoices ?? SalesInvoiceService();
  late final _productService = widget.products ?? WholesaleService();
  late final _customerService = widget.customers ?? CustomerService();
  late final CheckoutService _checkout;

  final _discount = TextEditingController();
  final _taxPercent = TextEditingController(text: '16');
  final _notes = TextEditingController();
  final _notesFocus = FocusNode();

  // The entry row under the table's last line, as on the web.
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _bonus = TextEditingController(text: '0');
  final _price = TextEditingController();
  final _entryTotal = TextEditingController();
  final _codeFocus = FocusNode();
  final _nameFocus = FocusNode();
  final _quantityFocus = FocusNode();
  final _bonusFocus = FocusNode();
  final _priceFocus = FocusNode();
  final _entryTotalFocus = FocusNode();
  Map<String, dynamic>? _entryProduct;
  String _nameQuery = '';
  int _highlight = 0;

  List<Map<String, dynamic>> _products = [];
  ProductCatalog _catalog = ProductCatalog(const []);
  List<dynamic> _parties = [];
  final List<Map<String, dynamic>> _lines = [];
  int? _customerId;
  DateTime _date = DateTime.now();
  bool _loading = true, _saving = false;
  String? _loadError;

  /// What the server lets this user see: the tax fields, cost and profit, receipts.
  bool _showTax = true, _canViewCost = false, _canReceipt = true;

  /// The saved invoice on screen: read-only until «تعديل» sets [_editingId].
  Map<String, dynamic>? _viewing;
  int? _editingId;

  /// A deleted invoice opened from «المحذوفات» to come back under its own number.
  int? _restoringId;
  String? _restoringNumber;

  /// The saved invoice last shown, kept while it is edited (number, receipts, paid).
  Map<String, dynamic>? _saved;

  /// The «طلبية» the new invoice is made from, closed with it on the server.
  int? _customerOrderId;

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
        'sales-invoice',
      ].join('|'),
      resultKey: 'invoice',
      offlineEndpoint: 'pos/sales-invoices',
      requireOfflineShift: false,
      send: (payload) => ApiClient.post(
        Uri.parse('${ApiConfig.baseUrl}/pos/sales-invoices'),
        body: payload,
      ),
    );
    _nameFocus.onKeyEvent = _resultKeys;
    unawaited(_load());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    for (final controller in [
      _discount,
      _taxPercent,
      _notes,
      _code,
      _name,
      _quantity,
      _bonus,
      _price,
      _entryTotal,
    ]) {
      controller.dispose();
    }
    for (final node in [
      _notesFocus,
      _codeFocus,
      _nameFocus,
      _quantityFocus,
      _bonusFocus,
      _priceFocus,
      _entryTotalFocus,
    ]) {
      node.dispose();
    }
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
      // The screen still opens with the defaults when the setup cannot be read.
      final setup = await _invoices
          .setup(_branchId)
          .catchError((_) => <String, dynamic>{});
      if (!mounted) return;
      final products = results[0]
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      setState(() {
        _products = products;
        _catalog = ProductCatalog([
          {'products': products},
        ]);
        // Customers first, then accounts that are both, then suppliers, as the web list.
        _parties = [...results[1]]
          ..sort((a, b) => _partyRank(a).compareTo(_partyRank(b)));
        _showTax = setup['show_tax'] != false;
        _canViewCost = setup['can_view_cost'] == true;
        _canReceipt = setup['can_create_receipt'] != false;
        _taxPercent.text = _trim(SaleData.number(setup['tax_percent']) ?? 16);
        _loading = false;
        final order = widget.customerOrder;
        if (order != null && _customerOrderId == null) _fillFromOrder(order);
      });
      final open = widget.openInvoice;
      if (open != null && _saved == null) {
        _show(open);
        // The same checks as «تعديل»: an invoice that cannot be edited stays open to read.
        await _unlock();
        return;
      }
      _nameFocus.requestFocus();
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = '$error';
        });
      }
    }
  }

  /// Fills the new invoice with the order's customer and lines, at the prices agreed.
  void _fillFromOrder(Map<String, dynamic> order) {
    final products = {for (final p in _products) SaleData.id(p['id']): p};
    _customerOrderId = SaleData.id(order['id']);
    _customerId = SaleData.id(order['customer_id']);
    for (final raw in order['items'] as List? ?? const []) {
      final item = Map<String, dynamic>.from(raw as Map);
      final product = products[SaleData.id(item['product_id'])] ?? const {};
      // What is left of the line (earlier invoices took the rest).
      final remaining =
          SaleData.number(item['remaining']) ??
          SaleData.number(item['quantity']) ??
          0;
      final quantity = widget.availableOnly
          ? (remaining < (SaleData.number(item['available']) ?? 0)
                ? remaining
                : SaleData.number(item['available']) ?? 0)
          : remaining;
      if (quantity <= 0) continue;
      _lines.add({
        'product_id': SaleData.id(item['product_id']),
        'name': '${item['name'] ?? product['name'] ?? 'صنف'}',
        'product_number':
            item['product_number'] ??
            product['product_number'] ??
            item['product_id'],
        'quantity': _round(quantity),
        'bonus': 0.0,
        'price': SaleData.number(item['price']) ?? 0.0,
        'cost': SaleData.number(product['cost_price']),
        'discount': 0.0,
        'stock':
            SaleData.number(product['stock_quantity']) ??
            SaleData.number(item['available']),
      });
    }
    final notes = '${order['notes'] ?? ''}'.trim();
    _notes.text = [
      'طلبية ${order['reference'] ?? ''}',
      if (notes.isNotEmpty) notes,
    ].join('\n');
  }

  static int _partyRank(dynamic party) => switch ('${(party as Map)['type']}') {
    'customer' => 0,
    'both' => 1,
    _ => 2,
  };

  /// The message under the toolbar, as the web page's notice: it never covers the invoice.
  (String, bool)? _notice;
  Timer? _noticeTimer;

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = (text, error));
    _noticeTimer = Timer(Duration(seconds: error ? 8 : 5), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  Widget _noticeBar() {
    final (text, error) = _notice!;
    return Container(
      key: const Key('sales-notice'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: error ? _Wp.dangerSoft : _Wp.successSoft,
        border: Border.all(
          color: error ? const Color(0xFFF5C2C2) : const Color(0xFFB7E2D1),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            error ? Icons.error_outline : Icons.check_circle_outline,
            size: 18,
            color: error ? _Wp.danger : _Wp.success,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: error ? _Wp.danger : const Color(0xFF056B4D),
              ),
            ),
          ),
          IconButton(
            tooltip: 'إغلاق',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _notice = null),
            icon: const Icon(Icons.close, size: 16),
          ),
        ],
      ),
    );
  }

  bool get _readOnly => _viewing != null;

  /// The saved invoice on screen, viewed or being edited.
  int? get _savedId => SaleData.id(_viewing?['id']) ?? _editingId;

  // ───────────────────────── Totals, as the web calculateTotals ─────────────────────────

  /// A line's total: the total typed for it, otherwise price × quantity − its discount.
  static double lineTotal(Map line) {
    final typed = SaleData.number(line['total_override']);
    if (typed != null) return typed < 0 ? 0 : typed;
    final quantity = SaleData.number(line['quantity']) ?? 0;
    final price = SaleData.number(line['price']) ?? 0;
    final discount = SaleData.number(line['discount']) ?? 0;
    final total = price * quantity - discount;
    return total < 0 ? 0 : double.parse(total.toStringAsFixed(2));
  }

  static double lineCost(Map line) =>
      (SaleData.number(line['cost']) ?? 0) *
      ((SaleData.number(line['quantity']) ?? 0) +
          (SaleData.number(line['bonus']) ?? 0).clamp(0, double.infinity));

  double get _gross => _lines.fold<double>(
    0,
    (sum, line) =>
        sum +
        (SaleData.number(line['price']) ?? 0) *
            (SaleData.number(line['quantity']) ?? 0),
  );
  double get _subtotal =>
      _lines.fold<double>(0, (sum, line) => sum + lineTotal(line));
  double get _totalQuantity => _lines.fold<double>(
    0,
    (sum, line) => sum + (SaleData.number(line['quantity']) ?? 0),
  );
  double get _invoiceDiscount =>
      (SaleData.number(_discount.text) ?? 0).clamp(0, 1e12).toDouble();
  double get _rate => _showTax
      ? (SaleData.number(_taxPercent.text) ?? 0).clamp(0, 100).toDouble()
      : 0;
  double get _total => _round((_subtotal - _invoiceDiscount).clamp(0, 1e15));
  double get _tax => _rate > 0 ? _round(_total * _rate / (100 + _rate)) : 0;
  double get _totalCost =>
      _round(_lines.fold<double>(0, (sum, line) => sum + lineCost(line)));
  double get _profit => _round(_total - _tax - _totalCost);
  double get _totalDiscount =>
      (_gross - _subtotal).clamp(0, double.infinity) + _invoiceDiscount;

  /// What was received on the saved invoice on screen.
  double get _savedPaid => SaleData.number(_saved?['paid_amount']) ?? 0;

  static double _round(num value) => double.parse(value.toStringAsFixed(2));

  Map? get _customer => _parties
      .whereType<Map>()
      .where((party) => SaleData.id(party['id']) == _customerId)
      .firstOrNull;

  /// «الرصيد بعد الفاتورة»: the customer's balance with this invoice's unpaid part, as the web.
  double? get _balanceAfter {
    final customer = _customer;
    final balance = SaleData.number(customer?['current_balance']);
    if (customer == null || balance == null) return null;
    final saved = _saved;
    final sameCustomer =
        saved != null && SaleData.id(saved['customer_id']) == _customerId;
    final previous = sameCustomer
        ? ((SaleData.number(saved['total']) ?? 0) - _savedPaid).clamp(0, 1e15)
        : 0;
    final direction = '${customer['type']}' == 'supplier' ? -1 : 1;
    final unpaid = (_total - (saved != null ? _savedPaid : 0)).clamp(0, 1e15);
    return _round(balance + direction * (unpaid - previous));
  }

  bool _editableOrWarn() {
    if (!_readOnly) return true;
    _message(
      'هذه فاتورة محفوظة للعرض فقط. اضغط «تعديل» أولاً لتغييرها.',
      error: true,
    );
    return false;
  }

  // ───────────────────────── The entry row ─────────────────────────

  List<Map<String, dynamic>> get _nameResults => _nameQuery.trim().isEmpty
      ? const []
      : [
          for (final product in _catalog.search(_nameQuery, null).take(12))
            Map<String, dynamic>.from(product as Map),
        ];

  /// ↑/↓ move through the name results and Enter picks one, as on the web.
  KeyEventResult _resultKeys(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final results = _nameResults;
    if (results.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() => _highlight = (_highlight + 1) % results.length);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(
        () => _highlight = (_highlight - 1 + results.length) % results.length,
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Puts a product in the entry row at its wholesale price, ready for its quantity.
  void _choose(Map<String, dynamic> product) {
    if (!_editableOrWarn()) return;
    final price = SaleData.number(product['price']) ?? 0;
    setState(() {
      _entryProduct = product;
      _code.text = '${product['product_number'] ?? product['id']}';
      _name.text = '${product['name'] ?? ''}';
      _nameQuery = '';
      _highlight = 0;
      _quantity.text = '1';
      _bonus.text = '0';
      _price.text = _money(price);
      _entryTotal.text = _money(price);
    });
    _focus(_quantityFocus, _quantity);
  }

  void _focus(FocusNode node, TextEditingController controller) {
    node.requestFocus();
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }

  /// Enter in «الرقم أو الباركود» picks the product with that barcode or number.
  void _submitCode(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    final scanned = _catalog.findBarcode(text);
    if (scanned != null) return _choose(Map<String, dynamic>.from(scanned));
    final exact = _products.where(
      (product) =>
          '${product['product_number'] ?? ''}'.toLowerCase() ==
              text.toLowerCase() ||
          '${product['id']}' == text,
    );
    if (exact.length == 1) return _choose(exact.single);
    _message('لا يوجد صنف بهذا الرقم أو الباركود.', error: true);
  }

  /// Enter in «اسم الصنف» picks the highlighted result, or a scanned barcode.
  void _submitName(String value) {
    final results = _nameResults;
    if (results.isNotEmpty) {
      return _choose(results[_highlight.clamp(0, results.length - 1)]);
    }
    final scanned = _catalog.findBarcode(value.trim());
    if (scanned != null) return _choose(Map<String, dynamic>.from(scanned));
    if (value.trim().isNotEmpty) {
      _message('لا يوجد صنف بهذا الاسم أو الباركود.', error: true);
    }
  }

  void _entryChanged() => setState(() {
    if (_entryTotalFocus.hasFocus) return;
    final quantity = SaleData.number(_quantity.text) ?? 0;
    final price = SaleData.number(_price.text) ?? 0;
    _entryTotal.text = _money((quantity * price).clamp(0, double.infinity));
  });

  /// Typing the line's total sets its unit price: total ÷ quantity.
  void _entryTotalChanged(String value) {
    final total = SaleData.number(value);
    final quantity = SaleData.number(_quantity.text) ?? 0;
    if (total == null || total < 0 || quantity <= 0) return;
    setState(() => _price.text = _trim(total / quantity));
  }

  /// «+ إضافة»: the entry row becomes a new line of the invoice.
  void _addEntry() {
    if (!_editableOrWarn()) return;
    final product = _entryProduct;
    if (product == null) {
      _nameFocus.requestFocus();
      return;
    }
    final quantity = SaleData.number(_quantity.text);
    final price = SaleData.number(_price.text);
    final bonus = SaleData.number(_bonus.text.isEmpty ? '0' : _bonus.text);
    if (quantity == null || price == null || quantity <= 0 || price < 0) {
      _message('تحقق من الكمية وسعر الوحدة.', error: true);
      return;
    }
    if (bonus == null || bonus < 0) {
      _message('البونص يجب ألا يكون سالباً.', error: true);
      return;
    }
    setState(() {
      _lines.add({
        'product_id': SaleData.id(product['id']),
        'name': '${product['name'] ?? 'صنف'}',
        'product_number': product['product_number'] ?? product['id'],
        'quantity': _round(quantity),
        'bonus': _round(bonus),
        'price': price,
        'cost': SaleData.number(product['cost_price']),
        'discount': 0.0,
        'stock': SaleData.number(product['stock_quantity']),
      });
      _clearEntry();
    });
    _nameFocus.requestFocus();
  }

  void _clearEntry() {
    _entryProduct = null;
    _code.clear();
    _name.clear();
    _nameQuery = '';
    _highlight = 0;
    _quantity.text = '1';
    _bonus.text = '0';
    _price.clear();
    _entryTotal.clear();
  }

  // ───────────────────────── Line tools ─────────────────────────

  /// «الأسعار F2» and a line's «$»: this customer's and every customer's prices for the
  /// product; a picked price goes to the line (or the entry row).
  Future<void> _prices({Map<String, dynamic>? line}) async {
    final productId = SaleData.id(line?['product_id'] ?? _entryProduct?['id']);
    if (productId == null) {
      _message('اختر صنفاً في سطر الإدخال أولاً لعرض أسعاره.', error: true);
      return;
    }
    final price = await showPriceHistory(
      context,
      productName: '${line?['name'] ?? _entryProduct?['name'] ?? ''}',
      load: () =>
          _productService.priceHistory(_branchId, _customerId, productId),
      customerName: _customer == null ? null : '${_customer!['name']}',
      hasCustomer: _customerId != null,
      canApply: !_readOnly,
    );
    if (price == null || !mounted || _readOnly) return;
    _applyPrice(line, price);
  }

  void _applyPrice(Map<String, dynamic>? line, double price) {
    if (line == null) {
      _price.text = _money(price);
      _entryChanged();
      return;
    }
    setState(() {
      line['price'] = price;
      line.remove('total_override');
    });
  }

  /// F8 in a price: the last price this customer was sold the product at.
  Future<void> _lastPrice({Map<String, dynamic>? line}) async {
    if (!_editableOrWarn()) return;
    if (_customerId == null) {
      _message('اختر الزبون أولاً لاستخدام آخر سعر بيع له.', error: true);
      return;
    }
    final productId = SaleData.id(line?['product_id'] ?? _entryProduct?['id']);
    if (productId == null) {
      _message('اختر صنفاً صالحاً أولاً.', error: true);
      return;
    }
    try {
      final history = await _productService.priceHistory(
        _branchId,
        _customerId,
        productId,
      );
      if (!mounted) return;
      final price = history.lastCustomerPrice;
      if (price == null) {
        _message(
          'لا يوجد سعر بيع سابق لهذا الصنف عند هذا الزبون.',
          error: true,
        );
        return;
      }
      _applyPrice(line, price);
      _message('تم وضع آخر سعر بيع لهذا الزبون: ${_money(price)}');
    } catch (error) {
      _message('تعذر جلب آخر سعر بيع: $error', error: true);
    }
  }

  /// «حركة الصنف»: the product's sales, returns and purchases in this branch.
  Future<void> _movement(Map<String, dynamic> line) async {
    final productId = SaleData.id(line['product_id']);
    if (productId == null) return;
    await showProductMovement(
      context,
      productName: '${line['name']}',
      load: () => _invoices.movement(productId, _branchId),
    );
  }

  /// «استبدال الصنف»: another product takes the line's place, keeping its quantity and bonus.
  Future<void> _replace(Map<String, dynamic> line) async {
    if (!_editableOrWarn()) return;
    final product = await showReplaceProduct(
      context,
      productName: '${line['name']}',
      products: _products,
    );
    if (product == null || !mounted) return;
    setState(() {
      line
        ..['product_id'] = SaleData.id(product['id'])
        ..['name'] = '${product['name'] ?? 'صنف'}'
        ..['product_number'] = product['product_number'] ?? product['id']
        ..['price'] = SaleData.number(product['price']) ?? 0.0
        ..['cost'] = SaleData.number(product['cost_price'])
        ..['discount'] = 0.0
        ..['stock'] = SaleData.number(product['stock_quantity'])
        ..remove('total_override');
    });
    _message('تم استبدال الصنف بـ ${product['name']}. راجع الفاتورة ثم احفظ.');
  }

  /// F8 outside a price: the customer search, as on the web.
  void _openCustomer() {
    if (!_editableOrWarn()) return;
    unawaited(_customerPicker().open(context));
  }

  /// «المحذوفات»: a deleted invoice comes back as a new one, under its own number
  /// («استرجاع») or a new number («نسخ»).
  Future<void> _openDeleted() async {
    if (_saving) return;
    if (ApiClient.offline.value && !await ApiClient.reachServer(_branchId)) {
      _message('اتصل بالخادم لعرض الفواتير المحذوفة.', error: true);
      return;
    }
    if (!mounted) return;
    final pick = await showDeletedSalesInvoices(
      context,
      load: _invoices.deleted,
    );
    if (pick == null || !mounted) return;
    if (!_readOnly && _lines.isNotEmpty && !await _confirmDiscard()) return;
    try {
      final invoice = await _invoices.deletedInvoice(pick.id);
      if (!mounted) return;
      final number = '${invoice['invoice_number'] ?? ''}';
      _clearInvoice();
      setState(() {
        _restoringId = pick.restore ? pick.id : null;
        _restoringNumber = pick.restore ? number : null;
        _customerId = SaleData.id(invoice['customer_id']);
        _date = pick.restore
            ? DateTime.tryParse('${invoice['invoice_date']}') ?? DateTime.now()
            : DateTime.now();
        final discount = SaleData.number(invoice['discount']) ?? 0;
        _discount.text = discount > 0 ? _trim(discount) : '';
        _taxPercent.text = _trim(SaleData.number(invoice['tax_percent']) ?? 0);
        _notes.text = '${invoice['notes'] ?? ''}';
        _lines.addAll([
          for (final item in invoice['items'] as List? ?? [])
            _savedLine(Map<String, dynamic>.from(item as Map)),
        ]);
      });
      _message(
        pick.restore
            ? 'تم فتح الفاتورة المحذوفة $number للاسترجاع. غيّر التاريخ إن أردت ثم احفظها.'
            : 'تم نسخ الفاتورة المحذوفة $number إلى فاتورة جديدة. راجعها ثم احفظها.',
      );
    } catch (error) {
      _message('تعذر فتح الفاتورة المحذوفة: $error', error: true);
    }
  }

  // ───────────────────────── Invoices ─────────────────────────

  void _clearInvoice() {
    setState(() {
      _customerOrderId = null;
      _restoringId = null;
      _restoringNumber = null;
      _lines.clear();
      _viewing = null;
      _saved = null;
      _editingId = null;
      _customerId = null;
      _date = DateTime.now();
      _discount.clear();
      _notes.clear();
      _clearEntry();
    });
    _nameFocus.requestFocus();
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
            'سيتم إفراغ فاتورة المبيعات الحالية. هل تريد المتابعة؟',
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

  /// «السابقة»/«التالية» walk saved invoices; «استعلام» opens one by its id.
  /// Leaving a new invoice for a previous one needs the employee's code.
  Future<bool> _unlockPrevious() async =>
      _viewing != null || await unlockPreviousInvoices(context, widget.user);

  Future<void> _browse({
    bool next = false,
    int? id,
    bool unlocked = false,
  }) async {
    if (_saving) return;
    if (!unlocked && !await _unlockPrevious()) return;
    if (!mounted) return;
    final current = _savedId;
    if (next && current == null) {
      _message('لا توجد فاتورة مبيعات أحدث.');
      return;
    }
    if (!_readOnly && _lines.isNotEmpty && !await _confirmDiscard()) return;
    try {
      final invoice = await _invoices.fetch(
        _branchId,
        id: id,
        before: id == null && !next ? current : null,
        after: id == null && next ? current : null,
      );
      if (!mounted) return;
      _show(invoice);
    } catch (error) {
      _message(
        error is ApiException &&
                error.message == SalesInvoiceService.latestOffline
            ? error.message
            : id != null
            ? 'تعذر فتح فاتورة المبيعات: $error'
            : 'لا توجد فاتورة مبيعات ${next ? 'أحدث' : 'أقدم'}.',
        error: true,
      );
    }
  }

  /// «استعلام عن فواتير المبيعات السابقة», as the web dialog.
  Future<void> _openSearch() async {
    if (_saving) return;
    if (!await _unlockPrevious() || !mounted) return;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => _InvoiceSearchDialog(
        search: (query) => _invoices.search(_branchId, query),
      ),
    );
    if (picked == null || !mounted) return;
    await _browse(id: picked, unlocked: true);
  }

  void _show(Map<String, dynamic> invoice) {
    setState(() {
      _viewing = invoice;
      _saved = invoice;
      _editingId = null;
      _customerId = SaleData.id(invoice['customer_id']);
      // The balance the server has now, so «الرصيد بعد الفاتورة» starts from it.
      final balance = SaleData.number(invoice['customer_balance']);
      final customer = _customer;
      if (customer != null && balance != null) {
        customer['current_balance'] = balance;
      }
      _date = DateTime.tryParse('${invoice['invoice_date']}') ?? DateTime.now();
      final discount = SaleData.number(invoice['discount']) ?? 0;
      _discount.text = discount > 0 ? _trim(discount) : '';
      _taxPercent.text = _trim(SaleData.number(invoice['tax_percent']) ?? 0);
      _notes.text = '${invoice['notes'] ?? ''}';
      _clearEntry();
      _lines
        ..clear()
        ..addAll([
          for (final item in invoice['items'] as List? ?? [])
            _savedLine(Map<String, dynamic>.from(item as Map)),
        ]);
    });
  }

  /// A saved line; a total that differs from price × quantity is kept as typed.
  static Map<String, dynamic> _savedLine(Map<String, dynamic> item) {
    final line = <String, dynamic>{
      'product_id': SaleData.id(item['product_id']),
      'name': '${item['name'] ?? 'صنف'}',
      'product_number': item['product_number'],
      'quantity': SaleData.number(item['quantity']) ?? 0.0,
      'bonus': SaleData.number(item['bonus']) ?? 0.0,
      'price': SaleData.number(item['price']) ?? 0.0,
      'cost': SaleData.number(item['cost']),
      'discount': SaleData.number(item['discount']) ?? 0.0,
      'stock': SaleData.number(item['stock']),
    };
    final total = SaleData.number(item['total']);
    if (total != null && (total - lineTotal(line)).abs() >= 0.005) {
      line['total_override'] = total;
    }
    return line;
  }

  /// As on the web, «تعديل» unlocks a saved invoice; editing needs the server.
  Future<void> _unlock() async {
    final invoice = _viewing;
    if (invoice == null) return;
    if (invoice['editable'] == false) {
      _message(
        invoice['type'] == 'pos'
            ? 'عدّل فاتورة نقطة البيع من جهاز نقطة البيع المرتبط بها.'
            : 'لا يمكن تعديل هذه الفاتورة (عليها مرتجعات أو لا تملك صلاحية التعديل).',
        error: true,
      );
      return;
    }
    if (ApiClient.offline.value && !await ApiClient.reachServer(_branchId)) {
      _message('اتصل بالخادم لتعديل فاتورة مبيعات محفوظة.', error: true);
      return;
    }
    if (!mounted || !identical(_viewing, invoice)) return;
    setState(() {
      _editingId = SaleData.id(invoice['id']);
      _viewing = null;
    });
    _message(
      'تعديل فاتورة المبيعات ${invoice['invoice_number']}؛ الحفظ يحدّث نفس الفاتورة.',
    );
  }

  /// «حذف»: the stock comes back; with receipts the user chooses to delete or keep them.
  Future<void> _delete() async {
    final id = _savedId;
    if (id == null || _saving) return;
    final receipts = _saved?['receipts'] as List? ?? const [];
    final received = receipts.fold<double>(
      0,
      (sum, receipt) =>
          sum + (SaleData.number((receipt as Map)['amount']) ?? 0),
    );
    final number = '${_saved?['invoice_number'] ?? ''}';
    final deleteReceipts = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('حذف الفاتورة $number'),
        content: Text(
          receipts.isEmpty
              ? 'حذف فاتورة المبيعات نهائياً؟ ستعود كمياتها إلى المخزون ويتعدّل رصيد الزبون.'
              : 'مرتبط بهذه الفاتورة ${receipts.length} سند قبض بمبلغ ${_money(received)}. هل تريد حذف سندات القبض أيضاً؟\n'
                    'إذا اخترت «لا» تبقى سندات عادية للزبون غير مرتبطة بأي فاتورة.',
        ),
        actions: [
          if (receipts.isEmpty)
            FilledButton(
              key: const Key('sales-delete-confirm'),
              style: FilledButton.styleFrom(backgroundColor: _Wp.danger),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('حذف'),
            )
          else ...[
            FilledButton(
              key: const Key('sales-delete-with-receipts'),
              style: FilledButton.styleFrom(backgroundColor: _Wp.danger),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('نعم، احذف السندات'),
            ),
            OutlinedButton(
              key: const Key('sales-delete-keep-receipts'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('لا، احتفظ بالسندات'),
            ),
          ],
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );
    if (deleteReceipts == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final message = await _invoices.delete(
        id,
        deleteReceipts: deleteReceipts,
      );
      if (!mounted) return;
      _clearInvoice();
      _message(message);
      unawaited(_refreshParties());
    } catch (error) {
      _message('تعذر حذف فاتورة المبيعات: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The customers' balances after a save, a receipt or a delete.
  Future<void> _refreshParties() async {
    try {
      final parties = await _customerService.fetchWholesaleParties();
      if (!mounted) return;
      setState(
        () =>
            _parties = [...parties]
              ..sort((a, b) => _partyRank(a).compareTo(_partyRank(b))),
      );
    } catch (_) {
      // The old balances stay until the next refresh.
    }
  }

  static String _money(double value) => value.toStringAsFixed(2);
  static String _trim(double value) => value == value.roundToDouble()
      ? '${value.toInt()}'
      : double.parse(value.toStringAsFixed(4)).toString();
  static String _day(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// «حفظ وتسديد»: asks for the receipt first, then saves the invoice and its receipt
  /// together; «إلغاء» goes back to the invoice without saving anything.
  Future<void> _saveAndSettle() async {
    if (_readOnly || _saving) return;
    final problem = !_canReceipt
        ? 'لا تملك صلاحية إنشاء سند قبض.'
        : _customerId == null
        ? 'اختر زبوناً للفاتورة قبل تسجيل سند القبض.'
        : _lines.isEmpty
        ? 'أضف صنفاً واحداً على الأقل قبل الحفظ.'
        : null;
    if (problem != null) {
      _message(problem, error: true);
      return;
    }
    final editing = _editingId != null;
    final receipt = await showDialog<_Receipt>(
      context: context,
      builder: (context) => _ReceiptDialog(
        title: 'سند قبض للفاتورة ${_saved?['invoice_number'] ?? ''}'.trim(),
        amount: (_total - (editing ? _savedPaid : 0)).clamp(0, 1e15).toDouble(),
        saveLabel: editing ? 'حفظ التعديل والسند' : 'حفظ الفاتورة والسند',
      ),
    );
    if (receipt == null || !mounted) return;
    if (!editing) {
      await _save(paid: receipt.amount, method: receipt.method);
      return;
    }
    // An edited invoice is saved first; its new receipt is then added to it.
    final saved = await _save(keepOpen: true);
    if (saved == null || !mounted) return;
    await _settle(saved, receipt, startNew: true);
  }

  /// Adds or changes a receipt voucher on a saved invoice.
  Future<void> _settle(
    Map<String, dynamic> saved,
    _Receipt receipt, {
    bool startNew = false,
  }) async {
    setState(() => _saving = true);
    try {
      final invoice = await _invoices.settle(
        saved,
        amount: receipt.amount,
        method: receipt.method,
        notes: receipt.notes,
        paymentId: receipt.paymentId,
      );
      if (!mounted) return;
      if (startNew) {
        _clearInvoice();
      } else {
        _show(invoice);
      }
      _message(
        invoice['offline_pending'] == true
            ? 'حُفظ سند القبض على هذا الجهاز وسيُرسل ويُربط بالفاتورة عند عودة الاتصال.'
            : receipt.paymentId != null
            ? 'تم تعديل سند القبض المرتبط بالفاتورة.'
            : 'تم حفظ سند القبض وربطه بفاتورة المبيعات.',
      );
      unawaited(_refreshParties());
    } catch (error) {
      _message('تعذر حفظ سند القبض: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// «سندات القبض»: the saved invoice's receipts, to add one or change one.
  Future<void> _openReceipts() async {
    final invoice = _saved;
    final id = _savedId;
    if (invoice == null || id == null || _saving) return;
    final receipts = [
      for (final receipt in invoice['receipts'] as List? ?? const [])
        Map<String, dynamic>.from(receipt as Map),
    ];
    final remaining =
        ((SaleData.number(invoice['total']) ?? 0) -
                (SaleData.number(invoice['delivery_fee']) ?? 0) -
                receipts.fold<double>(
                  0,
                  (sum, receipt) =>
                      sum + (SaleData.number(receipt['amount']) ?? 0),
                ))
            .clamp(0, 1e15)
            .toDouble();
    final receipt = await showDialog<_Receipt>(
      context: context,
      builder: (context) => _ReceiptDialog(
        title: 'سندات القبض للفاتورة ${invoice['invoice_number'] ?? ''}',
        amount: remaining,
        saveLabel: 'حفظ السند',
        receipts: receipts,
      ),
    );
    if (receipt == null || !mounted) return;
    await _settle(invoice, receipt);
  }

  /// Saves the invoice; returns it when saved on the server. [keepOpen] leaves the
  /// screen as it is (the caller moves on).
  Future<Map<String, dynamic>?> _save({
    bool print = false,
    _Send? send,
    double paid = 0,
    String method = 'cash',
    bool keepOpen = false,
  }) async {
    if (_saving) return null;
    if (_readOnly) {
      if (send != null) {
        await _sendSaved(send);
      } else if (print) {
        await _printSaved();
      } else {
        await _unlock();
      }
      return null;
    }
    final problem = _customerId == null
        ? 'لا يمكن حفظ فاتورة المبيعات بدون اسم الزبون.'
        : _lines.isEmpty
        ? 'أضف مادة واحدة على الأقل إلى الفاتورة.'
        : _lines.any((line) => (SaleData.number(line['quantity']) ?? 0) <= 0)
        ? 'كمية كل صنف يجب أن تكون أكبر من صفر.'
        : _lines.any((line) => (SaleData.number(line['price']) ?? -1) < 0)
        ? 'أدخل سعر بيع صحيحاً لكل صنف.'
        : null;
    if (problem != null) {
      _message(problem, error: true);
      return null;
    }
    final editing = _editingId;
    if ((editing != null || _restoringId != null) &&
        ApiClient.offline.value &&
        !await ApiClient.reachServer(_branchId)) {
      _message(
        editing != null
            ? 'اتصل بالخادم لحفظ تعديل فاتورة المبيعات.'
            : 'اتصل بالخادم لاسترجاع الفاتورة المحذوفة برقمها.',
        error: true,
      );
      return null;
    }
    if (!mounted) return null;
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        'branch_id': _branchId,
        'customer_id': _customerId,
        'order_id': ?editing,
        if (editing == null) 'customer_order_id': ?_customerOrderId,
        if (editing == null) 'restore_order_id': ?_restoringId,
        'invoice_date': _day(_date),
        'items': [
          for (final line in _lines)
            {
              'product_id': line['product_id'],
              'quantity': SaleData.number(line['quantity']),
              'bonus': SaleData.number(line['bonus']) ?? 0,
              'price': double.parse(
                (SaleData.number(line['price']) ?? 0).toStringAsFixed(4),
              ),
              if (SaleData.number(line['cost']) != null)
                'cost': SaleData.number(line['cost']),
              'discount': SaleData.number(line['discount']) ?? 0,
              if (line['total_override'] != null) 'total': lineTotal(line),
            },
        ],
        'discount': _invoiceDiscount,
        'tax_percent': _rate,
        'paid_amount': double.parse(paid.toStringAsFixed(2)),
        'payment_method': method,
        'notes': _notes.text.trim(),
        // Used by the device's queue when it saves the invoice offline.
        'total_amount': _total,
      };
      final customerName = '${_customer?['name'] ?? ''}';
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
        customerName: customerName,
        probeWhenOffline: true,
      );
      if (!mounted) return null;
      if (result['success'] != true) {
        _message(
          '${result['message'] ?? 'تعذر حفظ الفاتورة. تأكد من البيانات وحاول مرة أخرى.'}',
          error: true,
        );
        return null;
      }
      var saved = Map<String, dynamic>.from(result['order'] as Map);
      final queued = result['queued'] == true;
      // Saved without internet: the device's copy prints the invoice's own total, the payment
      // and the customer's balances as the device works them out (the server sends them online).
      if (queued && editing == null) {
        saved = await _withOfflineBalance({...saved, 'total': _total});
      }
      // Made from a «طلبية»: back to the orders once the invoice is saved (and printed).
      final fromOrder = _customerOrderId != null && editing == null;
      unawaited(_refreshParties());
      if (keepOpen) return queued ? null : saved;
      _clearInvoice();
      _message(
        queued
            ? 'حُفظت فاتورة المبيعات على الجهاز دون إنترنت، وستُرسل تلقائياً عند عودة الاتصال.'
            : editing != null
            ? 'تم تعديل فاتورة المبيعات ${saved['invoice_number'] ?? ''} بنجاح وفتح فاتورة جديدة.'
            : 'تم حفظ فاتورة المبيعات ${saved['invoice_number'] ?? ''} بنجاح وفتح فاتورة جديدة.',
      );
      if (send != null) {
        await _sendSaved(
          send,
          id: queued ? null : SaleData.id(saved['id']),
          invoice: {
            ...saved,
            'customer_name': saved['customer_name'] ?? customerName,
            'items': saved['items'] ?? payload['items'],
          },
        );
      }
      if (print) {
        final id = queued ? null : SaleData.id(saved['id']);
        if (id != null) {
          await _printSaved(id: id);
        } else {
          await _printReceipt({
            ...saved,
            'customer_name': saved['customer_name'] ?? customerName,
            'items': saved['items'] ?? payload['items'],
          });
        }
      }
      if (fromOrder && mounted && widget.customerOrder != null) {
        await Navigator.of(context).maybePop(true);
      }
      return queued ? null : saved;
    } catch (error) {
      _message('تعذر حفظ فاتورة المبيعات: $error', error: true);
      return null;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Prints the saved invoice exactly as the web does: the server's PDF, on A4 or the
  /// thermal roll. Without the server, the device's receipt is printed instead.
  Future<void> _printSaved({int? id, bool thermal = false}) async {
    final orderId = id ?? _savedId;
    if (orderId == null) {
      _message('احفظ الفاتورة أولاً قبل الطباعة.', error: true);
      return;
    }
    final Uint8List bytes;
    final String paper;
    try {
      (bytes, paper) = await _invoices.pdf(orderId, thermal: thermal);
    } catch (_) {
      final saved = _saved;
      if (saved != null && SaleData.id(saved['id']) == orderId) {
        return _printReceipt(saved);
      }
      _message('تعذر تحميل الفاتورة للطباعة؛ تحقق من الاتصال.', error: true);
      return;
    }
    try {
      final print = widget.printPdf ?? _printPdf;
      await print(bytes, paper);
    } catch (error) {
      _message('تعذرت الطباعة: $error', error: true);
    }
  }

  /// Saves the invoice's PDF or sends it on WhatsApp, as the server prints it on A4.
  Future<void> _sendSaved(_Send send, {int? id, Map? invoice}) async {
    final shown = invoice ?? _saved;
    if (shown == null) {
      _message('احفظ الفاتورة أولاً.', error: true);
      return;
    }
    // A new invoice still on the device has no server id yet.
    final invoiceId = invoice != null ? id : (id ?? _savedId);
    Uint8List? bytes;
    if (invoiceId != null) {
      try {
        (bytes, _) = await _invoices.pdf(invoiceId);
      } catch (_) {
        bytes = null;
      }
    }
    try {
      // Without the server (offline): the device's own copy of the invoice.
      if (bytes == null) {
        final (order, items) = _receiptData(Map<String, dynamic>.from(shown));
        bytes = await ReceiptBuilder.build(
          order: order,
          items: items,
          cashierName: '${widget.user['name'] ?? ''}',
        );
      }
    } catch (error) {
      _message('تعذر تجهيز ملف PDF للفاتورة: $error', error: true);
      return;
    }
    final total = (SaleData.number(shown['total']) ?? 0).toStringAsFixed(2);
    final party = '${shown['customer_name'] ?? ''}'.trim();
    final number = '${shown['invoice_number'] ?? ''}'.trim();
    final message = send == _Send.whatsApp
        ? [
            'فاتورة مبيعات $number'.trim(),
            if (party.isNotEmpty) 'الزبون: $party',
            'الإجمالي: $total',
            'شكراً لتعاملكم معنا',
          ].join('\n')
        : null;
    try {
      final share = widget.sharePdf ?? InvoiceShare.share;
      await share(bytes, InvoiceShare.fileName(number), message: message);
    } catch (error) {
      _message(
        send == _Send.whatsApp
            ? 'تعذر إرسال الفاتورة عبر واتساب: $error'
            : 'تعذر حفظ ملف PDF: $error',
        error: true,
      );
    }
  }

  static Future<void> _printPdf(Uint8List bytes, String paper) =>
      PrinterRoutingService.instance.printPdf(
        role: paper == 'a4' ? PrintRole.report : PrintRole.receipt,
        bytes: bytes,
        format: switch (paper) {
          '80mm' => PdfPageFormat.roll80,
          '58mm' => PdfPageFormat.roll57,
          _ => PdfPageFormat.a4,
        },
        name: 'فاتورة مبيعات',
      );

  /// A new invoice queued on the device, with the customer's previous and new balance from the
  /// balance last read from the server and the customer's other sales still waiting to sync.
  Future<Map<String, dynamic>> _withOfflineBalance(
    Map<String, dynamic> order,
  ) async {
    var pending = const <Map<String, dynamic>>[];
    try {
      pending = await ApiClient.offlineStore?.pendingOperations() ?? pending;
    } catch (_) {
      // Without the outbox the balance starts from the last one read.
    }
    return OfflineBalance.fill(
      order,
      known: SaleData.number(_customer?['current_balance']),
      pending: pending,
    );
  }

  /// The invoice and its lines as the device's receipt prints them.
  (Map<String, dynamic>, List<Map<String, dynamic>>) _receiptData(
    Map<String, dynamic> invoice,
  ) {
    final names = {for (final p in _products) SaleData.id(p['id']): p['name']};
    return (
      {
        ...invoice,
        'collected_amount': invoice['paid_amount'],
        'store_name':
            widget.user['tenant']?['name'] ??
            widget.user['tenant_name'] ??
            'Wasla POS',
      },
      <Map<String, dynamic>>[
        for (final item in invoice['items'] as List? ?? [])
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
                ? (SaleData.number(item['total']) ?? lineTotal(item)) /
                      ((SaleData.number(item['quantity']) ?? 0) +
                          (SaleData.number(item['bonus']) ?? 0))
                : 0,
          },
      ],
    );
  }

  Future<void> _printReceipt(Map<String, dynamic> invoice) async {
    final (order, items) = _receiptData(invoice);
    try {
      await PrinterService.printReceipt(
        order: order,
        items: items,
        cashierName: '${widget.user['name'] ?? ''}',
      );
    } catch (error) {
      _message('تعذرت الطباعة: $error', error: true);
    }
  }

  /// «التكلفة والربح»: each line's cost and profit, as the web popup.
  void _openCost() {
    if (_lines.isEmpty) {
      _message('الفاتورة فارغة، لا توجد تكلفة لمراجعتها.', error: true);
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => _CostDialog(
        lines: _lines,
        rate: _rate,
        discount: _invoiceDiscount,
        tax: _tax,
        totalCost: _totalCost,
        profit: _profit,
      ),
    );
  }

  // ───────────────────────── Layout ─────────────────────────

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f3): () => _save(),
      const SingleActivator(LogicalKeyboardKey.f6): () => _save(print: true),
      const SingleActivator(LogicalKeyboardKey.f2, shift: true): _newInvoice,
      const SingleActivator(LogicalKeyboardKey.f4): _newInvoice,
      const SingleActivator(LogicalKeyboardKey.f7): _openSearch,
      const SingleActivator(LogicalKeyboardKey.f2): () => _prices(),
      const SingleActivator(LogicalKeyboardKey.f8): _openCustomer,
      const SingleActivator(LogicalKeyboardKey.f9): () =>
          _focus(_nameFocus, _name),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: _Wp.bg,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('تعذر تحميل الأصناف والزبائن: $_loadError'),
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
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _toolbar(),
                    if (_notice != null) _noticeBar(),
                    const SizedBox(height: 6),
                    _invoiceHeader(),
                    const SizedBox(height: 6),
                    Expanded(child: _table()),
                    if (_readOnly)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'الفاتورة للعرض فقط. اضغط «تعديل» بالأعلى لتفعيل البحث وإضافة الأصناف.',
                          style: TextStyle(
                            color: _Wp.warning,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    _summary(),
                    const SizedBox(height: 6),
                    _shortcuts(),
                  ],
                ),
              ),
      ),
    ),
  );

  BoxDecoration get _panel => BoxDecoration(
    color: Colors.white,
    border: Border.all(color: _Wp.border),
    borderRadius: BorderRadius.circular(8),
  );

  Widget _badge(String text, Color color, Color background) => Container(
    key: const Key('sales-status'),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );

  Widget _button(
    String label, {
    Key? key,
    IconData? icon,
    String? shortcut,
    VoidCallback? onPressed,
    Color foreground = _Wp.text,
    Color background = Colors.white,
    Color border = _Wp.borderStrong,
  }) => OutlinedButton(
    key: key,
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: foreground,
      backgroundColor: background,
      side: BorderSide(color: border),
      minimumSize: const Size(0, 34),
      maximumSize: const Size(double.infinity, 34),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      // From the theme, so the buttons keep the app's font.
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w700, fontSize: 13),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
        Text(label),
        if (shortcut != null) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              border: Border.all(color: foreground.withValues(alpha: .35)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              shortcut,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 10,
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _toolbar() {
    final saved = _savedId != null;
    final device = '${_saved?['created_device'] ?? ''}'.trim();
    final number = '${_saved?['invoice_number'] ?? ''}'.trim();
    final receipts = (_saved?['receipts'] as List?)?.length ?? 0;
    return Container(
      decoration: _panel,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: _Wp.primarySoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  color: _Wp.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'فاتورة مبيعات',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: _Wp.text,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_viewing != null)
                        _badge('محفوظة', _Wp.muted, const Color(0xFFEEF2F6))
                      else if (_restoringId != null)
                        _badge(
                          'استرجاع فاتورة محذوفة',
                          _Wp.primary,
                          _Wp.primarySoft,
                        )
                      else if (_editingId != null)
                        _badge('تعديل فاتورة', _Wp.warning, _Wp.warningSoft)
                      else
                        _badge('فاتورة جديدة', _Wp.success, _Wp.successSoft),
                    ],
                  ),
                  Text(
                    number.isNotEmpty
                        ? number
                        : _restoringNumber ?? 'يُرقَّم عند الحفظ',
                    key: const Key('sales-number'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  if (device.isNotEmpty)
                    Text(
                      'أُنشئت من: $device',
                      style: const TextStyle(fontSize: 11, color: _Wp.muted),
                    ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_canViewCost)
                _button(
                  'التكلفة والربح',
                  key: const Key('sales-cost'),
                  icon: Icons.bar_chart,
                  foreground: _Wp.primary,
                  background: _Wp.primarySoft,
                  border: const Color(0xFFC9DAFB),
                  onPressed: _lines.isEmpty ? null : _openCost,
                ),
              _tools(),
              _button(
                'السابقة',
                key: const Key('sales-previous'),
                icon: Icons.chevron_right,
                onPressed: _browse,
              ),
              _button(
                'التالية',
                key: const Key('sales-next'),
                icon: Icons.chevron_left,
                onPressed: () => _browse(next: true),
              ),
              _button(
                'استعلام',
                key: const Key('sales-search-invoices'),
                icon: Icons.search,
                shortcut: 'F7',
                onPressed: _openSearch,
              ),
              _button(
                'المحذوفات',
                key: const Key('sales-deleted'),
                icon: Icons.delete_outline,
                onPressed: _saving ? null : _openDeleted,
              ),
              if (_viewing != null)
                _button(
                  'تعديل',
                  key: const Key('sales-edit'),
                  icon: Icons.edit_note,
                  foreground: _Wp.warning,
                  background: _Wp.warningSoft,
                  border: const Color(0xFFF5D9A8),
                  onPressed: _unlock,
                ),
              if (saved && _saved?['deletable'] != false)
                _button(
                  'حذف',
                  key: const Key('sales-delete'),
                  icon: Icons.delete_outline,
                  foreground: _Wp.danger,
                  background: _Wp.dangerSoft,
                  border: const Color(0xFFF5C2C2),
                  onPressed: _saving ? null : _delete,
                ),
              _button(
                'جديد',
                key: const Key('sales-new'),
                icon: Icons.add_circle_outline,
                shortcut: 'Shift+F2',
                onPressed: _newInvoice,
              ),
              if (saved && _customerId != null)
                _button(
                  'سندات القبض ($receipts)',
                  key: const Key('sales-receipts'),
                  icon: Icons.receipt_outlined,
                  foreground: _Wp.success,
                  background: _Wp.successSoft,
                  border: const Color(0xFFB7E2D1),
                  onPressed: _saving ? null : _openReceipts,
                ),
              if (_canReceipt)
                _button(
                  _editingId != null ? 'حفظ التعديل وتسديد' : 'حفظ وتسديد',
                  key: const Key('sales-save-settle'),
                  icon: Icons.payments_outlined,
                  foreground: _Wp.success,
                  background: _Wp.successSoft,
                  border: const Color(0xFFB7E2D1),
                  onPressed: _readOnly || _saving ? null : _saveAndSettle,
                ),
              _button(
                _readOnly ? 'طباعة' : 'حفظ وطباعة',
                key: const Key('sales-save-print'),
                icon: Icons.print_outlined,
                shortcut: 'F6',
                onPressed: _saving ? null : () => _save(print: true),
              ),
              FilledButton(
                key: const Key('sales-save'),
                onPressed: _saving ? null : () => _save(),
                style: FilledButton.styleFrom(
                  backgroundColor: _Wp.success,
                  minimumSize: const Size(0, 34),
                  maximumSize: const Size(double.infinity, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _readOnly ? Icons.edit : Icons.check_circle_outline,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _readOnly
                          ? 'تعديل (F3)'
                          : _editingId != null
                          ? 'حفظ التعديل (F3)'
                          : 'حفظ الفاتورة (F3)',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// «أدوات»: the web menu's notes, printing of the saved invoice and its thermal copy.
  Widget _tools() => PopupMenuButton<String>(
    key: const Key('sales-tools'),
    tooltip: 'أدوات',
    onSelected: (value) => switch (value) {
      'notes' => _notesFocus.requestFocus(),
      'print' => _printSaved(),
      'thermal' => _printSaved(thermal: true),
      'pdf' => _save(send: _Send.pdf),
      'whatsapp' => _save(send: _Send.whatsApp),
      'deleted' => _openDeleted(),
      _ => null,
    },
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'notes',
        child: ListTile(
          dense: true,
          leading: Icon(Icons.chat_bubble_outline, size: 18),
          title: Text('ملاحظات الفاتورة'),
        ),
      ),
      if (_savedId != null) ...[
        const PopupMenuItem(
          value: 'print',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.print_outlined, size: 18),
            title: Text('طباعة الفاتورة المحفوظة'),
          ),
        ),
        const PopupMenuItem(
          value: 'thermal',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.receipt_long_outlined, size: 18),
            title: Text('طباعة حرارية (حجم نقطة البيع)'),
          ),
        ),
      ],
      // As on the web, the PDF and WhatsApp copies of the invoice live in «أدوات».
      if (_savedId != null || _lines.isNotEmpty) ...[
        PopupMenuItem(
          key: const Key('sales-pdf'),
          value: 'pdf',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            title: Text(_readOnly ? 'تحميل PDF' : 'حفظ وتحميل PDF'),
          ),
        ),
        PopupMenuItem(
          key: const Key('sales-whatsapp'),
          value: 'whatsapp',
          child: ListTile(
            dense: true,
            leading: const Icon(
              Icons.chat_outlined,
              size: 18,
              color: Color(0xFF128C4B),
            ),
            title: Text(
              _readOnly ? 'واتساب PDF' : 'حفظ وإرسال واتساب PDF',
              style: const TextStyle(color: Color(0xFF128C4B)),
            ),
          ),
        ),
      ],
    ],
    child: IgnorePointer(
      child: _button('أدوات', icon: Icons.expand_more, onPressed: () {}),
    ),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: _Wp.muted,
      ),
    ),
  );

  InputDecoration _input({String? hint}) => InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: const BorderSide(color: _Wp.borderStrong),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: const BorderSide(color: _Wp.borderStrong),
    ),
  );

  Widget _readBox(String text, {Key? key, IconData? icon}) => Container(
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: _Wp.surfaceAlt,
      border: Border.all(color: _Wp.borderStrong),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            key: key,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
          ),
        ),
        if (icon != null) Icon(icon, size: 16, color: const Color(0xFF94A3B8)),
      ],
    ),
  );

  Widget _invoiceHeader() {
    final balance = SaleData.number(_customer?['current_balance']);
    final number = '${_saved?['invoice_number'] ?? ''}'.trim();
    return Container(
      decoration: _panel,
      padding: const EdgeInsets.all(10),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          SizedBox(
            width: 170,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('رقم الفاتورة'),
                _readBox(
                  number.isNotEmpty
                      ? number
                      : _restoringNumber ?? 'يُرقَّم عند الحفظ',
                ),
              ],
            ),
          ),
          SizedBox(
            width: 170,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('التاريخ'),
                OutlinedButton.icon(
                  key: const Key('sales-date'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(34),
                    maximumSize: const Size.fromHeight(34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: _Wp.text,
                    side: const BorderSide(color: _Wp.borderStrong),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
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
                  icon: const Icon(Icons.calendar_month, size: 16),
                  label: Text(
                    _day(_date),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 340,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('الزبون / المورد'),
                IgnorePointer(ignoring: _readOnly, child: _customerPicker()),
              ],
            ),
          ),
          SizedBox(
            width: 180,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('الرصيد الحالي'),
                _readBox(
                  balance == null ? '—' : _money(balance),
                  key: const Key('sales-customer-balance'),
                  icon: Icons.account_balance_wallet_outlined,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The web «الزبون / المورد» search box; a tap or F8 opens the search window.
  CustomerPicker _customerPicker() => CustomerPicker(
    key: const Key('sales-customer'),
    customers: _parties,
    value: _customerId,
    placeholder: 'ابحث باسم الزبون أو المورد أو الهاتف...',
    onRefresh: _customerService.fetchWholesaleParties,
    onChanged: (value) => setState(() => _customerId = value),
    appearance: (name, chosen) => Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: chosen ? _Wp.successSoft : Colors.white,
        border: Border.all(
          color: chosen ? const Color(0xFFA7DCC6) : _Wp.borderStrong,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Icon(
            chosen ? Icons.person : Icons.person_search_outlined,
            size: 18,
            color: chosen ? _Wp.success : _Wp.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                color: chosen ? _Wp.text : _Wp.muted,
              ),
            ),
          ),
          if (chosen)
            const Text(
              'تغيير',
              style: TextStyle(
                fontSize: 11,
                color: _Wp.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    ),
  );

  List<(String, double?)> get _columns => [
    ('#', 44),
    ('رقم الصنف', 120),
    ('اسم الصنف', null),
    ('المخزون', 90),
    ('الكمية', 140),
    ('بونص', 100),
    ('سعر الوحدة', 130),
    if (_canViewCost) ('التكلفة', 100),
    ('المجموع', 130),
    ('حذف', 70),
  ];

  /// One table row laid out in the table's columns; a hidden cost column drops its cell.
  Widget _row(List<Widget?> cells) {
    final shown = [
      for (var i = 0; i < cells.length; i++)
        if (_canViewCost || i != 7) cells[i] ?? const SizedBox(),
    ];
    final columns = _columns;
    return Row(
      children: [
        for (var i = 0; i < columns.length; i++)
          columns[i].$2 == null
              ? Expanded(child: shown[i])
              : SizedBox(width: columns[i].$2, child: shown[i]),
      ],
    );
  }

  Widget _table() => Container(
    decoration: _panel,
    clipBehavior: Clip.antiAlias,
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: box.maxWidth < 1040 ? 1040 : box.maxWidth,
          height: box.maxHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: _Wp.navy,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  child: Row(
                    children: [
                      for (final (title, width) in _columns)
                        if (width == null)
                          Expanded(child: Text(title))
                        else
                          SizedBox(
                            width: width,
                            child: Text(title, textAlign: TextAlign.center),
                          ),
                    ],
                  ),
                ),
              ),
              // As on the web, the entry row follows the last line and the matches open under it.
              Expanded(
                child: ListView(
                  key: const Key('sales-lines'),
                  children: [
                    for (var index = 0; index < _lines.length; index++) ...[
                      _SalesLine(
                        key: ObjectKey(_lines[index]),
                        index: index,
                        line: _lines[index],
                        enabled: !_readOnly,
                        layout: _row,
                        onChanged: () => setState(() {}),
                        onRemove: () => setState(() => _lines.removeAt(index)),
                        onPrices: () => _prices(line: _lines[index]),
                        onLastPrice: () => _lastPrice(line: _lines[index]),
                        onMovement: () => _movement(_lines[index]),
                        onReplace: () => _replace(_lines[index]),
                      ),
                      const Divider(height: 1, color: Color(0xFF94A3B8)),
                    ],
                    _entryRow(),
                    if (_nameResults.isNotEmpty && !_readOnly)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: _resultsPanel(),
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

  /// The products matching the name typed in the entry row, as the web drop-up list.
  Widget _resultsPanel() {
    final results = _nameResults;
    return Container(
      key: const Key('sales-product-results'),
      constraints: const BoxConstraints(maxHeight: 260),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _Wp.borderStrong),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(blurRadius: 12, color: Color(0x22000000))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            color: _Wp.navy,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white, fontSize: 12),
              child: const Row(
                children: [
                  SizedBox(width: 120, child: Text('رقم الصنف')),
                  Expanded(child: Text('اسم الصنف')),
                  SizedBox(width: 100, child: Text('السعر')),
                  SizedBox(width: 90, child: Text('المخزون')),
                ],
              ),
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: results.length,
              itemBuilder: (context, index) {
                final product = results[index];
                return Material(
                  color: index == _highlight
                      ? _Wp.primarySoft
                      : Colors.transparent,
                  child: InkWell(
                    key: ValueKey('sales-product-${product['id']}'),
                    onTap: () => _choose(product),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 120,
                            child: Text(
                              '${product['product_number'] ?? product['id']}',
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${product['name']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 100,
                            child: Text(
                              _money(SaleData.number(product['price']) ?? 0),
                            ),
                          ),
                          SizedBox(
                            width: 90,
                            child: Text(
                              _money(
                                SaleData.number(product['stock_quantity']) ?? 0,
                              ),
                            ),
                          ),
                        ],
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

  Widget _entryField(
    TextEditingController controller,
    FocusNode focus, {
    required Key key,
    String? hint,
    ValueChanged<String>? onChanged,
    required ValueChanged<String> onSubmitted,
    bool numeric = true,
    TextDirection? direction,
    Widget? suffix,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: TextField(
      key: key,
      controller: controller,
      focusNode: focus,
      enabled: !_readOnly,
      textAlign: numeric ? TextAlign.center : TextAlign.start,
      textDirection: direction ?? (numeric ? TextDirection.ltr : null),
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
      decoration: suffix == null
          ? _input(hint: hint)
          : _input(hint: hint).copyWith(
              suffixIcon: suffix,
              suffixIconConstraints: const BoxConstraints(minHeight: 26),
            ),
      onTap: () => controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    ),
  );

  Widget _entryRow() {
    final stock = SaleData.number(_entryProduct?['stock_quantity']);
    final cost = SaleData.number(_entryProduct?['cost_price']);
    // Keyed: the results list appearing above must not take this row's place (and its focus).
    return Container(
      key: const Key('sales-entry-row'),
      color: _Wp.primarySoft,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: _row([
        IconButton(
          tooltip: 'إضافة صنف (F9)',
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          onPressed: _readOnly ? null : () => _focus(_nameFocus, _name),
          icon: const Icon(Icons.add, color: _Wp.primary),
        ),
        _entryField(
          _code,
          _codeFocus,
          key: const Key('sales-code'),
          hint: _readOnly ? 'اضغط تعديل أولاً' : 'الرقم أو الباركود',
          numeric: false,
          direction: TextDirection.ltr,
          onSubmitted: _submitCode,
        ),
        _entryField(
          _name,
          _nameFocus,
          suffix: Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: TextButton(
              key: const Key('sales-entry-prices'),
              onPressed: _entryProduct == null ? null : () => _prices(),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 26),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: const Color(0xFF4338CA),
                backgroundColor: const Color(0xFFEEF2FF),
                disabledForegroundColor: const Color(0x664338CA),
                disabledBackgroundColor: const Color(0x66EEF2FF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                  side: const BorderSide(color: Color(0xFFC7D2FE)),
                ),
              ),
              child: const Text(
                'الأسعار F2',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          key: const Key('sales-search'),
          hint: _readOnly
              ? 'اضغط تعديل أولاً للبحث عن صنف'
              : 'اسم الصنف ثم Enter...',
          numeric: false,
          onChanged: (value) => setState(() {
            _nameQuery = value;
            _highlight = 0;
            _entryProduct = null;
          }),
          onSubmitted: _submitName,
        ),
        Text(
          stock == null ? '—' : _money(stock),
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        _entryField(
          _quantity,
          _quantityFocus,
          key: const Key('sales-entry-quantity'),
          onChanged: (_) => _entryChanged(),
          onSubmitted: (_) => _focus(_bonusFocus, _bonus),
        ),
        _entryField(
          _bonus,
          _bonusFocus,
          key: const Key('sales-entry-bonus'),
          onSubmitted: (_) => _focus(_priceFocus, _price),
        ),
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.f8): () => _lastPrice(),
          },
          child: _entryField(
            _price,
            _priceFocus,
            key: const Key('sales-entry-price'),
            onChanged: (_) => _entryChanged(),
            onSubmitted: (_) => _focus(_entryTotalFocus, _entryTotal),
          ),
        ),
        Text(
          cost == null ? '—' : _money(cost),
          textAlign: TextAlign.center,
          style: const TextStyle(color: _Wp.muted, fontWeight: FontWeight.bold),
        ),
        _entryField(
          _entryTotal,
          _entryTotalFocus,
          key: const Key('sales-entry-total'),
          onChanged: _entryTotalChanged,
          onSubmitted: (_) => _addEntry(),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FilledButton(
            key: const Key('sales-entry-add'),
            onPressed: _entryProduct == null || _readOnly ? null : _addEntry,
            style: FilledButton.styleFrom(
              backgroundColor: _Wp.success,
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 34),
              maximumSize: const Size(double.infinity, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text(
              '+ إضافة',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _summary() {
    Widget cell(
      String label,
      Widget value, {
      Color? background,
      Color? labelColor,
      VoidCallback? onTap,
    }) {
      final content = Container(
        color: background,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: labelColor ?? _Wp.muted,
              ),
            ),
            const SizedBox(height: 2),
            value,
          ],
        ),
      );
      return onTap == null ? content : InkWell(onTap: onTap, child: content);
    }

    Text amount(String key, double value, {Color color = _Wp.text}) => Text(
      _money(value),
      key: ValueKey('sales-$key'),
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
    );
    Widget input(
      TextEditingController controller,
      Key key, {
      Color color = _Wp.text,
    }) => SizedBox(
      width: 90,
      height: 28,
      child: TextField(
        key: key,
        controller: controller,
        enabled: !_readOnly,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: TextStyle(color: color, fontWeight: FontWeight.w900),
        decoration: _input(hint: '0').copyWith(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 6,
          ),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
    final profitColor = _profit >= 0
        ? const Color(0xFF047857)
        : const Color(0xFFB91C1C);
    final balanceAfter = _balanceAfter;
    // The totals box is as tall as the summary cells beside it.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              decoration: _panel,
              clipBehavior: Clip.antiAlias,
              child: Wrap(
                children: [
                  cell(
                    'عدد الأصناف',
                    Text(
                      '${_lines.length}',
                      key: const ValueKey('sales-عدد الأصناف'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  cell(
                    'إجمالي الكمية',
                    amount('إجمالي الكمية', _totalQuantity),
                  ),
                  cell('إجمالي قبل الخصم', amount('إجمالي قبل الخصم', _gross)),
                  cell(
                    'خصم إضافي',
                    input(
                      _discount,
                      const Key('sales-discount'),
                      color: const Color(0xFFE11D48),
                    ),
                  ),
                  cell(
                    'الخصم الإجمالي',
                    amount(
                      'الخصم الإجمالي',
                      _totalDiscount,
                      color: const Color(0xFFB91C1C),
                    ),
                    background: const Color(0x99FFF1F2),
                    labelColor: const Color(0xFFB91C1C),
                  ),
                  if (_showTax) ...[
                    cell(
                      'نسبة الضريبة %',
                      input(_taxPercent, const Key('sales-tax-percent')),
                    ),
                    cell(
                      'قيمة الضريبة المضمنة',
                      amount('قيمة الضريبة المضمنة', _tax),
                    ),
                  ],
                  if (_canViewCost) ...[
                    cell(
                      'التكلفة',
                      amount(
                        'التكلفة',
                        _totalCost,
                        color: const Color(0xFF334155),
                      ),
                      onTap: _openCost,
                    ),
                    cell(
                      'الربح',
                      amount('الربح', _profit, color: profitColor),
                      labelColor: profitColor,
                      background: _profit >= 0
                          ? const Color(0x99ECFDF5)
                          : const Color(0x99FFF1F2),
                      onTap: _openCost,
                    ),
                  ],
                  cell(
                    'ملاحظات',
                    SizedBox(
                      width: 220,
                      height: 28,
                      child: TextField(
                        key: const Key('sales-notes'),
                        controller: _notes,
                        focusNode: _notesFocus,
                        enabled: !_readOnly,
                        maxLength: 2000,
                        decoration: _input(hint: 'اختياري...').copyWith(
                          counterText: '',
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 260,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: _Wp.navy,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'الإجمالي النهائي',
                        style: TextStyle(
                          color: Color(0xFFDBE4F3),
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      _money(_total),
                      key: const ValueKey('sales-الإجمالي'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (balanceAfter != null)
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'الرصيد بعد الفاتورة',
                          style: TextStyle(
                            color: Color(0xFFDBE4F3),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        _money(balanceAfter),
                        key: const ValueKey('sales-الرصيد بعد الفاتورة'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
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

  /// The web page's keyboard shortcuts strip.
  Widget _shortcuts() {
    Widget key(String keys, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: _Wp.navySoft,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            keys,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _Wp.navy,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.help_outline, size: 15, color: Color(0xFFCBD5E1)),
              SizedBox(width: 4),
              Text(
                'اختصارات لوحة المفاتيح',
                style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
              ),
            ],
          ),
          key('Enter', 'اختيار / إضافة'),
          key('↑ ↓', 'التنقل بين النتائج'),
          key('F3', 'حفظ'),
          key('F6', 'حفظ وطباعة / طباعة المحفوظة'),
          key('Shift+F2', 'جديد'),
          key('F2', 'الأسعار'),
          key('F7', 'استعلام'),
          key('F8', 'سعر الزبون السابق / الزبون'),
          key('F9', 'الصنف'),
          key('Esc', 'إغلاق'),
        ],
      ),
    );
  }
}

/// A receipt voucher typed in [_ReceiptDialog]: new, or [paymentId]'s receipt changed.
class _Receipt {
  const _Receipt(this.amount, this.method, this.notes, [this.paymentId]);

  final double amount;
  final String method;
  final String notes;
  final int? paymentId;
}

/// «سند قبض»: the amount, method and notes of a receipt voucher; with [receipts], the
/// invoice's receipts are listed above it and one can be picked to change it.
class _ReceiptDialog extends StatefulWidget {
  const _ReceiptDialog({
    required this.title,
    required this.amount,
    required this.saveLabel,
    this.receipts = const [],
  });

  final String title;
  final double amount;
  final String saveLabel;
  final List<Map<String, dynamic>> receipts;

  @override
  State<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends State<_ReceiptDialog> {
  late final _amount = TextEditingController(
    text: widget.amount.toStringAsFixed(2),
  );
  final _notes = TextEditingController();
  String _method = 'cash';
  int? _paymentId;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _pick(Map<String, dynamic>? receipt) => setState(() {
    _paymentId = SaleData.id(receipt?['id']);
    _amount.text =
        (receipt == null
                ? widget.amount
                : SaleData.number(receipt['amount']) ?? 0)
            .toStringAsFixed(2);
    _method = _methods.containsKey(receipt?['payment_method'])
        ? '${receipt!['payment_method']}'
        : 'cash';
    _notes.text = receipt == null ? '' : '${receipt['notes'] ?? ''}';
  });

  void _submit() {
    final amount = SaleData.number(_amount.text);
    if (amount == null || amount <= 0) return;
    Navigator.pop(context, _Receipt(amount, _method, _notes.text, _paymentId));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.receipts.isNotEmpty) ...[
              for (final (index, receipt) in widget.receipts.indexed)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  color:
                      _paymentId != null &&
                          SaleData.id(receipt['id']) == _paymentId
                      ? _Wp.warningSoft
                      : null,
                  child: ListTile(
                    key: ValueKey(
                      'sales-receipt-${receipt['id'] ?? 'pending-$index'}',
                    ),
                    dense: true,
                    // One not sent yet has no number to change it by.
                    onTap: receipt['offline_pending'] == true
                        ? null
                        : () => _pick(receipt),
                    leading: const Icon(Icons.receipt_outlined),
                    title: Text(
                      receipt['offline_pending'] == true
                          ? 'سند قبض بانتظار الترحيل'
                          : 'تعديل سند القبض ${receipt['voucher_number'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${receipt['payment_date'] ?? ''} · ${_methods[receipt['payment_method']] ?? ''}',
                    ),
                    trailing: Text(
                      (SaleData.number(receipt['amount']) ?? 0).toStringAsFixed(
                        2,
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              if (_paymentId != null)
                TextButton.icon(
                  onPressed: () => _pick(null),
                  icon: const Icon(Icons.add),
                  label: const Text('سند قبض جديد'),
                ),
              const Divider(),
            ],
            Text(
              _paymentId == null ? 'سند قبض جديد' : 'تعديل السند المحدد',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('sales-settle-amount'),
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'مبلغ السند'),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('method-$_paymentId'),
              initialValue: _method,
              decoration: const InputDecoration(labelText: 'طريقة الدفع'),
              items: [
                for (final MapEntry(:key, :value) in _methods.entries)
                  DropdownMenuItem(value: key, child: Text(value)),
              ],
              onChanged: (value) => setState(() => _method = value!),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      FilledButton(
        key: const Key('sales-settle-save'),
        onPressed: _submit,
        child: Text(widget.saveLabel),
      ),
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
    ],
  );
}

/// «تحليل التكلفة والربح»: each line's sale, cost and profit, the tax taken out.
class _CostDialog extends StatelessWidget {
  const _CostDialog({
    required this.lines,
    required this.rate,
    required this.discount,
    required this.tax,
    required this.totalCost,
    required this.profit,
  });

  final List<Map<String, dynamic>> lines;
  final double rate, discount, tax, totalCost, profit;

  @override
  Widget build(BuildContext context) {
    final divisor = 1 + rate / 100;
    String money(double value) => value.toStringAsFixed(2);
    Widget cell(String text, {bool bold = false, Color? color, int flex = 2}) =>
        Expanded(
          flex: flex,
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              color: color,
              fontSize: 12,
            ),
          ),
        );
    return Dialog(
      child: SizedBox(
        width: 820,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'تحليل التكلفة والربح',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Container(
              color: const Color(0xFFF1F5F9),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              child: Row(
                children: [
                  cell('الصنف', bold: true, flex: 4),
                  cell('الكمية', bold: true),
                  cell('بونص', bold: true),
                  cell('سعر البيع', bold: true),
                  cell('تكلفة الوحدة', bold: true),
                  cell('المجموع', bold: true),
                  if (rate > 0) cell('بدون ضريبة', bold: true),
                  cell('إجمالي التكلفة', bold: true),
                  cell('الربح', bold: true),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final line in lines)
                    Builder(
                      builder: (context) {
                        final total = _SalesInvoiceScreenState.lineTotal(line);
                        final net = total / divisor;
                        final cost = _SalesInvoiceScreenState.lineCost(line);
                        final lineProfit = net - cost;
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 6,
                            horizontal: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 4,
                                child: Text(
                                  '${line['name']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              cell(
                                money(SaleData.number(line['quantity']) ?? 0),
                              ),
                              cell(money(SaleData.number(line['bonus']) ?? 0)),
                              cell(money(SaleData.number(line['price']) ?? 0)),
                              cell(money(SaleData.number(line['cost']) ?? 0)),
                              cell(money(total)),
                              if (rate > 0) cell(money(net)),
                              cell(money(cost), color: const Color(0xFFBE123C)),
                              cell(
                                money(lineProfit),
                                bold: true,
                                color: lineProfit >= 0
                                    ? const Color(0xFF047857)
                                    : const Color(0xFFBE123C),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 24,
                runSpacing: 6,
                children: [
                  Text('إجمالي التكلفة: ${money(totalCost)}'),
                  if (discount > 0) Text('− خصم إضافي: ${money(discount)}'),
                  if (tax > 0) Text('الضريبة المضمنة (للعلم): ${money(tax)}'),
                  Text(
                    'صافي الربح: ${money(profit)}',
                    key: const Key('sales-cost-profit'),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: profit >= 0
                          ? const Color(0xFF047857)
                          : const Color(0xFFBE123C),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «استعلام عن فواتير المبيعات السابقة»: the newest invoices, narrowed as you type.
class _InvoiceSearchDialog extends StatefulWidget {
  const _InvoiceSearchDialog({required this.search});

  final Future<List<Map<String, dynamic>>> Function(String query) search;

  @override
  State<_InvoiceSearchDialog> createState() => _InvoiceSearchDialogState();
}

class _InvoiceSearchDialogState extends State<_InvoiceSearchDialog> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await widget.search(_query.text);
      if (!mounted || request != _request) return;
      setState(() {
        _results = results;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = 'تعذر البحث في فواتير المبيعات: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 760,
      height: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'استعلام عن فواتير المبيعات السابقة',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'اختر فاتورة من النتائج لفتحها في شاشة المبيعات.',
                        style: TextStyle(fontSize: 12, color: _Wp.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'إغلاق',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('sales-invoice-search-input'),
                    controller: _query,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'ابحث برقم الفاتورة أو اسم الزبون أو هاتفه',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 250),
                        _run,
                      );
                    },
                    onSubmitted: (_) {
                      if (_results.isNotEmpty) {
                        Navigator.pop(context, _results.first['id'] as int);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _results.isEmpty
                      ? null
                      : () =>
                            Navigator.pop(context, _results.first['id'] as int),
                  child: const Text('فتح المطابقة الأولى'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _results.isEmpty
                ? const Center(child: Text('لا توجد فواتير مطابقة للبحث.'))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Text(
                        'أحدث ${_results.length} فاتورة (حتى 100 نتيجة)',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: _Wp.muted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final invoice in _results)
                        Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            key: ValueKey(
                              'sales-invoice-result-${invoice['id']}',
                            ),
                            onTap: () =>
                                Navigator.pop(context, invoice['id'] as int),
                            title: Text(
                              '${invoice['invoice_number'] ?? ''} · ${invoice['customer_name'] ?? 'زبون عام'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              '${invoice['invoice_date'] ?? '—'} · ${invoice['branch_name'] ?? '—'}'
                              '${invoice['type'] == 'pos' ? ' · نقطة بيع' : ''}',
                            ),
                            trailing: Text(
                              'الإجمالي: ${(SaleData.number(invoice['total']) ?? 0).toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
  );
}

/// One invoice line as the web table: number, name, stock, quantity with ▲▼, bonus, unit
/// price, cost and the line total (a typed total is kept, as the web does).
class _SalesLine extends StatefulWidget {
  const _SalesLine({
    super.key,
    required this.index,
    required this.line,
    required this.enabled,
    required this.layout,
    required this.onChanged,
    required this.onRemove,
    required this.onPrices,
    required this.onLastPrice,
    required this.onMovement,
    required this.onReplace,
  });

  final int index;
  final Map<String, dynamic> line;
  final bool enabled;
  final Widget Function(List<Widget?> cells) layout;
  final VoidCallback onChanged, onRemove;

  /// The web's «$», F8 in the price, «حركة الصنف» and «استبدال الصنف».
  final VoidCallback onPrices, onLastPrice, onMovement, onReplace;

  @override
  State<_SalesLine> createState() => _SalesLineState();
}

class _SalesLineState extends State<_SalesLine> {
  late final _fields = {
    for (final key in ['quantity', 'bonus', 'price'])
      key: TextEditingController(text: _format(widget.line[key])),
    'total': TextEditingController(
      text: _SalesInvoiceScreenState.lineTotal(widget.line).toStringAsFixed(2),
    ),
  };
  final _totalFocus = FocusNode();

  static String _format(Object? value) {
    final number = SaleData.number(value) ?? 0;
    return number == number.roundToDouble()
        ? '${number.toInt()}'
        : double.parse(number.toStringAsFixed(4)).toString();
  }

  @override
  void didUpdateWidget(covariant _SalesLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    for (final key in ['quantity', 'bonus', 'price']) {
      final field = _fields[key]!;
      if (SaleData.number(field.text) != SaleData.number(widget.line[key])) {
        field.text = _format(widget.line[key]);
      }
    }
    if (!_totalFocus.hasFocus) {
      _fields['total']!.text = _SalesInvoiceScreenState.lineTotal(widget.line)
          .toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    _totalFocus.dispose();
    super.dispose();
  }

  void _set(String key, String value) {
    if (key == 'total') {
      final total = SaleData.number(value);
      if (total == null || total < 0) return;
      widget.line['total_override'] = total;
    } else {
      widget.line[key] = SaleData.number(value) ?? 0.0;
      // A new quantity or price prices the line again.
      if (key != 'bonus') widget.line.remove('total_override');
    }
    widget.onChanged();
  }

  void _step(double by) {
    final quantity = (SaleData.number(widget.line['quantity']) ?? 0) + by;
    if (quantity <= 0) return;
    widget.line['quantity'] = quantity;
    widget.line.remove('total_override');
    widget.onChanged();
  }

  Widget _field(String key, {FocusNode? focus, bool shaded = false}) =>
      Container(
        color: shaded ? const Color(0xFFF8FAFC) : null,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: TextField(
          key: ValueKey('sales-line-${widget.line['product_id']}-$key'),
          controller: _fields[key],
          focusNode: focus,
          enabled: widget.enabled,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 8,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
          ),
          onChanged: (value) => _set(key, value),
        ),
      );

  /// A small link under the line's name, as the web's «حركة الصنف» and «استبدال الصنف».
  Widget _link(
    String text, {
    required String key,
    required Color color,
    required VoidCallback onTap,
    IconData? icon,
  }) => Tooltip(
    message: icon == null ? text : 'سجل الأسعار والتكلفة',
    child: InkWell(
      key: ValueKey('sales-line-${widget.line['product_id']}-$key'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: icon != null
            ? Icon(icon, size: 17, color: color)
            : Text(
                text,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final stock = SaleData.number(widget.line['stock']);
    final cost = SaleData.number(widget.line['cost']);
    const cellText = TextStyle(fontWeight: FontWeight.bold, fontSize: 13);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: widget.layout([
        Text(
          '${widget.index + 1}',
          textAlign: TextAlign.center,
          style: cellText,
        ),
        Text(
          '${widget.line['product_number'] ?? widget.line['product_id']}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.line['name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
              _link(
                'سجل الأسعار',
                key: 'prices',
                icon: Icons.attach_money,
                color: const Color(0xFF4338CA),
                onTap: widget.onPrices,
              ),
              _link(
                'حركة الصنف',
                key: 'movement',
                color: _Wp.primary,
                onTap: widget.onMovement,
              ),
              if (widget.enabled)
                _link(
                  'استبدال الصنف',
                  key: 'replace',
                  color: _Wp.warning,
                  onTap: widget.onReplace,
                ),
            ],
          ),
        ),
        Text(
          stock == null ? '—' : stock.toStringAsFixed(2),
          textAlign: TextAlign.center,
          style: cellText,
        ),
        Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  key: ValueKey('sales-line-${widget.line['product_id']}-up'),
                  onTap: widget.enabled ? () => _step(1) : null,
                  child: const Icon(Icons.arrow_drop_up, size: 20),
                ),
                InkWell(
                  onTap: widget.enabled ? () => _step(-1) : null,
                  child: const Icon(Icons.arrow_drop_down, size: 20),
                ),
              ],
            ),
            Expanded(child: _field('quantity')),
          ],
        ),
        _field('bonus'),
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.f8): widget.onLastPrice,
          },
          child: _field('price'),
        ),
        Text(
          cost == null ? '—' : cost.toStringAsFixed(2),
          textAlign: TextAlign.center,
          style: const TextStyle(color: _Wp.muted, fontWeight: FontWeight.bold),
        ),
        _field('total', focus: _totalFocus, shaded: true),
        IconButton(
          tooltip: 'حذف السطر',
          onPressed: widget.enabled ? widget.onRemove : null,
          icon: const Icon(Icons.delete_outline, color: Color(0xFFE11D48)),
        ),
      ]),
    );
  }
}

/// What «واتساب» and «PDF» do with the saved invoice.
enum _Send { whatsApp, pdf }
