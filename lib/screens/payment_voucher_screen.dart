import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/checkout_service.dart';
import '../services/customer_service.dart';
import '../services/printer_service.dart';
import '../widgets/busy_button_content.dart';
import '../widgets/customer_picker.dart';
import '../widgets/operation_review.dart';

/// «سند دفع»: money paid to a supplier, taken off its balance. «سند صرف» ([expense]): money
/// paid out of the till for an expense (rent, electricity…), with no account, as the web
/// «سند مصروف». Without internet both are kept on the device and sent with the
/// other saved documents (automatically, or by «ترحيل»).
class PaymentVoucherScreen extends StatefulWidget {
  const PaymentVoucherScreen({
    super.key,
    required this.user,
    this.expense = false,
    this.customerService,
  });

  final Map<String, dynamic> user;
  final bool expense;
  final CustomerService? customerService;

  /// The web's expense types (`Payment::EXPENSE_CATEGORIES`); the server accepts only these.
  static const expenseCategories = [
    'دعاية وإعلان',
    'إيجار',
    'كهرباء',
    'مياه',
    'إنترنت واتصالات',
    'صيانة',
    'مواصلات',
    'ضيافة',
    'رسوم بنكية',
    'نثريات',
    'أخرى',
  ];

  @override
  State<PaymentVoucherScreen> createState() => _PaymentVoucherScreenState();
}

class _PaymentVoucherScreenState extends State<PaymentVoucherScreen> {
  late final _parties = widget.customerService ?? CustomerService();
  final _amount = TextEditingController(), _notes = TextEditingController();
  final List<dynamic> _suppliers = [];
  int? _supplierId;
  String? _category;
  String _method = 'cash';
  DateTime _date = DateTime.now();
  bool _loading = false, _saving = false;
  String? _busyAction;

  /// The last voucher saved here, kept for printing again.
  Map<String, dynamic>? _saved;

  /// Keeps each voucher until the server confirms it, and queues it offline.
  late final CheckoutService _checkout;
  Map<String, dynamic>? _record;

  bool get _expense => widget.expense;
  String get _title => _expense ? 'سند صرف' : 'سند دفع';
  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;
  String _money(Object? value) =>
      (SaleData.number(value) ?? 0).toStringAsFixed(2);
  Map? get _supplier => _suppliers
      .cast<Map>()
      .where((row) => SaleData.id(row['id']) == _supplierId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    _checkout = CheckoutService(
      scope: [
        ApiConfig.baseUrl,
        widget.user['tenant_id'],
        widget.user['id'],
        _branch,
        _expense ? 'expense-voucher' : 'payment-voucher',
      ].join('|'),
      resultKey: 'voucher',
      offlineEndpoint: 'vouchers/payments',
      requireOfflineShift: false,
      send: (payload) => ApiClient.post(
        Uri.parse('${ApiConfig.baseUrl}/vouchers/payments'),
        body: payload,
      ),
    );
    unawaited(_readRecord());
    if (!_expense) unawaited(_loadSuppliers());
  }

  Future<void> _readRecord() async {
    try {
      final record = await _checkout.read();
      if (mounted) setState(() => _record = record);
    } catch (_) {
      /* No local record yet. */
    }
  }

  /// A voucher whose save the server never confirmed: checked before another is sent.
  Future<void> _review() async {
    await reviewOperation(context, _checkout);
    await _readRecord();
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// Suppliers first, then accounts that are both, then customers, as the purchase invoice.
  static int _rank(dynamic party) => switch ('${(party as Map)['type']}') {
    'supplier' => 0,
    'both' => 1,
    _ => 2,
  };

  Future<List<dynamic>> _loadSuppliers() async {
    if (mounted) setState(() => _loading = true);
    try {
      final parties = [...await _parties.fetchWholesaleParties()]
        ..sort((a, b) => _rank(a).compareTo(_rank(b)));
      if (mounted) {
        setState(
          () => _suppliers
            ..clear()
            ..addAll(parties),
        );
      }
      return parties;
    } catch (error) {
      _message('تعذر تحميل الموردين: $error');
      return _suppliers;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _message(Object message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$message')));
  }

  void _clear() => setState(() {
    _supplierId = null;
    _category = null;
    _method = 'cash';
    _date = DateTime.now();
    _amount.clear();
    _notes.clear();
  });

  String get _day =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _save({bool print = false}) async {
    if (_saving) return;
    final amount = SaleData.number(_amount.text.trim().replaceAll(',', '.'));
    if (_expense ? _category == null : _supplierId == null) {
      return _message(_expense ? 'اختر نوع المصروف' : 'اختر المورد');
    }
    if (amount == null || amount <= 0 || amount > 999999999) {
      return _message('أدخل مبلغاً صحيحاً');
    }
    if (CheckoutService.needsReview(_record)) {
      return _message('تحقق من السند السابق غير المؤكد قبل حفظ سند جديد.');
    }
    // The supplier's balance before this payment, for a server that does not send it back.
    final supplier = _expense ? null : _supplier;
    final known = SaleData.number(supplier?['current_balance']);
    setState(() {
      _saving = true;
      _busyAction = print ? 'save-print' : 'save';
    });
    try {
      final result = await _checkout.checkout(
        payload: {
          'branch_id': _branch,
          if (_expense)
            'expense_category': _category
          else
            'supplier_id': _supplierId,
          'amount': amount,
          'payment_method': _method,
          'payment_date': _day,
          if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        },
        receiptItems: const [],
        cashierName: '${widget.user['name'] ?? ''}',
        customerName: supplier?['name']?.toString(),
      );
      await _readRecord();
      if (result['success'] != true) {
        _message(result['message'] ?? 'تعذر حفظ $_title.');
        return;
      }
      final queued = result['queued'] == true;
      final voucher = Map<String, dynamic>.from(result['order'] as Map);
      if (supplier != null &&
          known != null &&
          SaleData.number((voucher['party'] as Map?)?['current_balance']) ==
              null) {
        // A payment lowers what is owed to the supplier.
        voucher['party'] = {
          ...supplier,
          ...?voucher['party'] as Map?,
          'current_balance': ((known - amount) * 100).roundToDouble() / 100,
        };
      }
      _saved = voucher;
      if (voucher['party'] is Map) {
        // The list shows the supplier's balance after this payment.
        final party = Map<String, dynamic>.from(voucher['party'] as Map);
        final index = _suppliers.indexWhere(
          (row) => SaleData.id((row as Map)['id']) == SaleData.id(party['id']),
        );
        if (index >= 0) {
          _suppliers[index] = {..._suppliers[index] as Map, ...party};
        }
      }
      _clear();
      _message(
        queued
            ? 'حُفظ $_title ${voucher['voucher_number'] ?? ''} على الجهاز دون إنترنت، وسيُرحّل عند عودة الاتصال أو بالضغط على «ترحيل».'
            : 'تم حفظ $_title ${voucher['voucher_number'] ?? ''}؛ جاهز لسند جديد.',
      );
      if (print) await _print();
    } catch (error) {
      await _readRecord();
      _message('تعذر حفظ $_title: $error');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _busyAction = null;
        });
      }
    }
  }

  /// Prints the last saved voucher on the receipt printer, in the receipt voucher's layout.
  Future<void> _print() async {
    final voucher = _saved;
    if (voucher == null) return;
    final party = voucher['party'];
    final amount = SaleData.number(voucher['amount']) ?? 0;
    final after = party is Map
        ? SaleData.number(party['current_balance'])
        : null;
    try {
      await PrinterService.printReceipt(
        order: {
          ...voucher,
          'type': 'receipt',
          'document_title': _title,
          'invoice_number': voucher['voucher_number'],
          'customer_name': party is Map
              ? party['name']
              : 'مصروف: ${voucher['expense_category'] ?? ''}',
          'party_label': party is Map ? 'اسم المورد' : 'البيان',
          'amount_label': 'المبلغ المدفوع:',
          'show_balances': party is Map && after != null,
          // A payment lowers the supplier's balance: before = after + the amount.
          'current_balance': ?after,
          if (after != null) 'previous_balance': after + amount,
          'total': amount,
          'subtotal': amount,
          'paid_amount': amount,
          'store_name':
              widget.user['tenant']?['name'] ??
              widget.user['tenant_name'] ??
              'Wasla POS',
        },
        items: const [],
        cashierName: '${widget.user['name'] ?? ''}',
      );
    } catch (error) {
      _message('$_title محفوظ؛ تعذرت الطباعة: $error');
    }
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  @override
  Widget build(BuildContext context) {
    final locked = _saving || _loading;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (CheckoutService.needsReview(_record))
                    MaterialBanner(
                      content: Text(
                        '$_title سابق لم يتأكد حفظه؛ تحقق منه قبل حفظ سند آخر.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: locked ? null : _review,
                          child: const Text('التحقق'),
                        ),
                      ],
                    ),
                  Text(
                    _expense
                        ? 'سجّل مصروفاً دُفع من الصندوق (إيجار، كهرباء…). لا يغيّر رصيد أي حساب.'
                        : 'سجّل دفعة لمورد؛ يُخصم المبلغ من رصيده.',
                    style: const TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  if (_expense)
                    DropdownButtonFormField<String>(
                      key: ValueKey('expense-category-$_category'),
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'نوع المصروف',
                      ),
                      items: [
                        for (final category
                            in PaymentVoucherScreen.expenseCategories)
                          DropdownMenuItem(
                            value: category,
                            child: Text(category),
                          ),
                      ],
                      onChanged: locked
                          ? null
                          : (value) => setState(() => _category = value),
                    )
                  else ...[
                    IgnorePointer(
                      ignoring: locked,
                      child: CustomerPicker(
                        customers: _suppliers,
                        onRefresh: _loadSuppliers,
                        value: _supplierId,
                        label: 'المورد',
                        onChanged: (id) => setState(() => _supplierId = id),
                      ),
                    ),
                    if (_supplier != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'رصيد المورد: ${_money(_supplier!['current_balance'])}',
                        ),
                      ),
                  ],
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تاريخ السند'),
                    subtitle: Text('${_date.year}/${_date.month}/${_date.day}'),
                    trailing: const Icon(Icons.calendar_month),
                    onTap: locked ? null : _pickDate,
                  ),
                  TextField(
                    key: const Key('payment-voucher-amount'),
                    controller: _amount,
                    enabled: !locked,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ المدفوع',
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('payment-method-$_method'),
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
                    onChanged: locked
                        ? null
                        : (value) => setState(() => _method = value!),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _notes,
                    enabled: !locked,
                    maxLines: 3,
                    maxLength: 5000,
                    decoration: const InputDecoration(labelText: 'ملاحظات'),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        key: const Key('payment-voucher-save-print'),
                        onPressed: locked ? null : () => _save(print: true),
                        child: BusyButtonContent(
                          busy: _saving && _busyAction == 'save-print',
                          label: 'حفظ وطباعة',
                          busyLabel: 'جاري الحفظ…',
                        ),
                      ),
                      OutlinedButton(
                        key: const Key('payment-voucher-save'),
                        onPressed: locked ? null : () => _save(),
                        child: BusyButtonContent(
                          busy: _saving && _busyAction == 'save',
                          label: 'حفظ',
                          busyLabel: 'جاري الحفظ…',
                        ),
                      ),
                      if (_saved != null)
                        OutlinedButton(
                          onPressed: locked ? null : _print,
                          child: Text(
                            'طباعة آخر سند ${_saved!['voucher_number'] ?? ''}',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
