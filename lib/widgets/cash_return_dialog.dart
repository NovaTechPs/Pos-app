import 'package:flutter/material.dart';

import '../models/sale_data.dart';

/// Web «حالة الصنف المرتجع»: a returned item goes back on sale or is damaged.
const cashReturnConditions = {
  'resellable': 'صالح لإعادة البيع',
  'damaged': 'تالف',
};

class CashReturnDecision {
  const CashReturnDecision({
    required this.conditions,
    required this.reason,
    required this.refund,
    required this.paymentMethod,
  });

  /// Condition of each returned line, in the order of the lines given.
  final List<String> conditions;
  final String reason;

  /// «المصروف»: the money handed back to the customer.
  final double refund;
  final String paymentMethod;
}

/// The web cash return: every returned line gets its condition, then the
/// reason, the amount paid out and how it is paid.
Future<CashReturnDecision?> showCashReturnDialog(
  BuildContext context, {
  required List<Map<String, dynamic>> lines,
  required double total,
  required String paymentMethod,
  required bool hasCustomer,
}) => showDialog<CashReturnDecision>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _CashReturnDialog(
    lines: lines,
    total: total,
    paymentMethod: paymentMethod,
    hasCustomer: hasCustomer,
  ),
);

class _CashReturnDialog extends StatefulWidget {
  const _CashReturnDialog({
    required this.lines,
    required this.total,
    required this.paymentMethod,
    required this.hasCustomer,
  });

  final List<Map<String, dynamic>> lines;
  final double total;
  final String paymentMethod;
  final bool hasCustomer;

  @override
  State<_CashReturnDialog> createState() => _CashReturnDialogState();
}

class _CashReturnDialogState extends State<_CashReturnDialog> {
  late final List<String> _conditions = [
    for (final _ in widget.lines) 'resellable',
  ];
  final _reason = TextEditingController();
  late final _refund = TextEditingController(
    text: widget.total.toStringAsFixed(2),
  );
  late String _method = widget.paymentMethod;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    _refund.dispose();
    super.dispose();
  }

  void _confirm() {
    final refund = _refund.text.trim().isEmpty
        ? 0.0
        : SaleData.number(_refund.text);
    if (refund == null || refund < 0 || refund > widget.total + .005) {
      setState(() => _error = 'المصروف بين 0 وقيمة المرتجع.');
      return;
    }
    // Without a customer account the difference has nowhere to go.
    if (!widget.hasCustomer && (widget.total - refund).abs() > .005) {
      setState(
        () => _error = 'اختر عميلاً عند صرف مبلغ أقل من قيمة المرتجع.',
      );
      return;
    }
    Navigator.pop(
      context,
      CashReturnDecision(
        conditions: List.of(_conditions),
        reason: _reason.text.trim(),
        refund: double.parse(refund.toStringAsFixed(2)),
        paymentMethod: _method,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تأكيد المرتجع'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('حدّد حالة كل صنف مرتجع:'),
            const SizedBox(height: 8),
            for (final (index, line) in widget.lines.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${line['name'] ?? 'صنف'} × ${SaleData.number(line['quantity'])?.abs() ?? 0}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      key: ValueKey('return-condition-$index'),
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        initialValue: _conditions[index],
                        isDense: true,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: [
                          for (final entry in cashReturnConditions.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => _conditions[index] = value ?? 'resellable',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              key: const Key('return-reason'),
              controller: _reason,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'سبب المرتجع'),
            ),
            const SizedBox(height: 12),
            Text(
              'قيمة المرتجع: ${widget.total.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('return-refund'),
                    controller: _refund,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'المصروف'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _method,
                    decoration: const InputDecoration(
                      labelText: 'طريقة صرف المرتجع',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                      DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                      DropdownMenuItem(
                        value: 'bank_transfer',
                        child: Text('تحويل'),
                      ),
                      DropdownMenuItem(value: 'cheque', child: Text('شيك')),
                    ],
                    onChanged: (value) =>
                        setState(() => _method = value ?? 'cash'),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        key: const Key('return-confirm'),
        onPressed: _confirm,
        style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
        child: const Text('حفظ المرتجع وصرف المبلغ'),
      ),
    ],
  );
}
