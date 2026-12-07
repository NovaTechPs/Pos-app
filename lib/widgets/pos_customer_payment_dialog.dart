part of 'pos_workspace.dart';

/// What the cashier chose in «كم دفع الزبون؟»: the amount paid now (the rest goes on the
/// customer's account), or to drop a customer picked by mistake and save a cash sale.
class CustomerPayment {
  const CustomerPayment.paid(double this.amount) : removeCustomer = false;
  const CustomerPayment.removeCustomer() : amount = null, removeCustomer = true;

  final double? amount;
  final bool removeCustomer;
}

/// The web POS «كم دفع الزبون؟» window, asked when an invoice with a customer is saved.
/// Null when the cashier closes it: nothing is saved.
Future<CustomerPayment?> showCustomerPaymentDialog(
  BuildContext context, {
  required double total,
  String? customerName,
}) => showDialog<CustomerPayment>(
  context: context,
  barrierColor: const Color(0xBF020617),
  builder: (_) =>
      _CustomerPaymentDialog(total: total, customerName: customerName),
);

class _CustomerPaymentDialog extends StatefulWidget {
  const _CustomerPaymentDialog({required this.total, this.customerName});
  final double total;
  final String? customerName;

  @override
  State<_CustomerPaymentDialog> createState() => _CustomerPaymentDialogState();
}

class _CustomerPaymentDialogState extends State<_CustomerPaymentDialog> {
  // Unpaid by default: the whole invoice goes on the customer's account unless the
  // cashier types what was paid (the text is selected, so typing replaces it).
  late final _amount = TextEditingController(text: _format(0));

  static String _format(double value) => value.toStringAsFixed(2);
  static double _round(double value) => (value * 100).roundToDouble() / 100;

  @override
  void initState() {
    super.initState();
    _amount.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _amount.text.length,
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _paid {
    final value = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (value == null || value < 0 || value > widget.total + 0.004) return null;
    return _round(value);
  }

  void _set(double value) => setState(() {
    _amount.text = _format(_round(value));
    _amount.selection = TextSelection.collapsed(offset: _amount.text.length);
  });

  void _save() {
    final paid = _paid;
    if (paid == null) return;
    Navigator.of(context).pop(CustomerPayment.paid(paid));
  }

  Widget _tile(
    String label,
    String value,
    Color border,
    Color fill,
    Color color,
  ) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: _Web.text(11, weight: FontWeight.w900, color: color),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: _Web.text(
              20,
              weight: FontWeight.w900,
              color: color,
              mono: true,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _choice(
    String key,
    String title,
    String note,
    double value,
    Color border,
    Color fill,
    Color color,
  ) => Expanded(
    child: InkWell(
      key: Key(key),
      onTap: () => _set(value),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: _Web.text(12, weight: FontWeight.w900, color: color),
            ),
            const SizedBox(height: 4),
            Text(note, style: _Web.text(11, color: color)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final paid = _paid;
    final remaining = paid == null ? null : math.max(0.0, widget.total - paid);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        key: const Key('pos-customer-payment-dialog'),
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 448),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'كم دفع الزبون؟',
                            style: _Web.text(
                              15,
                              weight: FontWeight.w900,
                              color: _Web.slate900,
                            ),
                          ),
                          if (widget.customerName != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              widget.customerName!,
                              style: _Web.text(
                                12,
                                weight: FontWeight.w900,
                                color: _Web.blue700,
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            'يُسجّل في الشيفت المبلغ المدفوع فقط، والباقي على حساب الزبون. أدخل صفرًا للبيع الآجل.',
                            style: _Web.text(11, color: _Web.slate400),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: _Web.slate400),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _tile(
                      'إجمالي الفاتورة',
                      _format(widget.total),
                      _Web.slate200,
                      _Web.slate50,
                      _Web.slate900,
                    ),
                    const SizedBox(width: 8),
                    _tile(
                      'المبلغ المدفوع',
                      paid == null ? '—' : _format(paid),
                      _Web.indigo100,
                      _Web.indigo50,
                      _Web.indigo700,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _choice(
                      'pos-customer-paid-none',
                      'لم يدفع',
                      '0.00',
                      0,
                      _Web.slate200,
                      Colors.white,
                      _Web.slate700,
                    ),
                    const SizedBox(width: 8),
                    _choice(
                      'pos-customer-paid-half',
                      'جزء',
                      'نصف المبلغ',
                      widget.total / 2,
                      _Web.amber200,
                      _Web.amber50,
                      _Web.amber700,
                    ),
                    const SizedBox(width: 8),
                    _choice(
                      'pos-customer-paid-full',
                      'كامل',
                      'دفع كامل',
                      widget.total,
                      _Web.emerald200,
                      _Web.emerald50,
                      _Web.emerald700,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'أو أدخل المبلغ يدوياً',
                  style: _Web.text(
                    11,
                    weight: FontWeight.w900,
                    color: _Web.slate600,
                  ),
                ),
                const SizedBox(height: 4),
                TextField(
                  key: const Key('pos-customer-paid-amount'),
                  controller: _amount,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                  style: _Web.text(
                    20,
                    weight: FontWeight.w900,
                    color: _Web.indigo700,
                    mono: true,
                  ),
                  decoration: _Web.field(
                    border: paid == null ? _Web.red600 : _Web.indigo100,
                    borderWidth: 2,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 12,
                  ),
                  decoration: BoxDecoration(
                    color: _Web.slate50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    paid == null
                        ? 'المبلغ المدفوع يجب أن يكون بين صفر وإجمالي الفاتورة.'
                        : 'المتبقي بعد الدفع على حساب الزبون: ${_format(remaining!)}',
                    key: const Key('pos-customer-paid-remaining'),
                    textAlign: TextAlign.center,
                    style: _Web.text(
                      12,
                      weight: FontWeight.w900,
                      color: paid == null ? _Web.red600 : _Web.rose600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    key: const Key('pos-customer-paid-save'),
                    onPressed: paid == null ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: _Web.indigo500,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'تأكيد وحفظ الفاتورة',
                      style: _Web.text(
                        13,
                        weight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('pos-customer-paid-remove-customer'),
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(const CustomerPayment.removeCustomer()),
                  child: Text(
                    'إزالة الزبون وحفظها نقداً',
                    style: _Web.text(
                      12,
                      weight: FontWeight.w900,
                      color: _Web.rose600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
