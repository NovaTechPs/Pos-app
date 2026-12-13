import '../widgets/busy_button_content.dart';
import '../widgets/product_add_dialog.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/invoice_pin_dialog.dart';

import '../services/customer_service.dart';
import '../services/pos_service.dart';
import '../services/wholesale_service.dart';
import '../services/checkout_service.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/barcode_service.dart';
import '../services/pos_sounds.dart';
import '../services/printer_service.dart';
import '../services/offline_store.dart';
import '../services/operation_id.dart';
import '../models/sale_data.dart';
import '../models/payment_summary.dart';
import '../widgets/payment_confirmation.dart';
import '../models/product_catalog.dart';
import '../widgets/customer_picker.dart';
import '../widgets/phone_payment.dart';
import '../widgets/wholesale_cart_line.dart';
import '../widgets/operation_review.dart';
import 'wholesale_receipt_screen.dart';

class WholesaleScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  const WholesaleScreen({
    super.key,
    required this.user,
    this.salesInvoice = false,
  });
  final bool salesInvoice;
  @override
  State<WholesaleScreen> createState() => _WholesaleScreenState();

  /// The printed lines of a saved invoice. A queued (offline) invoice keeps
  /// only the payload lines — product id, quantity and price — so names and
  /// units come from the loaded [products].
  static List<Map<String, dynamic>> receiptLines(
    Map<String, dynamic> order,
    List<dynamic> products,
  ) {
    final byId = <int, Map>{
      for (final raw in products)
        if (raw is Map && SaleData.id(raw['id']) != null)
          SaleData.id(raw['id'])!: raw,
    };
    return (order['items'] as List? ?? []).whereType<Map>().map((r) {
      final product = r['product'] is Map
          ? r['product'] as Map
          : byId[SaleData.id(r['product_id'])];
      return <String, dynamic>{
        'name': product?['name'] ?? r['name'] ?? 'صنف',
        'price': SaleData.number(r['unit_price'] ?? r['price']) ?? 0,
        'quantity': SaleData.number(r['quantity']) ?? 0,
        'unit': r['unit'] ?? product?['unit'],
        'product_number':
            r['product_number'] ??
            product?['product_number'] ??
            r['product_id'],
      };
    }).toList();
  }
}

class _WholesaleScreenState extends State<WholesaleScreen>
    with WidgetsBindingObserver {
  final _service = WholesaleService();
  final _customerService = CustomerService();
  final _searchController = TextEditingController();
  final _discountController = TextEditingController(text: '0');
  final _paidController = TextEditingController(text: '0');

  /// Tells an open «تفاصيل الدفع» sheet that the invoice changed.
  final _sheetTick = ValueNotifier(0);
  final _notesController = TextEditingController();
  final _searchFocus = FocusNode();
  List<dynamic> _products = [], _customers = [];
  final List<Map<String, dynamic>> _cart = [];
  final Set<int> _invalidLines = {};
  int? _customerId, _previousId, _nextId;
  Map<String, dynamic>? _invoice, _lastSaved, _record;
  bool _loading = true, _saving = false, _editing = false, _whatsapp = false;

  /// A slow device can take a second tap before the quantity window opens;
  /// that tap must not open a second window and add the item twice.
  bool _addDialogOpen = false;

  /// Which save button is running, so only that one shows «جاري الحفظ…».
  bool _savingWithPrint = false;
  String? _error;
  String _search = '', _paymentMethod = 'cash', _discountType = 'fixed';
  int _page = 0;
  ProductCatalog _catalogIndex = ProductCatalog([]);
  Timer? _scanTimer, _draftTimer;
  Future<void> _draftWrite = Future.value();
  String _draftToken = OperationId.create();
  late final CheckoutService _checkout;
  late final OfflineStore _drafts;
  int get _branchId => SaleData.id(widget.user['branch_id']) ?? 0;
  bool get _readOnly => _invoice != null && !_editing;
  bool get _locked =>
      _readOnly || _saving || CheckoutService.needsReview(_record);
  double number(Object? value) => SaleData.number(value) ?? 0;
  double get _subtotal => _cart.fold(
    0,
    (sum, row) =>
        sum +
        (number(row['price']) * number(row['quantity']) * 100).round() / 100,
  );
  double get _discount => _discountType == 'percentage'
      ? (_subtotal * number(_discountController.text) / 100 * 100).round() / 100
      : number(_discountController.text);
  double get _total => (_subtotal - _discount).clamp(0, double.infinity);
  double get _paid =>
      _paidController.text.trim().isEmpty ? 0 : number(_paidController.text);
  Map<String, dynamic>? get _linkedReceipt {
    final raw = _invoice?['linked_receipt'];
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  double get _linkedReceiptAmount =>
      number(_linkedReceipt?['amount'] ?? _invoice?['collected_amount']);
  Map<String, dynamic>? get _customer {
    for (final raw in _customers) {
      if (SaleData.id(raw['id']) == _customerId) {
        return Map<String, dynamic>.from(raw);
      }
    }
    final party = _invoice?['party'];
    return party is Map && SaleData.id(party['id']) == _customerId
        ? Map<String, dynamic>.from(party)
        : null;
  }

  String money(Object? value) => number(value).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final scope = [
      ApiConfig.baseUrl,
      widget.user['tenant_id'],
      widget.user['id'],
      _branchId,
      widget.salesInvoice ? 'sales-invoice' : 'wholesale',
    ].join('|');
    _drafts = OfflineStore('$scope-draft');
    _checkout = CheckoutService(
      scope: scope,
      // Online saves go straight to the server; offline ones wait on the device.
      offlineEndpoint: widget.salesInvoice ? 'pos/orders' : 'wholesale/orders',
      requireOfflineShift: false,
      send: (payload) => ApiClient.post(
        Uri.parse(
          '${ApiConfig.baseUrl}/${widget.salesInvoice ? 'pos' : 'wholesale'}/orders',
        ),
        body: payload,
      ),
    );
    _loadData(restore: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _persist();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scanTimer?.cancel();
    _draftTimer?.cancel();
    _persist();
    _sheetTick.dispose();
    for (final c in [
      _searchController,
      _discountController,
      _paidController,
      _notesController,
    ]) {
      c.dispose();
    }
    _searchFocus.dispose();
    super.dispose();
  }

  void _message(Object value) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$value')));
    }
  }

  bool _isBelowCost(Map row) =>
      number(row['price']) < number(row['cost_price']);

  List<Map<String, dynamic>> get _belowCostLines =>
      _cart.where(_isBelowCost).toList();

  /// Lines already announced as below cost, so each one alarms only once.
  Set<int> _announcedBelowCost = {};

  /// Marks the lines below cost as announced without an alarm (a loaded or cleared invoice).
  void _quietBelowCost() => _announcedBelowCost = {
    for (final row in _belowCostLines) SaleData.id(row['id']) ?? 0,
  };

  /// Web «⚠ بيع أقل من التكلفة»: a line newly priced under its cost sounds an alarm and shows a notice.
  void _announceBelowCost() {
    final lines = _belowCostLines;
    final ids = {for (final row in lines) SaleData.id(row['id']) ?? 0};
    final fresh = lines
        .where((row) => !_announcedBelowCost.contains(SaleData.id(row['id'])))
        .toList();
    _announcedBelowCost = ids;
    if (fresh.isEmpty || _readOnly || !mounted) return;
    PosSounds.belowCost();
    final row = fresh.first;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('wholesale-below-cost-snack'),
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 5),
          content: Text(
            '⚠ بيع أقل من التكلفة: ${row['name']} — السعر ${money(row['price'])} والتكلفة ${money(row['cost_price'])}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      );
  }

  void _changed() {
    if (mounted) setState(() {});
    _sheetTick.value++;
    _announceBelowCost();
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), _persist);
  }

  void _persist() {
    if (_readOnly || _loading) return;
    final data = <String, dynamic>{
      'draft_uuid': _draftToken,
      'items': _cart.map((r) => Map<String, dynamic>.from(r)).toList(),
      'customer_id': _customerId,
      'discount_type': _discountType,
      'discount': _discountController.text,
      'paid': _paidController.text,
      'payment_method': _paymentMethod,
      'notes': _notesController.text,
      'invoice': _editing ? _invoice : null,
    };
    _draftWrite = _draftWrite
        .then((_) => _drafts.saveDraft(_branchId, data))
        .catchError((Object e) {
          _message('تعذر حفظ مسودة الجملة: $e');
        });
  }

  Future<List<dynamic>> _refreshCustomersForPicker() async {
    final customers = await _customerService.fetchWholesaleParties();
    if (mounted) setState(() => _customers = customers);
    return customers;
  }

  Future<void> _loadData({
    bool restore = false,
    bool background = false,
  }) async {
    if (!background) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      if (_branchId <= 0) throw Exception('اختر الفرع أولاً.');
      final results = await Future.wait<Object?>([
        _service.fetchProducts(_branchId),
        _customerService.fetchWholesaleParties(),
        _checkout.read(),
        if (restore) _drafts.draft(_branchId),
      ]);
      if (!mounted) return;
      setState(() {
        _products = results[0] as List;
        _catalogIndex = ProductCatalog([
          {'id': 0, 'products': _products},
        ]);
        _customers = results[1] as List;
        _record = results[2] as Map<String, dynamic>?;
        if (restore &&
            _cart.isEmpty &&
            results.length > 3 &&
            results[3] is Map) {
          final draft = results[3] as Map;
          if (_record?['status'] == 'confirmed' &&
              draft['draft_uuid'] != null &&
              draft['draft_uuid'] == _record?['payload']?['draft_uuid']) {
            _loading = false;
            return;
          }
          _draftToken = draft['draft_uuid']?.toString() ?? OperationId.create();
          _cart.addAll(
            (draft['items'] as List? ?? []).map(
              (r) => Map<String, dynamic>.from(r),
            ),
          );
          _customerId = SaleData.id(draft['customer_id']);
          _discountType = draft['discount_type'] ?? 'fixed';
          _discountController.text = '${draft['discount'] ?? 0}';
          _paidController.text = '${draft['paid'] ?? ''}';
          _paymentMethod = draft['payment_method'] ?? 'cash';
          _notesController.text = '${draft['notes'] ?? ''}';
          if (draft['invoice'] is Map) {
            _invoice = Map<String, dynamic>.from(draft['invoice']);
            _editing = true;
          }
          _quietBelowCost();
        }
        _loading = false;
      });
    } catch (e) {
      if (background) {
        _message('تم الحفظ، لكن تعذر تحديث بيانات الأصناف: $e');
      } else if (mounted) {
        setState(() {
          _error = 'تعذر التحميل: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _reviewSale() async {
    try {
      final saved = await reviewOperation(context, _checkout);
      if (!mounted || saved == null) return;
      _record = await _checkout.read();
      if (!mounted) return;
      if (saved) {
        _reset();
      } else {
        setState(() {});
      }
    } catch (e) {
      _message(e);
    }
  }

  void _scanInput(String value) {
    _scanTimer?.cancel();
    setState(() {
      _search = value;
      _page = 0;
    });
    _scanTimer = Timer(const Duration(milliseconds: 180), () {
      if (_catalogIndex.isCompleteBarcode(value)) _scanExact(value);
    });
  }

  void _scanExact(String value) {
    _scanTimer?.cancel();
    final code = BarcodeService.normalize(value);
    if (code.isEmpty) return;
    final product = _catalogIndex.findBarcode(code);
    if (product == null) return;
    if (MediaQuery.sizeOf(context).width >= 1050) {
      _addProduct(product);
      return;
    }
    // Phones: a scan opens «إضافة إلى الفاتورة» like a tap, with the quantity focused.
    unawaited(_addScannedMobileProduct(product));
  }

  Future<void> _addScannedMobileProduct(Map<String, dynamic> product) async {
    if (_locked || _addDialogOpen) return;
    setState(() {
      _searchController.clear();
      _search = '';
      _page = 0;
    });
    // A scan inside the «إضافة صنف» picker closes it first, as a tap does.
    if (_pickerRefresh != null) Navigator.of(context).pop();
    await _addMobileProduct(product);
    if (mounted && _pickerRefresh == null) _searchFocus.requestFocus();
  }

  double _available(Map<String, dynamic> item) {
    var available = number(item['stock_quantity']);
    if (_editing) {
      for (final raw in _invoice?['items'] as List? ?? []) {
        if (SaleData.id(raw['product_id']) == SaleData.id(item['id'])) {
          available += number(raw['quantity']);
        }
      }
    }
    return available;
  }

  Future<void> _addMobileProduct(Map<String, dynamic> product) async {
    if (_locked || _addDialogOpen) return;
    _addDialogOpen = true;
    try {
      await _addMobileProductOnce(product);
    } finally {
      _addDialogOpen = false;
    }
  }

  Future<void> _addMobileProductOnce(Map<String, dynamic> product) async {
    final customerId = _customerId;
    final existing = _cart.where((r) => r['id'] == product['id']).firstOrNull;
    final selection = await showDialog<ProductSelection>(
      context: context,
      builder: (_) => ProductAddDialog(
        product: product,
        price: number(product['price']),
        minimum: number(product['min_wholesale_quantity'])
            .clamp(1, double.infinity),
        available: _service.allowNegativeStock
            ? null
            : _available(product) - number(existing?['quantity']),
        customerName: _customer?['name']?.toString(),
        hasCustomer: customerId != null,
        loadHistory: () => _service.priceHistory(
          _branchId,
          customerId,
          SaleData.id(product['id'])!,
        ),
      ),
    );
    if (!mounted || selection == null || _locked || customerId != _customerId) {
      return;
    }
    final quantity = number(existing?['quantity']) + selection.quantity;
    if (!_service.allowNegativeStock && quantity > _available(product)) {
      _message('الكمية تتجاوز المخزون المتاح');
      return;
    }
    if (existing == null) {
      _cart.add({...product, 'price': selection.price, 'quantity': quantity});
    } else {
      existing['price'] = selection.price;
      existing['quantity'] = quantity;
    }
    _changed();
  }

  void _addProduct(Map<String, dynamic> product) {
    if (_locked) return;
    final existing = _cart.indexWhere((r) => r['id'] == product['id']);
    final minimum = number(product['min_wholesale_quantity'])
        .clamp(1, double.infinity);
    final quantity = existing < 0
        ? minimum
        : number(_cart[existing]['quantity']) + 1;
    if (!_service.allowNegativeStock && quantity > _available(product)) {
      _message('الكمية تتجاوز المخزون المتاح');
      return;
    }
    if (existing < 0) {
      _cart.add({...product, 'quantity': quantity});
    } else {
      _cart[existing]['quantity'] = quantity;
    }
    _searchController.clear();
    _search = '';
    _page = 0;
    _changed();
    _searchFocus.requestFocus();
  }

  Future<bool> _confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      ) ??
      false;

  /// Starts an empty invoice. [keepCustomer] keeps the customer, as after a save.
  void _reset({bool keepCustomer = false}) {
    setState(() {
      _draftToken = OperationId.create();
      _cart.clear();
      _invalidLines.clear();
      _announcedBelowCost = {};
      _invoice = null;
      _editing = false;
      if (!keepCustomer) _customerId = null;
      _previousId = null;
      _nextId = null;
      _discountController.text = '0';
      _discountType = 'fixed';
      _paidController.text = '0';
      // A card or transfer was for that invoice only; the next one starts as cash.
      _paymentMethod = 'cash';
      _notesController.clear();
    });
    _persist();
    _searchFocus.requestFocus();
  }

  Future<void> _newInvoice() async {
    if (_saving || CheckoutService.needsReview(_record)) return;
    if (!_readOnly &&
        _cart.isNotEmpty &&
        !await _confirm(
          'فاتورة جديدة',
          'سيتم إفراغ الفاتورة الحالية. هل تريد المتابعة؟',
        )) {
      return;
    }
    if (mounted) _reset();
  }

  Future<void> _browse([Map<String, Object> query = const {}]) async {
    if (_saving || CheckoutService.needsReview(_record)) return;
    // Leaving a new invoice for a previous one needs the employee's code.
    if (_invoice == null &&
        !await unlockPreviousInvoices(context, widget.user)) {
      return;
    }
    if (!mounted) return;
    if (!_readOnly &&
        _cart.isNotEmpty &&
        !await _confirm(
          'استعراض الفواتير',
          'سيتم استبدال المسودة الحالية بالفاتورة المختارة.',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final data = widget.salesInvoice
          ? <String, dynamic>{
              'order': await PosService().fetchInvoice(
                _branchId,
                before: SaleData.id(query['before']),
                after: SaleData.id(query['after']),
                search:
                    query['search']?.toString() ??
                    (query.containsKey('id')
                        ? (_invoice?['invoice_number'])?.toString()
                        : null),
              ),
            }
          : await _service.document(_branchId, query: query);
      if (!mounted) return;
      final order = Map<String, dynamic>.from(data['order']);
      setState(() {
        _invoice = order;
        _editing = false;
        _previousId = SaleData.id(data['previous_id']);
        _nextId = SaleData.id(data['next_id']);
        _customerId = SaleData.id(order['customer_id']);
        _discountType = order['discount_type'] ?? 'fixed';
        _discountController.text =
            '${_discountType == 'percentage' ? order['discount_rate'] ?? 0 : order['discount'] ?? 0}';
        _paidController.text =
            '${order['collected_amount'] ?? order['paid_amount'] ?? 0}';
        _paymentMethod = order['payment_method'] ?? 'cash';
        _notesController.text = '${order['notes'] ?? ''}';
        _cart.clear();
        _invalidLines.clear();
        for (final raw in order['items'] as List? ?? []) {
          final productId = SaleData.id(raw['product_id']);
          final product = _products
              .cast<Map>()
              .where((p) => SaleData.id(p['id']) == productId)
              .firstOrNull;
          _cart.add({
            ...?product?.cast<String, dynamic>(),
            'id': productId,
            'name': raw['product']?['name'] ?? product?['name'] ?? 'صنف',
            'quantity': number(raw['quantity']),
            'price': number(raw['unit_price']),
            'min_wholesale_quantity': product?['min_wholesale_quantity'] ?? 1,
            'stock_quantity': product?['stock_quantity'] ?? 0,
          });
        }
        _quietBelowCost();
      });
      // Viewing a historical invoice must not resurrect the discarded draft.
      _draftTimer?.cancel();
      await _draftWrite;
      await _drafts.saveDraft(_branchId, {'items': []});
    } catch (e) {
      _message('تعذر استرجاع الفاتورة: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _searchInvoice() async {
    final c = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بحث عن فاتورة'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'رقم الفاتورة'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('بحث'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    c.dispose();
    if (mounted && value != null && value.trim().isNotEmpty) {
      await _browse({'search': value.trim()});
    }
  }

  /// The cart line's 🕘: this customer's and every customer's sale prices.
  Future<void> _priceHistory(Map<String, dynamic> item) async {
    final customerId = _customerId;
    final selected = await showPriceHistory(
      context,
      productName: '${item['name']}',
      customerName: _customer?['name']?.toString(),
      hasCustomer: customerId != null,
      canApply: !_locked,
      load: () => _service.priceHistory(
        _branchId,
        customerId,
        SaleData.id(item['id'])!,
      ),
    );
    if (!mounted || selected == null || _locked || customerId != _customerId) {
      return;
    }
    item['price'] = selected;
    _changed();
  }

  List<Map<String, dynamic>> _receiptItems(Map<String, dynamic> order) =>
      WholesaleScreen.receiptLines(order, _products);
  Future<void> _print(
    Map<String, dynamic> order, {
    bool share = false,
    String? message,
  }) async {
    try {
      final data = {
        ...order,
        'customer_name': order['party']?['name'] ?? order['customer_name'],
        'store_phone': order['store_phone'] ?? widget.user['tenant']?['phone'],
        'store_address':
            order['store_address'] ?? widget.user['tenant']?['address'],
        'store_name':
            widget.user['tenant']?['name'] ??
            widget.user['tenant_name'] ??
            'Wasla POS',
      };
      if (share) {
        await PrinterService.shareReceipt(
          order: data,
          items: _receiptItems(order),
          cashierName: '${widget.user['name'] ?? ''}',
          message: message,
        );
      } else {
        await PrinterService.printReceipt(
          order: data,
          items: _receiptItems(order),
          cashierName: '${widget.user['name'] ?? ''}',
        );
      }
    } catch (e) {
      _message('الفاتورة محفوظة؛ تعذرت الطباعة أو مشاركة PDF: $e');
    }
  }

  Future<void> _openWhatsApp(Map<String, dynamic> order) async {
    final collected = order['collected_amount'] ?? order['paid_amount'];
    final currentBalance =
        SaleData.number(order['current_balance']) ??
        SaleData.number(order['party']?['current_balance']);
    final balanceLine = currentBalance == null
        ? ''
        : currentBalance < -.005
        ? '\nرصيد لصالح العميل بعد الدفعة: ${money(-currentBalance)}'
        : '\nالرصيد المتبقي على العميل بعد الدفعة: ${money(currentBalance)}';
    final text =
        '${widget.salesInvoice ? 'فاتورة مبيعات' : 'فاتورة جملة'} ${order['invoice_number']}\nالإجمالي: ${money(order['total'])}\nالمبلغ المستلم من العميل: ${money(collected)}$balanceLine\nشكراً لتعاملكم معنا';
    try {
      await _print(order, share: true, message: text);
    } catch (e) {
      _message('تعذرت مشاركة ملف PDF: $e');
    }
  }

  Future<void> _save({bool print = false}) async {
    _savingWithPrint = print;
    if (_locked || _cart.isEmpty) return;
    if (_invalidLines.isNotEmpty) {
      _message('صحّح السعر أو الكمية في السلة قبل الحفظ');
      return;
    }
    if (!widget.salesInvoice && !_service.workspaceAvailable) {
      _message(
        'يلزم نشر تحديث الـAPI على الخادم لاستخدام شاشة الجملة الجديدة.',
      );
      return;
    }
    final problem = SaleData.invoiceSaveProblem(
      discountText: _discountController.text,
      percentageDiscount: _discountType == 'percentage',
      subtotal: _subtotal,
      paidText: _paidController.text,
      total: _total,
      hasCustomer: _customerId != null,
    );
    if (problem != null) {
      _message(problem);
      return;
    }
    final rawDiscount = _discountController.text.trim().isEmpty
        ? 0.0
        : SaleData.number(_discountController.text)!;
    final rawPaid = _paidController.text.trim().isEmpty
        ? 0.0
        : SaleData.number(_paidController.text)!;
    bool belowCost = _cart.any(
      (r) => number(r['price']) < number(r['cost_price']),
    );
    if (belowCost &&
        !_service.canSellBelowCost &&
        !await _confirm(
          'البيع بأقل من التكلفة',
          'يوجد صنف سعره أقل من التكلفة. هل تريد المتابعة؟',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      _draftTimer?.cancel();
      _persist();
      await _draftWrite;
      final result = await _checkout.checkout(
        payload: {
          'draft_uuid': _draftToken,
          'branch_id': _branchId,
          'customer_id': _customerId,
          if (_editing) 'invoice_id': _invoice!['id'],
          'items': _cart
              .map(
                (r) => {
                  'product_id': r['id'],
                  'quantity': r['quantity'],
                  'price': r['price'],
                },
              )
              .toList(),
          if (widget.salesInvoice) ...{
            'subtotal': _subtotal,
            'discount': _discount,
            'tax_amount': 0,
            'delivery_fee': 0,
            'total_amount': _total,
          },
          'discount_type': _discountType,
          'discount_amount': _discount,
          'discount_rate': _discountType == 'percentage' ? rawDiscount : 0,
          'paid_amount': rawPaid,
          'payment_method': _paymentMethod,
          'notes': _notesController.text.trim(),
          'confirm_below_cost': belowCost,
        },
        receiptItems: _cart.map((r) => Map<String, dynamic>.from(r)).toList(),
        cashierName: '${widget.user['name'] ?? ''}',
        customerName: _customer?['name']?.toString(),
      );
      try {
        _record = await _checkout.read();
      } catch (_) {}
      if (!mounted) return;
      if (result['success'] == true) {
        var order = PaymentSummary.saved(
          Map<String, dynamic>.from(result['order']),
        );
        if (result['queued'] != true) {
          order = await _ensureLinkedReceipt(order, rawPaid);
          if (!mounted) return;
        }
        final whatsapp = _whatsapp;
        _lastSaved = order;
        // Wholesale: the next invoice is usually for the same customer; ✕ returns it to
        // cash. The phone sales invoice starts the next one without a customer.
        _reset(keepCustomer: !widget.salesInvoice);
        _message(
          result['queued'] == true
              ? 'حُفظت ${widget.salesInvoice ? 'فاتورة المبيعات' : 'فاتورة الجملة'} ${order['invoice_number']} على الجهاز دون إنترنت، وستُرسل تلقائيًا عند عودة الاتصال.'
              : 'تم حفظ ${widget.salesInvoice ? 'فاتورة المبيعات' : 'فاتورة الجملة'} ${order['invoice_number']}',
        );
        unawaited(_loadData(background: true));
        final collected = order['collected_amount'] ?? order['paid_amount'];
        if (!PaymentSummary.matches(collected, rawPaid)) {
          setState(() => _saving = false);
          await showPaymentMismatch(context, rawPaid, collected);
          return;
        }
        if (print) await _print(order);
        if (whatsapp) await _openWhatsApp(order);
      } else {
        _message(result['message'] ?? 'تعذر الحفظ');
      }
    } catch (e) {
      try {
        _record = await _checkout.read();
      } catch (_) {}
      _message('تعذر الحفظ: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// «الدفعة» is a receipt voucher linked to the invoice. When the server saves
  /// the invoice without that voucher, it is set through the invoice's receipt
  /// endpoint (the one «تعديل سند الفاتورة» uses), which sets the linked
  /// voucher's amount, so it never adds a second payment.
  Future<Map<String, dynamic>> _ensureLinkedReceipt(
    Map<String, dynamic> order,
    double paid,
  ) async {
    final customerId = _customerId;
    final orderId = SaleData.id(order['id']);
    if (customerId == null || orderId == null || paid <= .005) return order;
    final linked = order['linked_receipt'];
    if (linked is Map && PaymentSummary.matches(linked['amount'], paid)) {
      return order;
    }
    final date = DateTime.now();
    try {
      final result = await _service.updateInvoiceReceipt(
        salesInvoice: widget.salesInvoice,
        orderId: orderId,
        payload: {
          'branch_id': _branchId,
          'customer_id': customerId,
          'amount': paid,
          'payment_method': _paymentMethod,
          'payment_date':
              '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
          'notes': _notesController.text.trim(),
        },
      );
      final rawOrder = result['order'];
      if (rawOrder is! Map) return order;
      final voucher = result['voucher'];
      return PaymentSummary.saved({
        ...order,
        ...Map<String, dynamic>.from(rawOrder),
        'linked_receipt': voucher is Map
            ? Map<String, dynamic>.from(voucher)
            : null,
      });
    } catch (e) {
      _message(
        'حُفظت الفاتورة ${order['invoice_number'] ?? ''} لكن تعذر حفظ سند الدفعة: $e — أضفه من «تعديل سند الفاتورة».',
      );
      return order;
    }
  }

  Widget _amountRow(String label, Object? amount, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              money(amount),
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                fontSize: bold ? 20 : 15,
              ),
            ),
          ],
        ),
      );

  /// Rebuilds the open catalog picker; its dialog is built from this state.
  StateSetter? _pickerRefresh;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _pickerRefresh?.call(() {});
  }

  void _pickProduct(bool inDialog, VoidCallback add) {
    // Only the picker dialog closes; the inline list must keep the screen.
    if (inDialog) Navigator.of(context).pop();
    add();
  }

  Widget _catalog({bool inDialog = false}) {
    // Phones list products only for what was typed, not suggestions before it.
    final waiting =
        MediaQuery.sizeOf(context).width < 1050 && _search.trim().isEmpty;
    final products = waiting
        ? const <dynamic>[]
        : _catalogIndex.search(_search, null);
    final pageSize = MediaQuery.sizeOf(context).width < 600 ? 6 : 12;
    final pages = (products.length / pageSize).ceil().clamp(1, 1000000);
    final page = _page.clamp(0, pages - 1);
    final visible = products.skip(page * pageSize).take(pageSize).toList();
    return Card(
      key: const ValueKey('wholesale-products-section'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الأصناف', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            TextField(
              controller: _searchController,
              // One FocusNode can belong to one field; the inline field keeps it.
              focusNode: inDialog ? null : _searchFocus,
              autofocus: inDialog,
              onChanged: _scanInput,
              onSubmitted: _scanExact,
              onEditingComplete: () {},
              decoration: const InputDecoration(
                hintText: 'ابحث عن صنف أو امسح الباركود',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  waiting
                      ? 'اكتب اسم الصنف أو أي كلمات منه، رقمه أو باركوده'
                      : 'لا توجد أصناف مطابقة',
                  key: const ValueKey('wholesale-search-hint'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF64748B)),
                ),
              ),
            if (MediaQuery.sizeOf(context).width < 1050)
              ...visible.map((raw) {
                final product = Map<String, dynamic>.from(raw);
                return MobileProductRow(
                  product: product,
                  price: number(product['price']),
                  onTap: _locked
                      ? null
                      : () => _pickProduct(
                          inDialog,
                          () => _addMobileProduct(product),
                        ),
                );
              })
            else
              LayoutBuilder(
                builder: (ctx, box) => GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: box.maxWidth > 600 ? 3 : 2,
                    mainAxisExtent: 160,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (ctx, i) {
                    final p = Map<String, dynamic>.from(visible[i]);
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _locked
                            ? null
                            : () =>
                                  _pickProduct(inDialog, () => _addProduct(p)),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.inventory_2_outlined,
                                color: Colors.amber,
                                size: 28,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${p['name']}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                money(p['price']),
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(ctx).colorScheme.primary,
                                ),
                              ),
                              Text(
                                'متوفر ${money(p['stock_quantity'])}',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                              if (number(p['min_wholesale_quantity']) > 1)
                                Text(
                                  'أقل كمية ${p['min_wholesale_quantity']}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (!waiting)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: page > 0
                        ? () => setState(() => _page = page - 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  Text('${page + 1} / $pages'),
                  IconButton(
                    onPressed: page + 1 < pages
                        ? () => setState(() => _page = page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCatalogPicker() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, refresh) {
          _pickerRefresh = refresh;
          return Dialog(
            insetPadding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SizedBox(
                height: MediaQuery.sizeOf(dialogContext).height * .78,
                child: SingleChildScrollView(child: _catalog(inDialog: true)),
              ),
            ),
          );
        },
      ),
    );
    _pickerRefresh = null;
  }

  Widget _section(String title, String key, List<Widget> children) => Card(
    key: ValueKey(key),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Future<void> _addCustomerPayment() async {
    if (_saving || CheckoutService.needsReview(_record)) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WholesaleReceiptScreen(
          user: widget.user,
          customers: _customers,
          initialCustomerId: _customerId,
        ),
      ),
    );
    if (!mounted) return;
    try {
      final customers = await _customerService.fetchWholesaleParties();
      if (mounted) setState(() => _customers = customers);
    } catch (error) {
      _message('تعذر تحديث رصيد الزبون: $error');
    }
  }

  String _paymentMethodLabel(String method) => switch (method) {
    'card' => 'بطاقة',
    'bank_transfer' => 'تحويل بنكي',
    'cheque' => 'شيك',
    _ => 'نقدي',
  };

  Future<void> _editLinkedReceipt() async {
    final invoice = _invoice;
    if (invoice == null || _saving || CheckoutService.needsReview(_record)) {
      return;
    }
    final receipt = _linkedReceipt;
    final amount = TextEditingController(text: money(_linkedReceiptAmount));
    final notes = TextEditingController(text: '${receipt?['notes'] ?? ''}');
    var customerId =
        SaleData.id(receipt?['party_id']) ??
        SaleData.id(invoice['customer_id']);
    var method =
        '${receipt?['payment_method'] ?? invoice['payment_method'] ?? 'cash'}';
    var date =
        DateTime.tryParse(
          '${receipt?['payment_date'] ?? invoice['created_at'] ?? ''}',
        ) ??
        DateTime.now();
    var saved = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        var busy = false;
        String? error;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('تعديل سند الفاتورة'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'تعديل السند مستقل عن بيانات وأصناف الفاتورة.',
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 14),
                    CustomerPicker(
                      customers: _customers,
                      onRefresh: _refreshCustomersForPicker,
                      value: customerId,
                      label: 'الزبون / المورد',
                      onChanged: busy
                          ? (_) {}
                          : (value) => setDialogState(() {
                              customerId = value;
                              error = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تاريخ السند'),
                      subtitle: Text('${date.year}/${date.month}/${date.day}'),
                      trailing: const Icon(Icons.calendar_month),
                      onTap: busy
                          ? null
                          : () async {
                              final selected = await showDatePicker(
                                context: dialogContext,
                                initialDate: date,
                                firstDate: DateTime(2000),
                                lastDate: DateTime(2100),
                              );
                              if (selected != null) {
                                setDialogState(() => date = selected);
                              }
                            },
                    ),
                    TextField(
                      controller: amount,
                      enabled: !busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'قيمة السند',
                        hintText: '0.00',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(method),
                      initialValue: method,
                      decoration: const InputDecoration(
                        labelText: 'طريقة الدفع',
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
                      onChanged: busy
                          ? null
                          : (value) => setDialogState(() {
                              method = value ?? 'cash';
                              error = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notes,
                      enabled: !busy,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 5000,
                      decoration: const InputDecoration(labelText: 'ملاحظات'),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        final value = SaleData.number(amount.text);
                        if (customerId == null ||
                            value == null ||
                            value < 0 ||
                            value > 999999999) {
                          setDialogState(
                            () => error = 'اختر العميل وأدخل قيمة سند صحيحة.',
                          );
                          return;
                        }
                        setDialogState(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          final result = await _service.updateInvoiceReceipt(
                            salesInvoice: widget.salesInvoice,
                            orderId: SaleData.id(invoice['id'])!,
                            payload: {
                              'branch_id': _branchId,
                              'customer_id': customerId,
                              'amount': value,
                              'payment_method': method,
                              'payment_date':
                                  '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                              'notes': notes.text.trim(),
                            },
                          );
                          if (!mounted) return;
                          final rawOrder = result['order'];
                          if (rawOrder is! Map) {
                            throw const FormatException(
                              'لم يُرجع الخادم بيانات الفاتورة بعد حفظ السند.',
                            );
                          }
                          final rawVoucher = result['voucher'];
                          final updatedOrder = Map<String, dynamic>.from(
                            rawOrder,
                          );
                          final voucher = rawVoucher is Map
                              ? Map<String, dynamic>.from(rawVoucher)
                              : null;
                          final party =
                              voucher?['party'] ?? updatedOrder['party'];
                          setState(() {
                            _invoice = {
                              ...invoice,
                              ...updatedOrder,
                              'linked_receipt': voucher,
                            };
                            _editing = true;
                            _customerId = SaleData.id(
                              updatedOrder['customer_id'],
                            );
                            _paidController.text = money(value);
                            _paymentMethod = method;
                            if (party is Map) {
                              final partyMap = Map<String, dynamic>.from(party);
                              final index = _customers.indexWhere(
                                (row) =>
                                    SaleData.id(row['id']) ==
                                    SaleData.id(partyMap['id']),
                              );
                              if (index >= 0) _customers[index] = partyMap;
                            }
                          });
                          saved = true;
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _message(
                            'تم حفظ السند. يمكنك الآن متابعة تعديل الفاتورة.',
                          );
                        } catch (e) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              busy = false;
                              error = '$e';
                            });
                          }
                        }
                      },
                child: const Text('حفظ السند'),
              ),
            ],
          ),
        );
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    amount.dispose();
    notes.dispose();
    if (saved && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  Widget _linkedReceiptPanel() {
    final receipt = _linkedReceipt;
    final value = _linkedReceiptAmount;
    final currentBalance =
        receipt?['current_balance'] ??
        _invoice?['current_balance'] ??
        receipt?['party']?['current_balance'];
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              receipt == null
                  ? 'سند القبض المرتبط'
                  : 'سند القبض المرتبط بالفاتورة',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            _amountRow('قيمة السند', value, bold: true),
            if (receipt != null) ...[
              Row(
                children: [
                  const Expanded(child: Text('طريقة الدفع')),
                  Text(
                    _paymentMethodLabel(
                      '${receipt['payment_method'] ?? 'cash'}',
                    ),
                  ),
                ],
              ),
              if (receipt['payment_date'] != null)
                Text('تاريخ السند: ${receipt['payment_date']}'),
            ],
            if (currentBalance != null)
              _amountRow('رصيد العميل بعد السند', currentBalance),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _saving || CheckoutService.needsReview(_record)
                  ? null
                  : _editLinkedReceipt,
              icon: const Icon(Icons.edit_note),
              label: Text(
                receipt == null ? 'إضافة سند للفاتورة' : 'تعديل السند',
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'قيمة السند لا تتغير من خانة المدفوع في الفاتورة.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _customerPanel() {
    final customer = _customer;
    final balanceDirection = customer?['type'] == 'supplier' ? -1 : 1;
    var previous = number(customer?['current_balance']);
    if (_editing && _customerId == SaleData.id(_invoice?['customer_id'])) {
      previous -=
          balanceDirection *
          (number(_invoice?['total']) -
              number(
                _invoice?['collected_amount'] ?? _invoice?['paid_amount'],
              ));
    }
    return Card(
      key: const ValueKey('wholesale-customer-section'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: IgnorePointer(
                    ignoring: _locked,
                    child: CustomerPicker(
                      customers: _customers,
                      onRefresh: _refreshCustomersForPicker,
                      value: _customerId,
                      label: 'الزبون / المورد',
                      placeholder: 'عميل نقدي / عابر',
                      clearable: true,
                      onChanged: (value) {
                        _customerId = value;
                        _changed();
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _locked ? null : _openCatalogPicker,
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('إضافة صنف'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'إجراءات الفاتورة',
                  onSelected: (action) {
                    switch (action) {
                      case 'new':
                        _newInvoice();
                      case 'browse':
                        _browse();
                      case 'search':
                        _searchInvoice();
                      case 'previous':
                        _browse(
                          widget.salesInvoice
                              ? {'before': _invoice!['id']}
                              : {'id': _previousId!},
                        );
                      case 'next':
                        _browse(
                          widget.salesInvoice
                              ? {'after': _invoice!['id']}
                              : {'id': _nextId!},
                        );
                      case 'edit':
                        _editing = true;
                        _changed();
                      case 'cancel-edit':
                        _browse({'id': _invoice!['id']});
                      case 'receipt':
                        _addCustomerPayment();
                      case 'invoice-receipt':
                        _editLinkedReceipt();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'new',
                      child: Text('فاتورة جديدة'),
                    ),
                    const PopupMenuItem(
                      value: 'browse',
                      child: Text('آخر فاتورة'),
                    ),
                    const PopupMenuItem(
                      value: 'search',
                      child: Text('بحث عن فاتورة'),
                    ),
                    if (_invoice != null &&
                        (widget.salesInvoice || _previousId != null))
                      const PopupMenuItem(
                        value: 'previous',
                        child: Text('الفاتورة السابقة'),
                      ),
                    if (_invoice != null &&
                        (widget.salesInvoice || _nextId != null))
                      const PopupMenuItem(
                        value: 'next',
                        child: Text('الفاتورة التالية'),
                      ),
                    if (_readOnly)
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('تعديل الفاتورة'),
                      ),
                    if (_editing)
                      const PopupMenuItem(
                        value: 'cancel-edit',
                        child: Text('إلغاء التعديل'),
                      ),
                    const PopupMenuItem(
                      value: 'receipt',
                      child: Text('سند قبض مستقل'),
                    ),
                    if (_invoice != null)
                      const PopupMenuItem(
                        value: 'invoice-receipt',
                        child: Text('تعديل سند الفاتورة'),
                      ),
                  ],
                ),
              ],
            ),
            if (customer != null || _invoice != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    if (customer != null)
                      Expanded(
                        child: Text(
                          '${_readOnly ? 'رصيد العميل' : 'الرصيد السابق'}: ${money(previous)}'
                          '${_readOnly ? '' : '  •  بعد الفاتورة: ${money(previous + balanceDirection * (_total - _paid))}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (_invoice != null)
                      Text(
                        'فاتورة ${_invoice!['invoice_number'] ?? ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (_invoice != null && _linkedReceipt != null)
                      TextButton(
                        onPressed: _saving ? null : _editLinkedReceipt,
                        child: Text('السند ${money(_linkedReceiptAmount)}'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cartPanel() => Card(
    key: const ValueKey('wholesale-cart-section'),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'الأصناف في الفاتورة',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text('${_cart.length} أصناف'),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'إضافة صنف',
                onPressed: _locked ? null : _openCatalogPicker,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          if (_belowCostLines.isNotEmpty)
            Container(
              key: const ValueKey('wholesale-below-cost-notice'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.red.shade700,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '⚠ بيع أقل من التكلفة: ${_belowCostLines.map((row) => row['name']).join('، ')}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          const Divider(height: 1),
          // The page itself scrolls, so the list gets a bounded height
          // instead of Expanded (which fails layout inside a scroll view).
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 480),
            child: _cart.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('اختر الأصناف لبدء الفاتورة')),
                  )
                : ListView.separated(
                    key: const ValueKey('wholesale-items-table-scroll'),
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: _cart.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = _cart[index];
                      return WholesaleCartLine(
                        key: ValueKey('wholesale-cart-line-${row['id']}'),
                        id: SaleData.id(row['id']) ?? 0,
                        name: '${row['name']}',
                        price: number(row['price']),
                        quantity: number(row['quantity']),
                        minimum: number(row['min_wholesale_quantity']) > 0
                            ? number(row['min_wholesale_quantity'])
                            : 1,
                        available: _available(row),
                        allowNegative: _service.allowNegativeStock,
                        enabled: !_locked,
                        onChanged: (price, quantity) {
                          row['price'] = price;
                          row['quantity'] = quantity;
                          _changed();
                        },
                        onValidity: (valid) {
                          final id = SaleData.id(row['id']) ?? 0;
                          if (valid) {
                            _invalidLines.remove(id);
                          } else {
                            _invalidLines.add(id);
                          }
                        },
                        onRemove: () {
                          _invalidLines.remove(SaleData.id(row['id']) ?? 0);
                          _cart.remove(row);
                          _changed();
                        },
                        onHistory: () => _priceHistory(row),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );

  Widget _summaryPanel() =>
      _section('ملخص الفاتورة', 'wholesale-summary-section', [
        _amountRow('المجموع', _subtotal),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 140,
              child: DropdownButtonFormField<String>(
                key: ValueKey(_discountType),
                initialValue: _discountType,
                decoration: const InputDecoration(labelText: 'نوع الخصم'),
                items: const [
                  DropdownMenuItem(value: 'fixed', child: Text('مبلغ')),
                  DropdownMenuItem(value: 'percentage', child: Text('نسبة %')),
                ],
                onChanged: _locked
                    ? null
                    : (v) {
                        _discountType = v!;
                        _changed();
                      },
              ),
            ),
            SizedBox(
              width: 150,
              child: TextField(
                controller: _discountController,
                enabled: !_locked,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'الخصم'),
                onChanged: (_) => _changed(),
              ),
            ),
          ],
        ),
        _amountRow('الصافي للدفع', _total, bold: true),
      ]);

  /// The web POS phone «تفاصيل الدفع» sheet: methods, the amount tiles and the save buttons.
  Future<void> _openPaymentSheet() => showPhonePaymentSheet(
    context,
    refresh: _sheetTick,
    data: () => PhonePaymentData(
      subtotal: _subtotal,
      net: _total,
      paid: _paid,
      method: _paymentMethod,
      locked: _locked,
      // A saved invoice's payment is its linked receipt: «تعديل السند» changes it.
      paymentLocked: _invoice != null,
      discountPercent: _discountType == 'percentage',
      savedInvoice: _readOnly,
      hasLines: _cart.isNotEmpty,
    ),
    onMethod: (method) {
      _paymentMethod = method;
      _changed();
    },
    discount: _discountController,
    onDiscount: (_) => _changed(),
    onDiscountType: () {
      _discountType = _discountType == 'percentage' ? 'fixed' : 'percentage';
      _changed();
    },
    paid: _paidController,
    onPaid: (_) => _changed(),
    onSavePrint: () {
      if (_readOnly) {
        _print(_invoice!);
      } else if (!_locked && _cart.isNotEmpty) {
        _save(print: true);
      }
    },
    extras: [
      // The quick payments stay with the payment they fill.
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          spacing: 6,
          alignment: WrapAlignment.center,
          children: [
            for (final amount in [50, 100, 200])
              TextButton(
                onPressed: _locked || _invoice != null
                    ? null
                    : () {
                        _paidController.text = money(
                          amount > _total ? _total : amount,
                        );
                        _changed();
                      },
                child: Text('$amount'),
              ),
            TextButton(
              onPressed: _locked || _invoice != null
                  ? null
                  : () {
                      _paidController.text = money(_total);
                      _changed();
                    },
              child: const Text('كامل المبلغ'),
            ),
          ],
        ),
      ),
    ],
  );

  /// The phone sales invoice under its lines: «تفاصيل الدفع», then notes, WhatsApp and
  /// the saved invoice's print and share; saving sits in the bottom bar.
  Widget _phonePaymentPanel() => Column(
    key: const ValueKey('wholesale-payment-section'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PhonePaymentRow(
        method: _paymentMethod,
        paid: _paid,
        onTap: _openPaymentSheet,
      ),
      if (_paid > _total + .005 && _customerId != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Text(
            'الزيادة ${money(_paid - _total)} تسدد الرصيد أو تصبح رصيداً للعميل',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      Card(
        margin: const EdgeInsets.only(top: 8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('إرسال PDF عبر واتساب بعد الحفظ'),
                      value: _whatsapp,
                      onChanged: _locked
                          ? null
                          : (v) => setState(() => _whatsapp = v!),
                    ),
                  ),
                  _notesButton(),
                ],
              ),
              if (_notesController.text.trim().isNotEmpty)
                InkWell(
                  onTap: _locked ? null : _editNotes,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'ملاحظات: ${_notesController.text.trim()}',
                      key: const ValueKey('wholesale-notes-preview'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              if (_invoice != null)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => _print(_invoice!),
                      child: const Text('طباعة'),
                    ),
                    TextButton(
                      onPressed: () => _print(_invoice!, share: true),
                      child: const Text('مشاركة PDF'),
                    ),
                    TextButton(
                      onPressed: () => _openWhatsApp(_invoice!),
                      child: const Text('إرسال PDF عبر واتساب'),
                    ),
                  ],
                ),
              if (_lastSaved != null && _invoice == null)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => _print(_lastSaved!),
                      child: const Text('طباعة آخر فاتورة'),
                    ),
                    TextButton(
                      onPressed: () => _print(_lastSaved!, share: true),
                      child: const Text('مشاركة آخر فاتورة'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    ],
  );

  /// «ملاحظات» as a button beside the payment; filled when the invoice has notes.
  Widget _notesButton() {
    final hasNotes = _notesController.text.trim().isNotEmpty;
    return IconButton.filledTonal(
      key: const Key('wholesale-notes-button'),
      tooltip: hasNotes ? 'تعديل الملاحظات' : 'ملاحظات',
      onPressed: _locked ? null : _editNotes,
      isSelected: hasNotes,
      icon: Badge(
        isLabelVisible: hasNotes,
        smallSize: 8,
        child: Icon(hasNotes ? Icons.sticky_note_2 : Icons.edit_note),
      ),
    );
  }

  /// Notes open in a popup; «حفظ» keeps them and «إلغاء» leaves them as they were.
  Future<void> _editNotes() async {
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _NotesDialog(initial: _notesController.text),
    );
    if (!mounted || saved == null || _locked) return;
    _notesController.text = saved.trim();
    _changed();
  }

  Widget
  _paymentPanel() => _section('الدفع والطباعة', 'wholesale-payment-section', [
    // One row: the payment, its method and a notes button that opens a popup.
    Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: TextField(
            controller: _paidController,
            enabled: !_locked && _invoice == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'الدفعة',
              hintText: '0.00',
            ),
            onChanged: (_) => _changed(),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String>(
            key: ValueKey(_paymentMethod),
            initialValue: _paymentMethod,
            isExpanded: true,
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
            onChanged: _locked || _invoice != null
                ? null
                : (v) {
                    _paymentMethod = v!;
                    _changed();
                  },
          ),
        ),
        const SizedBox(width: 4),
        _notesButton(),
      ],
    ),
    Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        _invoice == null
            ? 'سند قبض يُحفظ مع الفاتورة ويرتبط بها'
            : 'عدّلها من زر «تعديل السند» أعلى الفاتورة.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
    Wrap(
      spacing: 6,
      children: [
        for (final amount in [50, 100, 200])
          TextButton(
            onPressed: _locked || _invoice != null
                ? null
                : () {
                    _paidController.text = money(
                      amount > _total ? _total : amount,
                    );
                    _changed();
                  },
            child: Text('$amount'),
          ),
        TextButton(
          onPressed: _locked || _invoice != null
              ? null
              : () {
                  _paidController.text = money(_total);
                  _changed();
                },
          child: const Text('كامل المبلغ'),
        ),
      ],
    ),
    _amountRow('المتبقي على الحساب', _total - _paid),
    if (_paid > _total + .005 && _customerId != null)
      _amountRow('الزيادة تسدد الرصيد أو تصبح رصيداً للعميل', _paid - _total),
    if (_notesController.text.trim().isNotEmpty)
      InkWell(
        onTap: _locked ? null : _editNotes,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'ملاحظات: ${_notesController.text.trim()}',
            key: const ValueKey('wholesale-notes-preview'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ),
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('إرسال PDF عبر واتساب بعد الحفظ'),
      value: _whatsapp,
      onChanged: _locked ? null : (v) => setState(() => _whatsapp = v!),
    ),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton(
          key: const Key('wholesale-save-print'),
          onPressed: _locked || _cart.isEmpty ? null : () => _save(print: true),
          child: BusyButtonContent(
            busy: _saving && _savingWithPrint,
            icon: Icons.print,
            label: 'حفظ وطباعة',
            busyLabel: 'جاري الحفظ…',
          ),
        ),
        OutlinedButton(
          key: const Key('wholesale-save'),
          onPressed: _locked || _cart.isEmpty ? null : () => _save(),
          child: BusyButtonContent(
            busy: _saving && !_savingWithPrint,
            icon: Icons.save,
            label: 'حفظ الفاتورة',
            busyLabel: 'جاري الحفظ…',
          ),
        ),
      ],
    ),
    if (_invoice != null)
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          TextButton(
            onPressed: () => _print(_invoice!),
            child: const Text('طباعة'),
          ),
          TextButton(
            onPressed: () => _print(_invoice!, share: true),
            child: const Text('مشاركة PDF'),
          ),
          TextButton(
            onPressed: () => _openWhatsApp(_invoice!),
            child: const Text('إرسال PDF عبر واتساب'),
          ),
        ],
      ),
    if (_lastSaved != null && _invoice == null)
      Wrap(
        spacing: 8,
        children: [
          TextButton(
            onPressed: () => _print(_lastSaved!),
            child: const Text('طباعة آخر فاتورة'),
          ),
          TextButton(
            onPressed: () => _print(_lastSaved!, share: true),
            child: const Text('مشاركة آخر فاتورة'),
          ),
        ],
      ),
  ]);

  // ───────────────── Wide Windows layout: the web «مبيعات الجملة» page ─────────────────

  /// Wide windows lay the page out as the web: the products on one side and the
  /// invoice beside them, so nothing needs scrolling to reach the totals.
  bool get _wide =>
      !widget.salesInvoice && MediaQuery.sizeOf(context).width >= 1280;

  static const _zinc50 = Color(0xFFFAFAFA);
  static const _zinc100 = Color(0xFFF4F4F5);
  static const _zinc200 = Color(0xFFE4E4E7);
  static const _zinc400 = Color(0xFFA1A1AA);
  static const _zinc500 = Color(0xFF71717A);
  static const _zinc800 = Color(0xFF27272A);
  static const _indigo = Color(0xFF4F46E5);
  static const _rose = Color(0xFFE11D48);
  static const _emerald = Color(0xFF059669);

  BoxDecoration get _webCard => BoxDecoration(
    color: Colors.white,
    border: Border.all(color: _zinc200),
    borderRadius: BorderRadius.circular(16),
    boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 2)],
  );

  InputDecoration _webInput({String? hint, Widget? prefix}) => InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    prefixIcon: prefix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFD4D4D8)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFD4D4D8)),
    ),
  );

  Widget _wideLayout() => ColoredBox(
    color: _zinc100,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 7, child: _webProducts()),
          const SizedBox(width: 12),
          Expanded(flex: 5, child: _webInvoice()),
        ],
      ),
    ),
  );

  Widget _webProducts() {
    // As on the web, products are listed for what was searched, 16 to a page.
    final products = _search.trim().isEmpty
        ? const <dynamic>[]
        : _catalogIndex.search(_search, null);
    const pageSize = 16;
    final pages = (products.length / pageSize).ceil().clamp(1, 1000000);
    final page = _page.clamp(0, pages - 1);
    final visible = products.skip(page * pageSize).take(pageSize).toList();
    final branch = widget.user['branch']?['name'] ?? widget.user['branch_name'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: _webCard,
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('wholesale-search'),
                  controller: _searchController,
                  focusNode: _searchFocus,
                  autofocus: true,
                  enabled: !_locked,
                  onChanged: _scanInput,
                  onSubmitted: _scanExact,
                  onEditingComplete: () {},
                  decoration: _webInput(
                    hint: 'ابحث باسم الصنف أو امسح الباركود ثم Enter...',
                    prefix: const Icon(Icons.search, color: _zinc400),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _zinc100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.storefront, size: 16, color: _zinc500),
                    const SizedBox(width: 6),
                    Text(
                      '${branch ?? 'غير محدد'}',
                      style: const TextStyle(fontSize: 12, color: _zinc500),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            key: const ValueKey('wholesale-products-section'),
            decoration: _webCard,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'أصناف الجملة',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'اختر الصنف لإضافته إلى الفاتورة. الكمية محدودة بمخزون الفرع.',
                            style: TextStyle(fontSize: 12, color: _zinc500),
                          ),
                        ],
                      ),
                    ),
                    if (_search.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() {
                          _searchController.clear();
                          _search = '';
                          _page = 0;
                        }),
                        child: const Text('مسح البحث'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: visible.isEmpty
                      ? Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFD4D4D8)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _search.trim().isEmpty
                                ? 'ابدأ بالبحث عن صنف أو امسح الباركود.'
                                : 'لا توجد أصناف مطابقة للبحث.',
                            key: const ValueKey('wholesale-search-hint'),
                            style: const TextStyle(color: _zinc400),
                          ),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                mainAxisExtent: 112,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                              ),
                          itemCount: visible.length,
                          itemBuilder: (context, index) => _webProductCard(
                            Map<String, dynamic>.from(visible[index]),
                          ),
                        ),
                ),
                if (pages > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: page > 0
                            ? () => setState(() => _page = page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                      Text('${page + 1} / $pages'),
                      IconButton(
                        onPressed: page + 1 < pages
                            ? () => setState(() => _page = page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _webProductCard(Map<String, dynamic> product) {
    final stock = number(product['stock_quantity']);
    final enabled = !_locked && (_service.allowNegativeStock || stock > 0);
    final stockText = stock == stock.roundToDouble()
        ? '${stock.toInt()}'
        : stock.toStringAsFixed(2);
    return Opacity(
      opacity: enabled ? 1 : .5,
      child: Material(
        color: _zinc50,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: _zinc200),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('wholesale-product-${product['id']}'),
          onTap: enabled ? () => _addProduct(product) : null,
          hoverColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Text(
                    '${product['name']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: _zinc800,
                    ),
                  ),
                ),
                const Divider(height: 12, color: _zinc200),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'سعر الجملة',
                            style: TextStyle(fontSize: 10, color: _zinc400),
                          ),
                          Text(
                            money(product['price']),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _indigo,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'المخزون',
                          style: TextStyle(fontSize: 10, color: _zinc400),
                        ),
                        Text(
                          stockText,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: stock <= 0 ? _rose : _emerald,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _smallButton(
    String label,
    VoidCallback? onPressed, {
    Key? key,
    bool filled = false,
  }) => filled
      ? FilledButton(
          key: key,
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: _indigo,
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            visualDensity: VisualDensity.compact,
          ),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        )
      : TextButton(
          key: key,
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: _zinc800,
            backgroundColor: _zinc100,
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            visualDensity: VisualDensity.compact,
          ),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        );

  Widget _webLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, color: Color(0xFF52525B)),
    ),
  );

  Widget _webInvoice() {
    final busy = _saving || CheckoutService.needsReview(_record);
    final invoice = _invoice;
    // A Material surface, so the checkbox and buttons paint their ink on the panel.
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _zinc200),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'فاتورة مبيعات جملة',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'مستقلة عن الشيفتات',
                        style: TextStyle(fontSize: 12, color: _zinc500),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _smallButton(
                      'سند قبض',
                      busy ? null : _addCustomerPayment,
                      key: const Key('wholesale-receipt'),
                    ),
                    _smallButton(
                      'فاتورة سابقة',
                      busy ? null : () => _browse(),
                      key: const Key('wholesale-previous-invoice'),
                    ),
                    _smallButton(
                      'فاتورة جديدة',
                      busy ? null : _newInvoice,
                      key: const Key('wholesale-new-invoice'),
                    ),
                    IconButton(
                      tooltip: 'تحديث الأصناف والزبائن',
                      visualDensity: VisualDensity.compact,
                      onPressed: busy ? null : () => _loadData(),
                      icon: const Icon(Icons.refresh, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _zinc200),
          if (invoice != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Container(
                key: const Key('wholesale-old-invoice'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _zinc50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'فاتورة سابقة ${invoice['invoice_number'] ?? ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Flexible(
                      flex: 3,
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _smallButton(
                            'السابق',
                            busy || _previousId == null
                                ? null
                                : () => _browse({'id': _previousId!}),
                            key: const Key('wholesale-browse-previous'),
                          ),
                          _smallButton(
                            'التالي',
                            busy || _nextId == null
                                ? null
                                : () => _browse({'id': _nextId!}),
                            key: const Key('wholesale-browse-next'),
                          ),
                          _smallButton('بحث', busy ? null : _searchInvoice),
                          _smallButton(
                            _linkedReceipt == null
                                ? 'سند الفاتورة'
                                : 'السند ${money(_linkedReceiptAmount)}',
                            busy ? null : _editLinkedReceipt,
                            key: const Key('wholesale-invoice-receipt'),
                          ),
                          _smallButton(
                            'طباعة',
                            busy ? null : () => _print(invoice),
                          ),
                          if (_readOnly)
                            _smallButton(
                              'تعديل',
                              busy
                                  ? null
                                  : () {
                                      _editing = true;
                                      _changed();
                                    },
                              key: const Key('wholesale-edit'),
                              filled: true,
                            )
                          else ...[
                            const Text(
                              'وضع التعديل',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD97706),
                              ),
                            ),
                            _smallButton(
                              'إلغاء',
                              busy
                                  ? null
                                  : () => _browse({'id': invoice['id']}),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _webCustomer(),
                  const SizedBox(height: 12),
                  _webCart(),
                  const SizedBox(height: 12),
                  _webDiscountAndMethod(),
                  const SizedBox(height: 12),
                  _webTotals(),
                  const SizedBox(height: 12),
                  _webPayment(),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('wholesale-notes'),
                    controller: _notesController,
                    enabled: !_locked,
                    minLines: 2,
                    maxLines: 2,
                    decoration: _webInput(hint: 'ملاحظات الفاتورة...'),
                    onChanged: (_) => _changed(),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'إرسال PDF عبر واتساب للزبون بعد الحفظ',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _whatsapp,
                    onChanged: _locked
                        ? null
                        : (v) => setState(() => _whatsapp = v!),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('wholesale-save'),
                          onPressed: _locked || _cart.isEmpty
                              ? null
                              : () => _save(),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                          ),
                          child: BusyButtonContent(
                            busy: _saving && !_savingWithPrint,
                            icon: Icons.save,
                            label: 'حفظ الفاتورة',
                            busyLabel: 'جارٍ الحفظ...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          key: const Key('wholesale-save-print'),
                          onPressed: _locked || _cart.isEmpty
                              ? null
                              : () => _save(print: true),
                          style: FilledButton.styleFrom(
                            backgroundColor: _indigo,
                            minimumSize: const Size.fromHeight(44),
                          ),
                          child: BusyButtonContent(
                            busy: _saving && _savingWithPrint,
                            icon: Icons.print,
                            label: 'حفظ وطباعة',
                            busyLabel: 'جارٍ الحفظ...',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_lastSaved != null && invoice == null)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _print(_lastSaved!),
                          child: const Text('طباعة آخر فاتورة'),
                        ),
                        TextButton(
                          onPressed: () => _print(_lastSaved!, share: true),
                          child: const Text('مشاركة آخر فاتورة'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _webCustomer() {
    final customer = _customer;
    final direction = customer?['type'] == 'supplier' ? -1 : 1;
    var previous = number(customer?['current_balance']);
    if (_editing && _customerId == SaleData.id(_invoice?['customer_id'])) {
      previous -=
          direction *
          (number(_invoice?['total']) -
              number(
                _invoice?['collected_amount'] ?? _invoice?['paid_amount'],
              ));
    }
    return Column(
      key: const ValueKey('wholesale-customer-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _webLabel('الزبون')),
            if (_customerId != null && !_locked)
              InkWell(
                onTap: () {
                  _customerId = null;
                  _changed();
                },
                child: const Text(
                  'إزالة',
                  style: TextStyle(fontSize: 12, color: _rose),
                ),
              ),
          ],
        ),
        IgnorePointer(
          ignoring: _locked,
          child: CustomerPicker(
            customers: _customers,
            onRefresh: _refreshCustomersForPicker,
            value: _customerId,
            placeholder: 'زبون عابر',
            clearable: true,
            onChanged: (value) {
              _customerId = value;
              _changed();
            },
          ),
        ),
        if (customer != null)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _zinc50,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _readOnly ? 'رصيد الزبون' : 'الرصيد السابق',
                    style: const TextStyle(fontSize: 12, color: _zinc500),
                  ),
                ),
                Text(
                  '${money(previous)} ₪',
                  key: const Key('wholesale-previous-balance'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: previous > 0 ? _rose : _emerald,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _webCart() => Container(
    key: const ValueKey('wholesale-cart-section'),
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .38,
    ),
    decoration: BoxDecoration(
      border: Border.all(color: _zinc200),
      borderRadius: BorderRadius.circular(12),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_belowCostLines.isNotEmpty)
          Container(
            key: const ValueKey('wholesale-below-cost-notice'),
            color: const Color(0xFFFFF1F2),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              'أقل من التكلفة: ${_belowCostLines.map((row) => row['name']).join('، ')}',
              style: const TextStyle(
                color: _rose,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        if (_cart.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Text(
              'لم تتم إضافة أي أصناف.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _zinc400),
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              key: const ValueKey('wholesale-items-table-scroll'),
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              itemCount: _cart.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: _zinc100),
              itemBuilder: (context, index) => _cartLine(_cart[index]),
            ),
          ),
      ],
    ),
  );

  Widget _cartLine(Map<String, dynamic> row) => WholesaleCartLine(
    key: ValueKey('wholesale-cart-line-${row['id']}'),
    id: SaleData.id(row['id']) ?? 0,
    name: '${row['name']}',
    price: number(row['price']),
    quantity: number(row['quantity']),
    minimum: number(row['min_wholesale_quantity']) > 0
        ? number(row['min_wholesale_quantity'])
        : 1,
    available: _available(row),
    allowNegative: _service.allowNegativeStock,
    enabled: !_locked,
    onChanged: (price, quantity) {
      row['price'] = price;
      row['quantity'] = quantity;
      _changed();
    },
    onValidity: (valid) {
      final id = SaleData.id(row['id']) ?? 0;
      if (valid) {
        _invalidLines.remove(id);
      } else {
        _invalidLines.add(id);
      }
    },
    onRemove: () {
      _invalidLines.remove(SaleData.id(row['id']) ?? 0);
      _cart.remove(row);
      _changed();
    },
    onHistory: () => _priceHistory(row),
  );

  Widget _webDiscountAndMethod() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _webLabel('الخصم'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('wholesale-discount'),
                    controller: _discountController,
                    enabled: !_locked,
                    textDirection: TextDirection.ltr,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: _webInput(),
                    onChanged: (_) => _changed(),
                  ),
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 76,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('discount-type-$_discountType'),
                    initialValue: _discountType,
                    decoration: _webInput(),
                    items: const [
                      DropdownMenuItem(value: 'fixed', child: Text('₪')),
                      DropdownMenuItem(value: 'percentage', child: Text('%')),
                    ],
                    onChanged: _locked
                        ? null
                        : (v) {
                            _discountType = v!;
                            _changed();
                          },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _webLabel('طريقة الدفع'),
            DropdownButtonFormField<String>(
              key: ValueKey('method-$_paymentMethod'),
              initialValue: _paymentMethod,
              isExpanded: true,
              decoration: _webInput(),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('نقداً')),
                DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                DropdownMenuItem(
                  value: 'bank_transfer',
                  child: Text('تحويل بنكي'),
                ),
                DropdownMenuItem(value: 'cheque', child: Text('شيك')),
              ],
              onChanged: _locked || _invoice != null
                  ? null
                  : (v) {
                      _paymentMethod = v!;
                      _changed();
                    },
            ),
          ],
        ),
      ),
    ],
  );

  Widget _webTotals() => Container(
    key: const ValueKey('wholesale-summary-section'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: _zinc50,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'الإجمالي قبل الخصم',
                style: TextStyle(color: _zinc500),
              ),
            ),
            Text(money(_subtotal), key: const Key('wholesale-subtotal')),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Expanded(
              child: Text('الخصم', style: TextStyle(color: _zinc500)),
            ),
            Text(
              '- ${money(_discount)}',
              key: const Key('wholesale-discount-amount'),
              style: const TextStyle(color: _rose),
            ),
          ],
        ),
        const Divider(height: 16, color: _zinc200),
        Row(
          children: [
            const Expanded(
              child: Text(
                'الصافي',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
            ),
            Text(
              '${money(_total)} ₪',
              key: const Key('wholesale-total'),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: _indigo,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _webPayment() {
    final canPay = !_locked && _invoice == null;
    final remaining = _total - _paid;
    void pay(double amount) {
      _paidController.text = money(amount > _total ? _total : amount);
      _changed();
    }

    Widget quick(String label, double amount, {bool full = false}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: OutlinedButton(
          onPressed: canPay ? () => pay(amount) : null,
          style: OutlinedButton.styleFrom(
            backgroundColor: full ? const Color(0xFFEEF2FF) : _zinc50,
            foregroundColor: full ? const Color(0xFF4338CA) : _zinc800,
            side: BorderSide(color: full ? const Color(0xFFC7D2FE) : _zinc200),
            minimumSize: const Size(0, 34),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );

    return Column(
      key: const ValueKey('wholesale-payment-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _webLabel('المبلغ المدفوع')),
            InkWell(
              onTap: canPay ? () => pay(_total) : null,
              child: const Text(
                'دفع كامل',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _indigo,
                ),
              ),
            ),
          ],
        ),
        TextField(
          key: const Key('wholesale-paid'),
          controller: _paidController,
          enabled: canPay,
          textDirection: TextDirection.ltr,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          decoration: _webInput(hint: '0.00'),
          onChanged: (_) => _changed(),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            quick('50', 50),
            quick('100', 100),
            quick('200', 200),
            quick('كامل', _total, full: true),
          ],
        ),
        if (_invoice != null)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'عدّل المدفوع من «سند الفاتورة» أعلى الفاتورة.',
              style: TextStyle(fontSize: 11, color: _zinc500),
            ),
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Expanded(
              child: Text(
                'المتبقي على الحساب',
                style: TextStyle(fontSize: 12, color: _zinc500),
              ),
            ),
            Text(
              '${money(remaining)} ₪',
              key: const Key('wholesale-remaining'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: remaining > 0 ? _rose : _emerald,
              ),
            ),
          ],
        ),
        if (_paid > _total + .005 && _customerId != null)
          Text(
            'الزيادة ${money(_paid - _total)} تسدد الرصيد أو تصبح رصيداً للزبون.',
            style: const TextStyle(fontSize: 11, color: _zinc500),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      // Wide windows carry the title and refresh in the invoice panel, as the web.
      appBar: _wide
          ? null
          : AppBar(
              title: Text(
                widget.salesInvoice ? 'فاتورة مبيعات' : 'مبيعات الجملة',
              ),
              actions: [
                IconButton(
                  onPressed: _saving ? null : () => _loadData(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
      bottomNavigationBar:
          widget.salesInvoice && !_wide && !_loading && _error == null
          ? PhoneCheckoutBar(
              net: _total,
              saveLabel: _readOnly ? 'تعديل الفاتورة' : 'حفظ الفاتورة',
              busy: _saving && !_savingWithPrint,
              onSave: _readOnly
                  ? (CheckoutService.needsReview(_record)
                        ? null
                        : () {
                            _editing = true;
                            _changed();
                          })
                  : (_locked || _cart.isEmpty ? null : () => _save()),
              onDetails: _openPaymentSheet,
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  FilledButton(
                    onPressed: () => _loadData(restore: true),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            )
          : Stack(
              children: [
                Column(
                  children: [
                    if (CheckoutService.needsReview(_record))
                      MaterialBanner(
                        content: const Text(
                          'عملية بيع غير محسومة؛ تحقق قبل إصدار فاتورة أخرى.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: _reviewSale,
                            child: const Text('التحقق من العملية'),
                          ),
                        ],
                      ),
                    if (!widget.salesInvoice && !_service.workspaceAvailable)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text(
                          'تحديث خادم الجملة مطلوب لتفعيل الحفظ والوظائف الجديدة.',
                        ),
                      ),
                    if (_wide)
                      Expanded(child: _wideLayout())
                    else
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1100),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _customerPanel(),
                                  _catalog(),
                                  _cartPanel(),
                                  // A sales invoice follows the web POS on phones: the totals
                                  // and payment open from «تفاصيل الدفع» and the bottom bar.
                                  if (widget.salesInvoice)
                                    _phonePaymentPanel()
                                  else ...[
                                    _summaryPanel(),
                                    _paymentPanel(),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (_saving)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black26,
                      child: Center(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(),
                                const SizedBox(height: 12),
                                Text(
                                  'WaslaPOS',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    ),
  );
}

/// «ملاحظات الفاتورة» popup; it owns its text so closing it never touches a disposed field.
class _NotesDialog extends StatefulWidget {
  const _NotesDialog({required this.initial});
  final String initial;

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('ملاحظات الفاتورة'),
    content: SizedBox(
      width: 420,
      child: TextField(
        key: const Key('wholesale-notes-field'),
        controller: _text,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: 500,
        decoration: const InputDecoration(
          hintText: 'اكتب ملاحظة تظهر على الفاتورة',
          border: OutlineInputBorder(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('حفظ'),
      ),
    ],
  );
}
