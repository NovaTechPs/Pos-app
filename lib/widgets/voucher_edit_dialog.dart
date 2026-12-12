import 'package:flutter/material.dart';

import '../services/voucher_edit_service.dart';

/// Opens a saved receipt or payment voucher to change; true when it was saved.
Future<bool> showVoucherEditor(
  BuildContext context,
  int id, {
  VoucherEditService service = const VoucherEditService(),
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _VoucherEditDialog(id: id, service: service),
    ) ??
    false;

class _VoucherEditDialog extends StatefulWidget {
  const _VoucherEditDialog({required this.id, required this.service});
  final int id;
  final VoucherEditService service;

  @override
  State<_VoucherEditDialog> createState() => _VoucherEditDialogState();
}

class _VoucherEditDialogState extends State<_VoucherEditDialog> {
  static const _methods = {
    'cash': 'نقداً',
    'card': 'بطاقة',
    'bank_transfer': 'تحويل بنكي',
    'cheque': 'شيك',
  };

  Map<String, dynamic>? _voucher;
  String? _error;
  bool _saving = false;
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();
  String _method = 'cash';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  static String _trim(num value) => value == value.roundToDouble()
      ? '${value.toInt()}'
      : value.toStringAsFixed(2);

  Future<void> _load() async {
    setState(() {
      _error = null;
      _voucher = null;
    });
    try {
      final voucher = await widget.service.fetch(widget.id);
      if (!mounted) return;
      setState(() {
        _voucher = voucher;
        _amount.text = _trim(num.tryParse('${voucher['amount']}') ?? 0);
        _notes.text = '${voucher['notes'] ?? ''}';
        _date =
            DateTime.tryParse('${voucher['payment_date']}') ?? DateTime.now();
        _method = _methods.containsKey(voucher['payment_method'])
            ? '${voucher['payment_method']}'
            : 'cash';
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'تعذر فتح السند. السندات تُفتح من السيرفر، فتأكد من الاتصال '
              'بالإنترنت ثم اضغط «إعادة المحاولة».\n$error',
        );
      }
    }
  }

  String get _dateText =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغ السند.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final (message, _) = await widget.service.save(
        widget.id,
        amount: amount,
        date: _dateText,
        method: _method,
        notes: _notes.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = 'تعذر حفظ السند: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final voucher = _voucher;
    final editable = voucher?['editable'] == true;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(
          voucher == null
              ? 'السند'
              : '${voucher['title']} ${voucher['voucher_number'] ?? ''}',
        ),
        content: SizedBox(
          width: 460,
          child: voucher == null && _error == null
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    heightFactor: 1,
                    child: CircularProgressIndicator(),
                  ),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (voucher != null) ...[
                        Text('الطرف: ${voucher['party'] ?? '—'}'),
                        if (voucher['linked'] != null)
                          Text(
                            'على الفاتورة: ${voucher['linked']}',
                            style: const TextStyle(color: Color(0xFF64748B)),
                          ),
                        if (!editable && voucher['refusal'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${voucher['refusal']}',
                              key: const Key('voucher-refusal'),
                              style: const TextStyle(color: Color(0xFFB45309)),
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('voucher-amount'),
                          controller: _amount,
                          enabled: editable,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'المبلغ',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('voucher-date'),
                                onPressed: !editable
                                    ? null
                                    : () async {
                                        final picked = await showDatePicker(
                                          context: context,
                                          initialDate: _date,
                                          firstDate: DateTime(2000),
                                          lastDate: DateTime(2100),
                                        );
                                        if (picked != null) {
                                          setState(() => _date = picked);
                                        }
                                      },
                                icon: const Icon(Icons.event, size: 18),
                                label: Text(_dateText),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: const Key('voucher-method'),
                                initialValue: _method,
                                decoration: const InputDecoration(
                                  labelText: 'طريقة الدفع',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  for (final entry in _methods.entries)
                                    DropdownMenuItem(
                                      value: entry.key,
                                      child: Text(entry.value),
                                    ),
                                ],
                                onChanged: editable
                                    ? (value) => setState(
                                        () => _method = value ?? 'cash',
                                      )
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('voucher-notes'),
                          controller: _notes,
                          enabled: editable,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'ملاحظات',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            _error!,
                            key: const Key('voucher-error'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          if (voucher == null && _error != null)
            TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('إغلاق'),
          ),
          if (editable)
            FilledButton.icon(
              key: const Key('voucher-save'),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('حفظ التعديل'),
            ),
        ],
      ),
    );
  }
}
