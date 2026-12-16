import 'dart:async';

import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/checkout_service.dart';
import '../services/customer_order_service.dart';
import '../services/customer_service.dart';
import '../services/wholesale_service.dart';
import '../widgets/customer_picker.dart';
import 'sales_invoice_screen.dart';

/// The web pages' colours (`--color-wp-*`).
abstract final class _Wp {
  static const navy = Color(0xFF17243A);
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
  static const bg = Color(0xFFF1F4F8);
}

String _money(double value) => value.toStringAsFixed(2);

String _qty(double value) => value == value.roundToDouble()
    ? '${value.toInt()}'
    : double.parse(value.toStringAsFixed(3)).toString();

String _day(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

const _statusColors = <String, (Color, Color)>{
  'waiting': (_Wp.warning, _Wp.warningSoft),
  'ready': (_Wp.success, _Wp.successSoft),
  'processing': (_Wp.primary, _Wp.primarySoft),
  'invoiced': (_Wp.muted, Color(0xFFF1F5F9)),
  'cancelled': (_Wp.danger, _Wp.dangerSoft),
  'new': (_Wp.primary, _Wp.primarySoft),
};

Widget _statusChip(Map<String, dynamic> order) {
  final (color, background) =
      _statusColors['${order['status']}'] ?? (_Wp.muted, _Wp.bg);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      '${order['status_label'] ?? order['status']}'
      '${order['offline_pending'] == true ? ' · لم تُرحّل' : ''}',
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );
}

/// «الطلبيات»: what customers asked for on a visit, waiting for its goods or ready to
/// prepare. «طلبية جديدة» takes another; an order becomes a sales invoice with
/// «تحويل لفاتورة مبيعات», which is when stock and the customer's balance move.
class CustomerOrdersScreen extends StatefulWidget {
  const CustomerOrdersScreen({
    super.key,
    required this.user,
    this.orders,
    this.products,
    this.customers,
  });

  final Map<String, dynamic> user;
  final CustomerOrderService? orders;
  final WholesaleService? products;
  final CustomerService? customers;

  @override
  State<CustomerOrdersScreen> createState() => _CustomerOrdersScreenState();
}

class _CustomerOrdersScreenState extends State<CustomerOrdersScreen> {
  late final _service = widget.orders ?? CustomerOrderService();
  final _search = TextEditingController();
  Timer? _debounce;
  String _status = 'open';
  List<Map<String, dynamic>> _orders = [];
  int _readyCount = 0;
  bool _loading = true;
  String? _error;

  static const _tabs = {
    'open': 'المفتوحة',
    'waiting': 'بانتظار البضاعة',
    'ready': 'جاهزة للتجهيز',
    'processing': 'قيد التجهيز',
    'invoiced': 'تمت الفوترة',
    'cancelled': 'ملغاة',
    'all': 'الكل',
  };

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (orders, ready) = await _service.list(
        status: _status,
        search: _search.text,
      );
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _readyCount = ready;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? _Wp.danger : _Wp.success,
      ),
    );
  }

  Future<void> _openEditor([Map<String, dynamic>? order]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(
              order == null
                  ? 'طلبية جديدة'
                  : 'تعديل الطلبية ${order['reference']}',
            ),
          ),
          body: CustomerOrderEditor(
            user: widget.user,
            order: order,
            products: widget.products,
            customers: widget.customers,
            closeOnSave: true,
          ),
        ),
      ),
    );
    if (saved == true) unawaited(_load());
  }

  Future<void> _convert(
    Map<String, dynamic> order, {
    bool availableOnly = false,
  }) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text('تحويل الطلبية ${order['reference']} لفاتورة مبيعات'),
          ),
          body: SalesInvoiceScreen(
            user: widget.user,
            products: widget.products,
            customers: widget.customers,
            customerOrder: order,
            availableOnly: availableOnly,
          ),
        ),
      ),
    );
    if (saved == true) {
      _message('تم تحويل الطلبية ${order['reference']} لفاتورة مبيعات.');
    }
    unawaited(_load());
  }

  Future<void> _setStatus(Map<String, dynamic> order, String status) async {
    if (status == 'cancelled') {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('إلغاء الطلبية'),
          content: Text('إلغاء الطلبية ${order['reference']}؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _Wp.danger),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('إلغاء الطلبية'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    try {
      final saved = await _service.setStatus(order, status);
      _message(
        saved['offline_pending'] == true
            ? 'حُفظت حالة الطلبية على هذا الجهاز وستُرسل عند عودة الاتصال.'
            : status == 'cancelled'
            ? 'تم إلغاء الطلبية.'
            : 'تم تحديث حالة الطلبية.',
      );
    } catch (error) {
      _message('$error', error: true);
    }
    unawaited(_load());
  }

  Future<void> _details(Map<String, dynamic> order) async {
    final open = const [
      'new',
      'waiting',
      'ready',
      'processing',
    ].contains(order['status']);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        title: Row(
          children: [
            Expanded(
              child: Text(
                'طلبية ${order['reference']}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            _statusChip(order),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              key: const Key('order-details'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${order['customer_name']}'
                  '${order['visit_date'] != null ? ' · الزيارة ${order['visit_date']}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if ('${order['notes'] ?? ''}'.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.all(8),
                    color: _Wp.warningSoft,
                    child: Text('${order['notes']}'),
                  ),
                const SizedBox(height: 8),
                for (final raw in order['items'] as List? ?? const [])
                  _detailLine(Map<String, dynamic>.from(raw as Map), open),
                const Divider(),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'المجموع',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                    Text(
                      _money(SaleData.number(order['total']) ?? 0),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
                if ((order['invoices'] as List? ?? const []).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'فواتيرها: ${[for (final invoice in order['invoices'] as List) invoice['invoice_number']].join('، ')}',
                      key: const Key('order-invoices'),
                      style: const TextStyle(
                        color: _Wp.success,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actionsOverflowButtonSpacing: 6,
        actions: [
          if (open && order['status'] != 'processing')
            TextButton(
              key: const Key('order-processing'),
              onPressed: () => Navigator.pop(context, 'processing'),
              child: const Text('قيد التجهيز'),
            ),
          if (order['status'] == 'processing')
            TextButton(
              onPressed: () => Navigator.pop(context, 'open'),
              child: const Text('إعادة للانتظار'),
            ),
          if (open)
            TextButton(
              key: const Key('order-cancel'),
              style: TextButton.styleFrom(foregroundColor: _Wp.danger),
              onPressed: () => Navigator.pop(context, 'cancelled'),
              child: const Text('إلغاء الطلبية'),
            ),
          if (order['editable'] == true)
            OutlinedButton(
              key: const Key('order-edit'),
              onPressed: () => Navigator.pop(context, 'edit'),
              child: const Text('تعديل'),
            ),
          if (order['convertible'] == true &&
              (int.tryParse('${order['short_lines'] ?? 0}') ?? 0) > 0 &&
              (int.tryParse('${order['available_lines'] ?? 0}') ?? 0) > 0)
            OutlinedButton(
              key: const Key('order-convert-available'),
              style: OutlinedButton.styleFrom(foregroundColor: _Wp.success),
              onPressed: () => Navigator.pop(context, 'convert-available'),
              child: const Text('فوترة المتوفر فقط'),
            ),
          if (order['convertible'] == true)
            FilledButton.icon(
              key: const Key('order-convert'),
              style: FilledButton.styleFrom(backgroundColor: _Wp.success),
              onPressed: () => Navigator.pop(context, 'convert'),
              icon: const Icon(Icons.receipt_outlined, size: 18),
              label: const Text('تحويل لفاتورة مبيعات'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        await _openEditor(order);
      case 'convert':
        await _convert(order);
      case 'convert-available':
        await _convert(order, availableOnly: true);
      default:
        await _setStatus(order, action);
    }
  }

  Widget _detailLine(Map<String, dynamic> line, bool open) {
    final short = SaleData.number(line['short']) ?? 0;
    final delivered = SaleData.number(line['delivered']) ?? 0;
    final remaining =
        SaleData.number(line['remaining']) ??
        SaleData.number(line['quantity']) ??
        0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${line['name']} × ${_qty(SaleData.number(line['quantity']) ?? 0)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (delivered > 0)
                  Text(
                    'فُوتر ${_qty(delivered)} — الباقي ${_qty(remaining)}',
                    style: const TextStyle(fontSize: 12, color: _Wp.muted),
                  ),
                if (open && remaining > 0)
                  Text(
                    short > 0
                        ? 'ناقص ${_qty(short)} — المتوفر ${_qty(SaleData.number(line['available']) ?? 0)}'
                        : 'متوفر',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: short > 0 ? _Wp.warning : _Wp.success,
                    ),
                  ),
              ],
            ),
          ),
          Text(_money(SaleData.number(line['total']) ?? 0)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: _Wp.bg,
      body: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: _Wp.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.assignment_outlined, color: _Wp.primary),
                      const SizedBox(width: 8),
                      const Text(
                        'الطلبيات',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: _Wp.text,
                        ),
                      ),
                      if (_readyCount > 0) ...[
                        const SizedBox(width: 8),
                        ActionChip(
                          key: const Key('orders-ready-count'),
                          backgroundColor: _Wp.successSoft,
                          side: BorderSide.none,
                          label: Text(
                            '$_readyCount جاهزة للتجهيز',
                            style: const TextStyle(
                              color: _Wp.success,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: () {
                            setState(() => _status = 'ready');
                            unawaited(_load());
                          },
                        ),
                      ],
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تحديث وفحص المخزون',
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                      ),
                      FilledButton.icon(
                        key: const Key('orders-new'),
                        style: FilledButton.styleFrom(
                          backgroundColor: _Wp.success,
                        ),
                        onPressed: () => _openEditor(),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('طلبية جديدة'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final MapEntry(:key, :value) in _tabs.entries)
                  ChoiceChip(
                    label: Text(value),
                    selected: _status == key,
                    onSelected: (_) {
                      setState(() => _status = key);
                      unawaited(_load());
                    },
                  ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'رقم الطلبية أو اسم الزبون...',
                      prefixIcon: Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      _debounce?.cancel();
                      _debounce = Timer(
                        const Duration(milliseconds: 350),
                        _load,
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              // A Material, so the order rows show their ink.
              child: Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  side: const BorderSide(color: _Wp.border),
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('تعذر تحميل الطلبيات: $_error'),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: _load,
                              child: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      )
                    : _orders.isEmpty
                    ? const Center(
                        child: Text(
                          'لا توجد طلبيات.',
                          style: TextStyle(color: _Wp.muted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _orders.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: _Wp.border),
                        itemBuilder: (context, index) {
                          final order = _orders[index];
                          final short =
                              int.tryParse('${order['short_lines'] ?? 0}') ?? 0;
                          return ListTile(
                            key: ValueKey('order-${order['id']}'),
                            dense: true,
                            onTap: () => _details(order),
                            title: Text(
                              '${order['customer_name']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              [
                                '${order['reference']}',
                                if (order['visit_date'] != null)
                                  'الزيارة ${order['visit_date']}',
                                '${(order['items'] as List?)?.length ?? 0} أصناف',
                                if (short > 0 && order['status'] == 'waiting')
                                  'ناقص $short',
                              ].join(' · '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _money(SaleData.number(order['total']) ?? 0),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                _statusChip(order),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// «طلبية جديدة»: the customer, the visit date and the lines asked for. Saving moves
/// neither stock nor the customer's balance; out of stock lines make the order wait
/// for its goods. Without internet the order waits on the device and is sent later.
class CustomerOrderEditor extends StatefulWidget {
  const CustomerOrderEditor({
    super.key,
    required this.user,
    this.order,
    this.products,
    this.customers,
    this.closeOnSave = false,
  });

  final Map<String, dynamic> user;

  /// The open order being changed; a new one when null.
  final Map<String, dynamic>? order;
  final WholesaleService? products;
  final CustomerService? customers;

  /// Returns to the orders list once saved, instead of starting the next order.
  final bool closeOnSave;

  @override
  State<CustomerOrderEditor> createState() => _CustomerOrderEditorState();
}

class _CustomerOrderEditorState extends State<CustomerOrderEditor> {
  late final _productService = widget.products ?? WholesaleService();
  late final _customerService = widget.customers ?? CustomerService();
  late final CheckoutService _checkout;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _notes = TextEditingController();
  ProductCatalog _catalog = ProductCatalog(const []);
  List<dynamic> _parties = [];
  final List<_OrderLine> _lines = [];
  int? _customerId;
  DateTime? _visitDate;
  String _query = '';
  bool _loading = true, _saving = false;
  String? _loadError;
  (String, bool)? _notice;

  int get _branchId =>
      int.tryParse(widget.user['branch_id']?.toString() ?? '') ?? 0;

  int? get _editingId => SaleData.id(widget.order?['id']);

  @override
  void initState() {
    super.initState();
    _checkout = CheckoutService(
      scope: [
        ApiConfig.baseUrl,
        widget.user['tenant_id'],
        widget.user['id'],
        _branchId,
        'customer-order',
      ].join('|'),
      resultKey: 'order',
      offlineEndpoint: 'pos/customer-orders',
      requireOfflineShift: false,
      send: (payload) => ApiClient.post(
        Uri.parse('${ApiConfig.baseUrl}/pos/customer-orders'),
        body: payload,
      ),
    );
    final order = widget.order;
    if (order != null) {
      _customerId = SaleData.id(order['customer_id']);
      _visitDate = DateTime.tryParse('${order['visit_date'] ?? ''}');
      _notes.text = '${order['notes'] ?? ''}';
      for (final raw in order['items'] as List? ?? const []) {
        final item = Map<String, dynamic>.from(raw as Map);
        _lines.add(
          _OrderLine(
            productId: SaleData.id(item['product_id'])!,
            name: '${item['name']}',
            number: item['product_number']?.toString(),
            stock: SaleData.number(item['available']) ?? 0,
            quantity: SaleData.number(item['quantity']) ?? 1,
            price: SaleData.number(item['price']) ?? 0,
          ),
        );
      }
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    _search.dispose();
    _searchFocus.dispose();
    _notes.dispose();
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
        _catalog = ProductCatalog([
          {'products': products},
        ]);
        _parties = [
          for (final party in results[1])
            if ('${(party as Map)['type']}' != 'supplier') party,
        ];
        // The stock on this device is newer than the one the order was saved with.
        final stocks = {
          for (final product in products)
            SaleData.id(product['id']): SaleData.number(
              product['stock_quantity'],
            ),
        };
        for (final line in _lines) {
          line.stock = stocks[line.productId] ?? line.stock;
        }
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

  void _message(String text, {bool error = false}) {
    if (mounted) setState(() => _notice = (text, error));
  }

  List<Map<String, dynamic>> get _results => _query.trim().isEmpty
      ? const []
      : [
          for (final product in _catalog.search(_query, null).take(12))
            Map<String, dynamic>.from(product as Map),
        ];

  void _add(Map<String, dynamic> product) {
    final id = SaleData.id(product['id']);
    if (id == null) return;
    setState(() {
      final existing = _lines.where((line) => line.productId == id).firstOrNull;
      if (existing != null) {
        existing.quantity.text = _qty(existing.quantityValue + 1);
      } else {
        _lines.add(
          _OrderLine(
            productId: id,
            name: '${product['name'] ?? 'صنف'}',
            number: (product['product_number'] ?? product['id'])?.toString(),
            stock: SaleData.number(product['stock_quantity']) ?? 0,
            quantity: 1,
            price: SaleData.number(product['price']) ?? 0,
          ),
        );
      }
      _search.clear();
      _query = '';
    });
    _searchFocus.requestFocus();
  }

  void _submitSearch(String value) {
    final scanned = _catalog.findBarcode(value.trim());
    final match = scanned ?? _results.firstOrNull;
    if (match != null) _add(Map<String, dynamic>.from(match));
  }

  double get _total =>
      _lines.fold(0, (sum, line) => sum + line.quantityValue * line.priceValue);

  Future<void> _save() async {
    if (_saving) return;
    final problem = _customerId == null
        ? 'اختر زبون الطلبية.'
        : _lines.isEmpty
        ? 'أضف صنفاً واحداً على الأقل إلى الطلبية.'
        : _lines.any((line) => line.quantityValue <= 0)
        ? 'كمية كل صنف يجب أن تكون أكبر من صفر.'
        : _lines.any((line) => line.priceValue < 0)
        ? 'أدخل سعراً صحيحاً لكل صنف.'
        : null;
    if (problem != null) {
      _message(problem, error: true);
      return;
    }
    final editing = _editingId;
    if (editing != null &&
        ApiClient.offline.value &&
        !await ApiClient.reachServer(_branchId)) {
      _message('اتصل بالخادم لحفظ تعديل الطلبية.', error: true);
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final customer = _parties
          .whereType<Map>()
          .where((party) => SaleData.id(party['id']) == _customerId)
          .firstOrNull;
      final result = await _checkout.checkout(
        payload: {
          'branch_id': _branchId,
          'order_id': ?editing,
          'customer_id': _customerId,
          if (_visitDate != null) 'visit_date': _day(_visitDate!),
          'notes': _notes.text.trim(),
          'items': [
            for (final line in _lines)
              {
                'product_id': line.productId,
                'quantity': line.quantityValue,
                'price': double.parse(line.priceValue.toStringAsFixed(2)),
              },
          ],
          // Shown on the device's list of what waits to be sent.
          'total_amount': double.parse(_total.toStringAsFixed(2)),
        },
        receiptItems: [
          for (final line in _lines)
            {
              'name': line.name,
              'quantity': line.quantityValue,
              'price': line.priceValue,
            },
        ],
        cashierName: '${widget.user['name'] ?? ''}',
        customerName: customer == null ? null : '${customer['name']}',
        probeWhenOffline: true,
      );
      if (!mounted) return;
      if (result['success'] != true) {
        _message(
          '${result['message'] ?? 'تعذر حفظ الطلبية. تأكد من البيانات وحاول مرة أخرى.'}',
          error: true,
        );
        return;
      }
      final saved = Map<String, dynamic>.from(result['order'] as Map? ?? {});
      final text = result['queued'] == true
          ? 'حُفظت الطلبية على الجهاز دون إنترنت، وستُرسل تلقائياً عند عودة الاتصال.'
          : saved['status'] == 'ready'
          ? 'تم حفظ الطلبية ${saved['reference'] ?? ''}، وكل أصنافها متوفرة.'
          : 'تم حفظ الطلبية ${saved['reference'] ?? ''} بانتظار البضاعة.';
      if (widget.closeOnSave) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(text)));
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        for (final line in _lines) {
          line.dispose();
        }
        _lines.clear();
        _customerId = null;
        _visitDate = null;
        _notes.clear();
      });
      _message(text);
    } catch (error) {
      _message('تعذر حفظ الطلبية: $error', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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

  Widget _header() => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: _Wp.border),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        SizedBox(
          width: 320,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('الزبون'),
              CustomerPicker(
                key: const Key('order-customer'),
                customers: _parties,
                value: _customerId,
                placeholder: 'اختر الزبون',
                onRefresh: _customerService.fetchWholesaleParties,
                onChanged: (value) => setState(() => _customerId = value),
                appearance: (name, chosen) => Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: chosen ? _Wp.successSoft : Colors.white,
                    border: Border.all(
                      color: chosen
                          ? const Color(0xFFA7DCC6)
                          : _Wp.borderStrong,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down, color: _Wp.muted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 170,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('موعد الزيارة القادمة'),
              OutlinedButton.icon(
                key: const Key('order-visit-date'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(34),
                  maximumSize: const Size.fromHeight(34),
                  foregroundColor: _Wp.text,
                  side: const BorderSide(color: _Wp.borderStrong),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _visitDate ?? now,
                    firstDate: DateTime(now.year - 1),
                    lastDate: DateTime(now.year + 2),
                  );
                  if (picked != null) setState(() => _visitDate = picked);
                },
                icon: const Icon(Icons.event, size: 16),
                label: Text(
                  _visitDate == null ? 'اختياري' : _day(_visitDate!),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 320,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('ملاحظات'),
              SizedBox(
                height: 34,
                child: TextField(
                  key: const Key('order-notes'),
                  controller: _notes,
                  maxLength: 2000,
                  style: const TextStyle(fontSize: 13),
                  decoration: _input(hint: 'اختياري...')
                      .copyWith(counterText: ''),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _lineRow(int index, _OrderLine line) {
    final short = line.quantityValue - line.stock;
    Widget field(TextEditingController controller, Key key) => SizedBox(
      width: 90,
      height: 32,
      child: TextField(
        key: key,
        controller: controller,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        decoration: _input().copyWith(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 8,
          ),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 28, child: Text('${index + 1}')),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  short > 0
                      ? 'المخزون ${_qty(line.stock)} — ناقص ${_qty(short)}'
                      : 'المخزون ${_qty(line.stock)} — متوفر',
                  key: ValueKey('order-line-${line.productId}-state'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: short > 0 ? _Wp.warning : _Wp.success,
                  ),
                ),
              ],
            ),
          ),
          field(
            line.quantity,
            ValueKey('order-line-${line.productId}-quantity'),
          ),
          const SizedBox(width: 6),
          field(line.price, ValueKey('order-line-${line.productId}-price')),
          SizedBox(
            width: 90,
            child: Text(
              _money(line.quantityValue * line.priceValue),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'حذف',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _lines.removeAt(index).dispose()),
            icon: const Icon(Icons.close, color: _Wp.danger, size: 20),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('تعذر تحميل الأصناف والزبائن: $_loadError'),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _load,
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      );
    }
    final results = _results;
    final shortLines = _lines
        .where((line) => line.quantityValue > line.stock)
        .length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ColoredBox(
        color: _Wp.bg,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'الطلبية لا تخصم من المخزون ولا تُضاف على حساب الزبون حتى تُحوَّل لفاتورة مبيعات. '
                'يمكن طلب أصناف ليس لها مخزون الآن؛ تبقى الطلبية «بانتظار البضاعة».',
                style: TextStyle(fontSize: 12, color: _Wp.muted),
              ),
              const SizedBox(height: 6),
              _header(),
              if (_notice != null)
                Container(
                  key: const Key('order-notice'),
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _notice!.$2 ? _Wp.dangerSoft : _Wp.successSoft,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _notice!.$1,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _notice!.$2 ? _Wp.danger : _Wp.success,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: _Wp.border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: _Wp.navy,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: DefaultTextStyle.merge(
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                          child: const Row(
                            children: [
                              SizedBox(width: 28, child: Text('#')),
                              Expanded(child: Text('الصنف')),
                              SizedBox(
                                width: 90,
                                child: Text(
                                  'الكمية',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              SizedBox(width: 6),
                              SizedBox(
                                width: 90,
                                child: Text(
                                  'السعر',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              SizedBox(
                                width: 90,
                                child: Text(
                                  'المجموع',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              SizedBox(width: 40),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: _lines.isEmpty
                            ? const Center(
                                child: Text(
                                  'ابحث عن صنف بالأسفل لإضافته للطلبية.',
                                  style: TextStyle(color: _Wp.muted),
                                ),
                              )
                            : ListView.separated(
                                itemCount: _lines.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1, color: _Wp.border),
                                itemBuilder: (_, index) =>
                                    _lineRow(index, _lines[index]),
                              ),
                      ),
                      if (results.isNotEmpty)
                        Container(
                          key: const Key('order-product-results'),
                          constraints: const BoxConstraints(maxHeight: 240),
                          decoration: const BoxDecoration(
                            border: Border(top: BorderSide(color: _Wp.border)),
                          ),
                          child: Material(
                            color: Colors.white,
                            child: ListView(
                              shrinkWrap: true,
                              children: [
                                for (final product in results)
                                  ListTile(
                                    key: ValueKey(
                                      'order-product-${product['id']}',
                                    ),
                                    dense: true,
                                    onTap: () => _add(product),
                                    title: Text('${product['name']}'),
                                    subtitle: Text(
                                      'المخزون ${_qty(SaleData.number(product['stock_quantity']) ?? 0)}',
                                    ),
                                    trailing: Text(
                                      _money(
                                        SaleData.number(product['price']) ?? 0,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      Container(
                        color: _Wp.primarySoft,
                        padding: const EdgeInsets.all(6),
                        child: TextField(
                          key: const Key('order-search'),
                          controller: _search,
                          focusNode: _searchFocus,
                          decoration:
                              _input(
                                hint:
                                    'اسم الصنف أو رقمه أو الباركود ثم Enter...',
                              ).copyWith(
                                prefixIcon: const Icon(Icons.add, size: 18),
                              ),
                          onChanged: (value) => setState(() => _query = value),
                          onSubmitted: _submitSearch,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _Wp.navy,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_lines.length} أصناف'
                        '${shortLines > 0 ? ' · $shortLines ناقصة' : ''}',
                        style: const TextStyle(
                          color: Color(0xFFDBE4F3),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      _money(_total),
                      key: const Key('order-total'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      key: const Key('order-save'),
                      style: FilledButton.styleFrom(
                        backgroundColor: _Wp.success,
                      ),
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.check, size: 18),
                      label: Text(
                        _editingId == null ? 'حفظ الطلبية' : 'حفظ التعديل',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderLine {
  _OrderLine({
    required this.productId,
    required this.name,
    required this.number,
    required this.stock,
    required double quantity,
    required double price,
  }) : quantity = TextEditingController(text: _qty(quantity)),
       price = TextEditingController(text: _qty(price));

  final int productId;
  final String name;
  final String? number;
  double stock;
  final TextEditingController quantity;
  final TextEditingController price;

  double get quantityValue => SaleData.number(quantity.text) ?? 0;
  double get priceValue => SaleData.number(price.text) ?? 0;

  void dispose() {
    quantity.dispose();
    price.dispose();
  }
}
