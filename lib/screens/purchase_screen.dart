import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';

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
import '../services/purchase_service.dart';
import '../services/wholesale_service.dart';
import '../widgets/customer_picker.dart';

/// «فاتورة مشتريات» laid out as the web purchases page: a toolbar with the invoice's state and
/// actions, a header with the number, date, supplier and its balance, the items table with its
/// entry row at the bottom, and the totals bar with the final total.
/// Saved invoices are browsed with «السابقة/التالية» or «استعلام», edited after «تعديل» and
/// deleted (online only). A new invoice saved without a connection waits on the device.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({
    super.key,
    required this.user,
    this.purchases,
    this.products,
    this.customers,
    this.printPdf,
    this.sharePdf,
    this.openPurchase,
  });

  final Map<String, dynamic> user;

  /// A saved purchase invoice to open ready for editing (a report row tapped).
  final Map<String, dynamic>? openPurchase;
  final PurchaseService? purchases;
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
  State<PurchaseScreen> createState() => _PurchaseScreenState();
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

class _PurchaseScreenState extends State<PurchaseScreen> {
  late final _purchases = widget.purchases ?? PurchaseService();
  late final _productService = widget.products ?? WholesaleService();
  late final _customerService = widget.customers ?? CustomerService();
  late final CheckoutService _checkout;

  final _reference = TextEditingController();
  final _discount = TextEditingController();
  final _notes = TextEditingController();
  final _notesFocus = FocusNode();

  // The entry row at the bottom of the table, as on the web.
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _bonus = TextEditingController(text: '0');
  final _cost = TextEditingController();
  final _entryTotal = TextEditingController();
  final _codeFocus = FocusNode();
  final _nameFocus = FocusNode();
  final _quantityFocus = FocusNode();
  final _bonusFocus = FocusNode();
  final _costFocus = FocusNode();
  final _entryTotalFocus = FocusNode();
  Map<String, dynamic>? _entryProduct;
  String _nameQuery = '';
  int _highlight = 0;

  List<Map<String, dynamic>> _products = [];
  ProductCatalog _catalog = ProductCatalog(const []);
  List<dynamic> _parties = [];
  final List<Map<String, dynamic>> _lines = [];
  int? _supplierId;
  DateTime _date = DateTime.now();
  bool _discountPercent = false;
  bool _loading = true, _saving = false;
  String? _loadError;

  /// The saved invoice on screen: read-only until «تعديل» sets [_editingId].
  Map<String, dynamic>? _viewing;
  int? _editingId;

  /// What was paid on the saved invoice on screen.
  double _savedPaid = 0;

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
    _nameFocus.onKeyEvent = _resultKeys;
    unawaited(_load());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    for (final controller in [
      _reference,
      _discount,
      _notes,
      _code,
      _name,
      _quantity,
      _bonus,
      _cost,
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
      _costFocus,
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
      final open = widget.openPurchase;
      if (open != null && _viewing == null && _editingId == null) {
        _show(open);
        // The same checks as «تعديل»: a purchase that cannot be edited stays open to read.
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

  static int _partyRank(dynamic party) => switch ('${(party as Map)['type']}') {
    'supplier' => 0,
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
      key: const Key('purchase-notice'),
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

  static double lineTotal(Map line) {
    final quantity = SaleData.number(line['quantity']) ?? 0;
    final price = SaleData.number(line['price']) ?? 0;
    final discount = SaleData.number(line['discount']) ?? 0;
    final total = price * quantity - discount;
    return total < 0 ? 0 : double.parse(total.toStringAsFixed(2));
  }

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
  double get _invoiceDiscount {
    final value = (SaleData.number(_discount.text) ?? 0).clamp(0, 1e12);
    final discount = _discountPercent ? _subtotal * value / 100 : value;
    return double.parse(discount.clamp(0, _subtotal).toStringAsFixed(2));
  }

  double get _total =>
      double.parse((_subtotal - _invoiceDiscount).toStringAsFixed(2));
  double get _totalDiscount =>
      (_gross - _subtotal).clamp(0, double.infinity) + _invoiceDiscount;
  double get _remaining => _total - _savedPaid;

  Map? get _supplier => _parties
      .whereType<Map>()
      .where((party) => SaleData.id(party['id']) == _supplierId)
      .firstOrNull;

  bool _editableOrWarn() {
    if (!_readOnly) return true;
    _message('اضغط «تعديل» أولاً لتغيير فاتورة محفوظة.', error: true);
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

  /// Puts a product in the entry row at its cost, ready for its quantity.
  void _choose(Map<String, dynamic> product) {
    if (!_editableOrWarn()) return;
    final cost = SaleData.number(product['cost_price']) ?? 0;
    setState(() {
      _entryProduct = product;
      _code.text = '${product['product_number'] ?? product['id']}';
      _name.text = '${product['name'] ?? ''}';
      _nameQuery = '';
      _highlight = 0;
      _quantity.text = '1';
      _bonus.text = '0';
      _cost.text = _money(cost);
      _entryTotal.text = _money(cost);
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
    final cost = SaleData.number(_cost.text) ?? 0;
    _entryTotal.text = _money((quantity * cost).clamp(0, double.infinity));
  });

  /// Typing the line's total sets its cost: total ÷ quantity, as the web row does.
  void _entryTotalChanged(String value) {
    final total = SaleData.number(value);
    final quantity = SaleData.number(_quantity.text) ?? 0;
    if (total == null || total < 0 || quantity <= 0) return;
    setState(() => _cost.text = _trim(total / quantity));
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
    final cost = SaleData.number(_cost.text);
    final bonus = SaleData.number(_bonus.text.isEmpty ? '0' : _bonus.text);
    if (quantity == null || cost == null || quantity <= 0 || cost < 0) {
      _message('تحقق من الكمية وسعر التكلفة.', error: true);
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
        'quantity': double.parse(quantity.toStringAsFixed(2)),
        'bonus': double.parse(bonus.toStringAsFixed(2)),
        'price': cost,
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
    _cost.clear();
    _entryTotal.clear();
  }

  // ───────────────────────── Invoices ─────────────────────────

  void _clearInvoice() {
    setState(() {
      _lines.clear();
      _viewing = null;
      _editingId = null;
      _supplierId = null;
      _savedPaid = 0;
      _date = DateTime.now();
      _discountPercent = false;
      for (final controller in [_reference, _discount, _notes]) {
        controller.clear();
      }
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

  /// «السابقة»/«التالية» walk saved invoices; «استعلام» opens one by its id.
  Future<void> _browse({bool next = false, String? search}) async {
    if (_saving) return;
    final current = _savedId;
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

  /// «استعلام عن فواتير المشتريات السابقة», as the web dialog.
  Future<void> _openSearch() async {
    if (_saving) return;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => _PurchaseSearchDialog(
        search: (query) => _purchases.search(_branchId, query),
      ),
    );
    if (picked == null || !mounted) return;
    await _browse(search: '$picked');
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
      _discountPercent = false;
      _savedPaid = SaleData.number(purchase['paid_amount']) ?? 0;
      _notes.text = '${purchase['notes'] ?? ''}';
      _clearEntry();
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
              'stock': SaleData.number(item['stock']),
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

  /// «حذف»: as the web, the stock comes back out and the supplier's balance is corrected.
  Future<void> _delete() async {
    final id = _savedId;
    if (id == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الفاتورة'),
        content: const Text(
          'حذف فاتورة المشتريات نهائياً؟ ستُسحب كمياتها من المخزون وتُحذف سندات الصرف المرتبطة بها ويتعدّل رصيد المورد.',
        ),
        actions: [
          FilledButton(
            key: const Key('purchase-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: _Wp.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
          OutlinedButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final message = await _purchases.delete(id);
      if (!mounted) return;
      _clearInvoice();
      _message(message);
    } catch (error) {
      _message('تعذر حذف فاتورة المشتريات: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _money(double value) => value.toStringAsFixed(2);
  static String _trim(double value) => value == value.roundToDouble()
      ? '${value.toInt()}'
      : double.parse(value.toStringAsFixed(4)).toString();
  static String _day(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// «حفظ وتسديد»: the amount paid now becomes a payment voucher on the new invoice.
  Future<void> _saveAndSettle() async {
    if (_readOnly || _saving) return;
    if (_editingId != null) {
      _message(
        'سدّد فاتورة محفوظة من سندات الصرف؛ «حفظ وتسديد» للفواتير الجديدة.',
        error: true,
      );
      return;
    }
    final payment = await showDialog<(double, String)>(
      context: context,
      builder: (context) =>
          _SettlementDialog(number: _reference.text.trim(), total: _total),
    );
    if (payment == null || !mounted) return;
    await _save(paid: payment.$1, method: payment.$2);
  }

  Future<void> _save({
    bool print = false,
    _Send? send,
    double paid = 0,
    String method = 'cash',
  }) async {
    if (_saving) return;
    if (_readOnly) {
      if (send != null) return _sendSaved(send);
      if (print) return _printSaved();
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
              'price': double.parse(
                (SaleData.number(line['price']) ?? 0).toStringAsFixed(4),
              ),
              'discount': SaleData.number(line['discount']) ?? 0,
            },
        ],
        'discount': (SaleData.number(_discount.text) ?? 0).clamp(0, 1e12),
        'discount_type': _discountPercent ? 'percentage' : 'fixed',
        'paid_amount': double.parse(paid.toStringAsFixed(2)),
        'payment_method': method,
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
      if (send != null) {
        await _sendSaved(
          send,
          id: queued ? null : SaleData.id(saved['id']),
          invoice: {
            ...saved,
            'supplier_name': saved['supplier_name'] ?? supplierName,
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
            'supplier_name': saved['supplier_name'] ?? supplierName,
            'items': saved['items'] ?? payload['items'],
          });
        }
      }
    } catch (error) {
      _message('تعذر حفظ فاتورة المشتريات: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Prints the saved invoice exactly as the web does: the server's PDF, on A4 or the
  /// thermal roll. Without the server, the device's receipt is printed instead.
  Future<void> _printSaved({int? id, bool thermal = false}) async {
    final purchaseId = id ?? _savedId;
    if (purchaseId == null) {
      _message('احفظ الفاتورة أولاً قبل الطباعة.', error: true);
      return;
    }
    final Uint8List bytes;
    final String paper;
    try {
      (bytes, paper) = await _purchases.pdf(purchaseId, thermal: thermal);
    } catch (_) {
      final viewing = _viewing;
      if (viewing != null && SaleData.id(viewing['id']) == purchaseId) {
        return _printReceipt(viewing);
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
    final shown = invoice ?? _viewing;
    if (shown == null) {
      _message('احفظ الفاتورة أولاً.', error: true);
      return;
    }
    // A new invoice still on the device has no server id yet.
    final invoiceId = invoice != null ? id : (id ?? _savedId);
    Uint8List? bytes;
    if (invoiceId != null) {
      try {
        (bytes, _) = await _purchases.pdf(invoiceId);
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
    final party = '${shown['supplier_name'] ?? ''}'.trim();
    final number =
        '${shown['reference_number'] ?? shown['invoice_number'] ?? ''}'.trim();
    final message = send == _Send.whatsApp
        ? [
            'فاتورة مشتريات $number'.trim(),
            if (party.isNotEmpty) 'المورد: $party',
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
        name: 'فاتورة مشتريات',
      );

  /// The invoice and its lines as the device's receipt prints them.
  (Map<String, dynamic>, List<Map<String, dynamic>>) _receiptData(
    Map<String, dynamic> purchase,
  ) {
    final names = {for (final p in _products) SaleData.id(p['id']): p['name']};
    return (
      {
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
      <Map<String, dynamic>>[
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
    );
  }

  Future<void> _printReceipt(Map<String, dynamic> purchase) async {
    final (order, items) = _receiptData(purchase);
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

  // ───────────────────────── Layout ─────────────────────────

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f3): () => _save(),
      const SingleActivator(LogicalKeyboardKey.f6): () => _save(print: true),
      const SingleActivator(LogicalKeyboardKey.f2, shift: true): _newInvoice,
      const SingleActivator(LogicalKeyboardKey.f4): _newInvoice,
      const SingleActivator(LogicalKeyboardKey.f7): _openSearch,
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
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _toolbar(),
                    if (_notice != null) _noticeBar(),
                    const SizedBox(height: 8),
                    _invoiceHeader(),
                    const SizedBox(height: 8),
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
                    const SizedBox(height: 8),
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
    borderRadius: BorderRadius.circular(12),
  );

  Widget _badge(String text, Color color, Color background) => Container(
    key: const Key('purchase-status'),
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
      minimumSize: const Size(0, 38),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      // From the theme, so the buttons keep the app's font.
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w700, fontSize: 13),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 17), const SizedBox(width: 6)],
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
    final device = '${_viewing?['created_device'] ?? ''}'.trim();
    final number = _reference.text.trim().isNotEmpty
        ? _reference.text.trim()
        : saved
        ? '#$_savedId'
        : 'يُرقَّم عند الحفظ';
    return Container(
      decoration: _panel,
      padding: const EdgeInsets.all(10),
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
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _Wp.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.shopping_bag_outlined,
                  color: _Wp.primary,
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
                        'فاتورة مشتريات',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: _Wp.text,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_viewing != null)
                        _badge('محفوظة', _Wp.muted, const Color(0xFFEEF2F6))
                      else if (_editingId != null)
                        _badge('تعديل فاتورة', _Wp.warning, _Wp.warningSoft)
                      else
                        _badge('فاتورة جديدة', _Wp.success, _Wp.successSoft),
                    ],
                  ),
                  Text(
                    number,
                    key: const Key('purchase-number'),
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
              _tools(),
              _button(
                'السابقة',
                key: const Key('purchase-previous'),
                icon: Icons.chevron_right,
                onPressed: _browse,
              ),
              _button(
                'التالية',
                key: const Key('purchase-next'),
                icon: Icons.chevron_left,
                onPressed: () => _browse(next: true),
              ),
              _button(
                'استعلام',
                key: const Key('purchase-search-invoices'),
                icon: Icons.search,
                shortcut: 'F7',
                onPressed: _openSearch,
              ),
              if (_viewing != null)
                _button(
                  'تعديل',
                  key: const Key('purchase-edit'),
                  icon: Icons.edit_note,
                  foreground: _Wp.warning,
                  background: _Wp.warningSoft,
                  border: const Color(0xFFF5D9A8),
                  onPressed: _unlock,
                ),
              if (saved)
                _button(
                  'حذف',
                  key: const Key('purchase-delete'),
                  icon: Icons.delete_outline,
                  foreground: _Wp.danger,
                  background: _Wp.dangerSoft,
                  border: const Color(0xFFF5C2C2),
                  onPressed: _saving ? null : _delete,
                ),
              _button(
                'جديد',
                key: const Key('purchase-new'),
                icon: Icons.add_circle_outline,
                shortcut: 'Shift+F2',
                onPressed: _newInvoice,
              ),
              _button(
                'حفظ وتسديد',
                key: const Key('purchase-save-settle'),
                icon: Icons.payments_outlined,
                foreground: _Wp.success,
                background: _Wp.successSoft,
                border: const Color(0xFFB7E2D1),
                onPressed: _readOnly || _saving ? null : _saveAndSettle,
              ),
              _button(
                _readOnly ? 'طباعة' : 'حفظ وطباعة',
                key: const Key('purchase-save-print'),
                icon: Icons.print_outlined,
                shortcut: 'F6',
                onPressed: _saving ? null : () => _save(print: true),
              ),
              _button(
                _readOnly ? 'واتساب' : 'حفظ وواتساب',
                key: const Key('purchase-whatsapp'),
                icon: Icons.chat_outlined,
                foreground: const Color(0xFF128C4B),
                background: const Color(0xFFE7F7EE),
                border: const Color(0xFFB4E3C8),
                onPressed: _saving ? null : () => _save(send: _Send.whatsApp),
              ),
              _button(
                _readOnly ? 'حفظ PDF' : 'حفظ و PDF',
                key: const Key('purchase-pdf'),
                icon: Icons.picture_as_pdf_outlined,
                foreground: _Wp.danger,
                background: _Wp.dangerSoft,
                border: const Color(0xFFF5C2C2),
                onPressed: _saving ? null : () => _save(send: _Send.pdf),
              ),
              FilledButton(
                key: const Key('purchase-save'),
                onPressed: _saving ? null : () => _save(),
                style: FilledButton.styleFrom(
                  backgroundColor: _Wp.success,
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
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
    key: const Key('purchase-tools'),
    tooltip: 'أدوات',
    onSelected: (value) => switch (value) {
      'notes' => _notesFocus.requestFocus(),
      'print' => _printSaved(),
      'thermal' => _printSaved(thermal: true),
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

  InputDecoration _input({String? hint, Widget? prefix}) => InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    prefixIcon: prefix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: _Wp.borderStrong),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: _Wp.borderStrong),
    ),
  );

  Widget _invoiceHeader() {
    final balance = SaleData.number(_supplier?['current_balance']);
    return Container(
      decoration: _panel,
      padding: const EdgeInsets.all(10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          SizedBox(
            width: 190,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('رقم الفاتورة / المرجع'),
                TextField(
                  key: const Key('purchase-reference'),
                  controller: _reference,
                  enabled: !_readOnly,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  decoration: _input(hint: 'يُرقَّم تلقائياً'),
                  onChanged: (_) => setState(() {}),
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
                  key: const Key('purchase-date'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    foregroundColor: _Wp.text,
                    side: const BorderSide(color: _Wp.borderStrong),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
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
                  icon: const Icon(Icons.calendar_month, size: 18),
                  label: Text(
                    _day(_date),
                    style: const TextStyle(fontWeight: FontWeight.bold),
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
                IgnorePointer(
                  ignoring: _readOnly,
                  child: CustomerPicker(
                    key: const Key('purchase-supplier'),
                    customers: _parties,
                    value: _supplierId,
                    placeholder: 'اختر المورد',
                    onRefresh: _customerService.fetchWholesaleParties,
                    onChanged: (value) => setState(() => _supplierId = value),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 180,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('الرصيد الحالي'),
                Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: _Wp.surfaceAlt,
                    border: Border.all(color: _Wp.border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          balance == null ? '—' : _money(balance),
                          key: const Key('purchase-supplier-balance'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 18,
                        color: Color(0xFF94A3B8),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _columns = <(String, double?)>[
    ('#', 44),
    ('رقم الصنف', 120),
    ('اسم الصنف', null),
    ('المخزون', 90),
    ('الكمية', 140),
    ('بونص', 100),
    ('التكلفة', 120),
    ('المجموع', 120),
    ('حذف', 70),
  ];

  /// One table row laid out in the table's columns.
  Widget _row(List<Widget> cells) => Row(
    children: [
      for (var i = 0; i < _columns.length; i++)
        _columns[i].$2 == null
            ? Expanded(child: cells[i])
            : SizedBox(width: _columns[i].$2, child: cells[i]),
    ],
  );

  Widget _table() => Container(
    decoration: _panel,
    clipBehavior: Clip.antiAlias,
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: box.maxWidth < 960 ? 960 : box.maxWidth,
          height: box.maxHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: _Wp.navy,
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  child: _row([
                    for (final (title, _) in _columns)
                      Text(
                        title,
                        textAlign: title == 'اسم الصنف'
                            ? TextAlign.start
                            : TextAlign.center,
                      ),
                  ]),
                ),
              ),
              Expanded(
                child: _lines.isEmpty
                    ? const Center(
                        child: Text(
                          'اكتب اسم الصنف أو امسح باركوده في السطر بالأسفل لإضافته.',
                          style: TextStyle(color: _Wp.muted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _lines.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: Color(0xFF94A3B8)),
                        itemBuilder: (context, index) => _PurchaseLine(
                          key: ObjectKey(_lines[index]),
                          index: index,
                          line: _lines[index],
                          enabled: !_readOnly,
                          layout: _row,
                          onChanged: () => setState(() {}),
                          onRemove: () =>
                              setState(() => _lines.removeAt(index)),
                        ),
                      ),
              ),
              if (_nameResults.isNotEmpty && !_readOnly) _resultsPanel(),
              _entryRow(),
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
      key: const Key('purchase-product-results'),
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
              child: Row(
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
                    key: ValueKey('purchase-product-${product['id']}'),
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
                              _money(
                                SaleData.number(product['cost_price']) ?? 0,
                              ),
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
      decoration: _input(hint: hint),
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
    // Keyed: the results list appearing above must not take this row's place (and its focus).
    return Container(
      key: const Key('purchase-entry-row'),
      color: _Wp.primarySoft,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: _row([
        IconButton(
          tooltip: 'إضافة صنف (F9)',
          onPressed: _readOnly ? null : () => _focus(_nameFocus, _name),
          icon: const Icon(Icons.add, color: _Wp.primary),
        ),
        _entryField(
          _code,
          _codeFocus,
          key: const Key('purchase-code'),
          hint: _readOnly ? 'اضغط تعديل أولاً' : 'الرقم أو الباركود',
          numeric: false,
          direction: TextDirection.ltr,
          onSubmitted: _submitCode,
        ),
        _entryField(
          _name,
          _nameFocus,
          key: const Key('purchase-search'),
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
          key: const Key('purchase-entry-quantity'),
          onChanged: (_) => _entryChanged(),
          onSubmitted: (_) => _focus(_bonusFocus, _bonus),
        ),
        _entryField(
          _bonus,
          _bonusFocus,
          key: const Key('purchase-entry-bonus'),
          onSubmitted: (_) => _focus(_costFocus, _cost),
        ),
        _entryField(
          _cost,
          _costFocus,
          key: const Key('purchase-entry-cost'),
          onChanged: (_) => _entryChanged(),
          onSubmitted: (_) => _focus(_entryTotalFocus, _entryTotal),
        ),
        _entryField(
          _entryTotal,
          _entryTotalFocus,
          key: const Key('purchase-entry-total'),
          onChanged: _entryTotalChanged,
          onSubmitted: (_) => _addEntry(),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FilledButton(
            key: const Key('purchase-entry-add'),
            onPressed: _entryProduct == null || _readOnly ? null : _addEntry,
            style: FilledButton.styleFrom(
              backgroundColor: _Wp.success,
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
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
    Widget cell(String label, Widget value, {Color? background}) => Container(
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: background != null ? const Color(0xFFB91C1C) : _Wp.muted,
            ),
          ),
          const SizedBox(height: 2),
          value,
        ],
      ),
    );
    Text amount(String key, double value, {Color color = _Wp.text}) => Text(
      _money(value),
      key: ValueKey('purchase-$key'),
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
    );
    final tax = SaleData.number(_viewing?['tax_amount']) ?? 0;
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
                      key: const ValueKey('purchase-عدد الأصناف'),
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
                    'خصم الفاتورة',
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 90,
                          height: 30,
                          child: TextField(
                            key: const Key('purchase-discount'),
                            controller: _discount,
                            enabled: !_readOnly,
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.ltr,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: const TextStyle(
                              color: Color(0xFFE11D48),
                              fontWeight: FontWeight.w900,
                            ),
                            decoration: _input(hint: '0').copyWith(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          height: 30,
                          child: DropdownButton<bool>(
                            key: const Key('purchase-discount-type'),
                            value: _discountPercent,
                            underline: const SizedBox(),
                            isDense: true,
                            items: const [
                              DropdownMenuItem(
                                value: false,
                                child: Text('مبلغ'),
                              ),
                              DropdownMenuItem(value: true, child: Text('%')),
                            ],
                            onChanged: _readOnly
                                ? null
                                : (value) =>
                                      setState(() => _discountPercent = value!),
                          ),
                        ),
                      ],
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
                  ),
                  if (tax > 0)
                    cell('قيمة الضريبة', amount('قيمة الضريبة', tax)),
                  cell(
                    'ملاحظات',
                    SizedBox(
                      width: 220,
                      height: 30,
                      child: TextField(
                        key: const Key('purchase-notes'),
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _Wp.navy,
              borderRadius: BorderRadius.circular(12),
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
                      key: const ValueKey('purchase-الإجمالي'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (_supplierId != null)
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'المتبقي',
                          style: TextStyle(
                            color: Color(0xFFDBE4F3),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        _money(_remaining),
                        key: const ValueKey('purchase-المتبقي'),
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
          key('F7', 'استعلام'),
          key('F9', 'المادة'),
          key('Esc', 'إغلاق'),
        ],
      ),
    );
  }
}

/// «حفظ وتسديد»: the payment voucher saved with the new invoice.
class _SettlementDialog extends StatefulWidget {
  const _SettlementDialog({required this.number, required this.total});

  final String number;
  final double total;

  @override
  State<_SettlementDialog> createState() => _SettlementDialogState();
}

class _SettlementDialogState extends State<_SettlementDialog> {
  late final _amount = TextEditingController(
    text: widget.total.toStringAsFixed(2),
  );
  String _method = 'cash';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = SaleData.number(_amount.text);
    if (amount == null || amount <= 0) return;
    Navigator.pop(context, (amount, _method));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.number.isEmpty
          ? 'سند صرف للفاتورة'
          : 'سند صرف للفاتورة ${widget.number}',
    ),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'سيُحفظ المبلغ كاملًا كسند صرف مرتبط بهذه الفاتورة، حتى لو تجاوز إجماليها أو رصيد المورد.',
            style: TextStyle(fontSize: 12, color: _Wp.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('purchase-settle-amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'مبلغ السند'),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: const InputDecoration(labelText: 'طريقة الدفع'),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('نقدي')),
              DropdownMenuItem(value: 'card', child: Text('بطاقة')),
              DropdownMenuItem(
                value: 'bank_transfer',
                child: Text('تحويل بنكي'),
              ),
              DropdownMenuItem(value: 'cheque', child: Text('شيك')),
            ],
            onChanged: (value) => setState(() => _method = value!),
          ),
        ],
      ),
    ),
    actions: [
      FilledButton(
        key: const Key('purchase-settle-save'),
        onPressed: _submit,
        child: const Text('حفظ الفاتورة والسند'),
      ),
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
    ],
  );
}

/// «استعلام عن فواتير المشتريات السابقة»: the newest invoices, narrowed as you type.
class _PurchaseSearchDialog extends StatefulWidget {
  const _PurchaseSearchDialog({required this.search});

  final Future<List<Map<String, dynamic>>> Function(String query) search;

  @override
  State<_PurchaseSearchDialog> createState() => _PurchaseSearchDialogState();
}

class _PurchaseSearchDialogState extends State<_PurchaseSearchDialog> {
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
        _error = 'تعذر البحث في فواتير المشتريات: $error';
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
                        'استعلام عن فواتير المشتريات السابقة',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'اختر فاتورة من النتائج لفتحها في شاشة المشتريات.',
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
                    key: const Key('purchase-invoice-search-input'),
                    controller: _query,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'ابحث برقم الفاتورة أو اسم المورد أو هاتفه',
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
                      for (final purchase in _results)
                        Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            key: ValueKey(
                              'purchase-invoice-result-${purchase['id']}',
                            ),
                            onTap: () =>
                                Navigator.pop(context, purchase['id'] as int),
                            title: Text(
                              '${purchase['reference_number'] ?? ''} · ${purchase['supplier_name'] ?? 'مورد غير محدد'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              '${purchase['invoice_date'] ?? '—'} · ${purchase['branch_name'] ?? '—'}',
                            ),
                            trailing: Text(
                              'الإجمالي: ${(SaleData.number(purchase['total']) ?? 0).toStringAsFixed(2)}',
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

/// One invoice line as the web table: number, name, stock, quantity with ▲▼, bonus, cost
/// and the line total (typing a total sets the cost, as the web does).
class _PurchaseLine extends StatefulWidget {
  const _PurchaseLine({
    super.key,
    required this.index,
    required this.line,
    required this.enabled,
    required this.layout,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final Map<String, dynamic> line;
  final bool enabled;
  final Widget Function(List<Widget> cells) layout;
  final VoidCallback onChanged, onRemove;

  @override
  State<_PurchaseLine> createState() => _PurchaseLineState();
}

class _PurchaseLineState extends State<_PurchaseLine> {
  late final _fields = {
    for (final key in ['quantity', 'bonus', 'price'])
      key: TextEditingController(text: _format(widget.line[key])),
    'total': TextEditingController(
      text: _PurchaseScreenState.lineTotal(widget.line).toStringAsFixed(2),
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
  void didUpdateWidget(covariant _PurchaseLine oldWidget) {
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
      _fields['total']!.text = _PurchaseScreenState.lineTotal(widget.line)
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
      final quantity = SaleData.number(widget.line['quantity']) ?? 0;
      if (total == null || total < 0 || quantity <= 0) return;
      final discount = SaleData.number(widget.line['discount']) ?? 0;
      widget.line['price'] = (total + discount) / quantity;
    } else {
      widget.line[key] = SaleData.number(value) ?? 0.0;
    }
    widget.onChanged();
  }

  void _step(double by) {
    final quantity = (SaleData.number(widget.line['quantity']) ?? 0) + by;
    if (quantity <= 0) return;
    widget.line['quantity'] = quantity;
    widget.onChanged();
  }

  Widget _field(String key, {FocusNode? focus, bool shaded = false}) =>
      Container(
        color: shaded ? const Color(0xFFF8FAFC) : null,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: TextField(
          key: ValueKey('purchase-line-${widget.line['product_id']}-$key'),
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
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onChanged: (value) => _set(key, value),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final stock = SaleData.number(widget.line['stock']);
    const cellText = TextStyle(fontWeight: FontWeight.bold, fontSize: 13);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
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
          child: Text(
            '${widget.line['name']}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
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
                  key: ValueKey(
                    'purchase-line-${widget.line['product_id']}-up',
                  ),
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
        _field('price'),
        _field('total', focus: _totalFocus, shaded: true),
        IconButton(
          tooltip: 'حذف السطر',
          onPressed: widget.enabled ? widget.onRemove : null,
          icon: const Icon(Icons.close, color: Color(0xFFE11D48)),
        ),
      ]),
    );
  }
}

/// What «واتساب» and «PDF» do with the saved invoice.
enum _Send { whatsApp, pdf }
