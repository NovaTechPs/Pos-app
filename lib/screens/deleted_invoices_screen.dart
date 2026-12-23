import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/office_service.dart';
import '../services/stock_service.dart';
import '../widgets/record_filters.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

/// How a salary, a job or an invoice is paid.
const paymentMethods = {
  'cash': 'نقداً',
  'bank_transfer': 'تحويل بنكي',
  'cheque': 'شيك',
};

String _money(Object? value) =>
    (SaleData.number(value) ?? 0).toStringAsFixed(2);

/// «الفواتير المحذوفة»: each deleted invoice can be saved again under its number, or copied as
/// a new one. Both change the stock and balances, so they need the server.
class DeletedInvoicesScreen extends StatefulWidget {
  const DeletedInvoicesScreen({
    super.key,
    this.service = const OfficeService(),
  });
  final OfficeService service;

  @override
  State<DeletedInvoicesScreen> createState() => _DeletedInvoicesScreenState();
}

class _DeletedInvoicesScreenState extends State<DeletedInvoicesScreen> {
  final _list = GlobalKey<RecordListState>();
  Map<String, String> _filters = const {};
  Map<String, String> _kinds = const {};

  Future<Map<String, dynamic>> _load(int _) async {
    final data = await widget.service.deletedInvoices(_filters);
    if (mounted) {
      setState(
        () => _kinds = {
          if (data['kinds'] case final Map kinds)
            for (final kind in kinds.entries) '${kind.key}': '${kind.value}',
        },
      );
    }
    return data;
  }

  Future<void> _open(Map<String, dynamic> row) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _DeletedInvoice(
        kind: '${row['kind']}',
        id: SaleData.id(row['id'])!,
        title: '${_kinds[row['kind']] ?? 'فاتورة'} ${row['number'] ?? ''}',
        service: widget.service,
      ),
    );
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('الفواتير المحذوفة'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RecordList(
        key: _list,
        query: _filters,
        load: _load,
        listKey: 'invoices',
        empty: 'لا توجد فواتير محذوفة.',
        header: RecordFilters(
          filters: _filters,
          onChanged: (filters) => setState(() => _filters = filters),
          searchLabel: 'رقم الفاتورة أو الحساب، ثم Enter',
          choiceKey: 'kind',
          choiceLabel: 'النوع',
          choices: _kinds,
        ),
        itemBuilder: (_, row) => Card(
          child: ListTile(
            title: Text(
              '${_kinds[row['kind']] ?? ''} ${row['number'] ?? ''}'.trim(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                '${row['party'] ?? ''}',
                '${row['branch'] ?? ''}',
                '${row['date'] ?? ''}',
                if (row['deleted_at'] != null) 'حُذفت ${row['deleted_at']}',
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
            trailing: Text(
              _money(row['total']),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: () => _open(row),
          ),
        ),
      ),
    ),
  );
}

/// The lines of a deleted invoice; closes with a message once it was saved again.
class _DeletedInvoice extends StatefulWidget {
  const _DeletedInvoice({
    required this.kind,
    required this.id,
    required this.title,
    required this.service,
  });
  final String kind, title;
  final int id;
  final OfficeService service;

  @override
  State<_DeletedInvoice> createState() => _DeletedInvoiceState();
}

class _DeletedInvoiceState extends State<_DeletedInvoice> {
  late final Future<Map<String, dynamic>> _invoice = widget.service
      .deletedInvoice(widget.kind, widget.id);

  Future<void> _bringBack(
    Map<String, dynamic> invoice, {
    required bool copy,
  }) async {
    final pos = widget.kind == 'pos';
    // A POS return comes back exactly as it was, with its payment.
    final asItWas = widget.kind == 'pos_return';
    final key = OfficeService.once();
    var message = '';
    final saved = await showRecordForm(
      context,
      title: copy
          ? 'حفظ نسخة جديدة من ${widget.title}'
          : 'استرجاع ${widget.title}',
      saveLabel: copy ? 'حفظ النسخة' : 'استرجاع',
      fields: [
        if (!pos && !asItWas)
          RecordField(
            'date',
            'التاريخ',
            initial: copy
                ? StockService.day(DateTime.now())
                : '${invoice['date'] ?? ''}',
            date: true,
            required: true,
          ),
        if (!asItWas) ...[
          RecordField(
            'paid',
            pos ? 'المدفوع (فارغ = كامل المبلغ)' : 'المدفوع الآن',
            initial: pos ? null : '0',
            number: true,
          ),
          const RecordField(
            'payment_method',
            'طريقة الدفع',
            initial: 'cash',
            options: paymentMethods,
            required: true,
          ),
        ],
      ],
      save: (values) async {
        final answer = await widget.service.bringBack(widget.kind, widget.id, {
          for (final value in values.entries)
            if (value.value != null) value.key: value.value,
          ...key,
        }, copy: copy);
        message = '${answer['message'] ?? 'تم الحفظ.'}';
      },
    );
    if (saved && mounted) Navigator.pop(context, message);
  }

  Widget _details(Map<String, dynamic> invoice) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        [
          '${invoice['party'] ?? 'بدون حساب'}',
          '${invoice['date'] ?? ''}',
          if ('${invoice['notes'] ?? ''}'.isNotEmpty) '${invoice['notes']}',
        ].join(' · '),
      ),
      const Divider(),
      for (final line in (invoice['lines'] as List).whereType<Map>())
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text('${line['name'] ?? 'صنف محذوف من المتجر'}'),
          subtitle: Text(
            [
              '${_quantity(line['quantity'])} × ${_money(line['price'])}',
              if ((SaleData.number(line['bonus']) ?? 0) > 0)
                'بونص ${_quantity(line['bonus'])}',
            ].join(' · '),
          ),
          trailing: Text(_money(line['total'])),
        ),
      const Divider(),
      Text(
        'الإجمالي ${_money(invoice['total'])}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(switch (widget.kind) {
        'pos' => 'تُباع من جديد في الوردية المفتوحة الآن.',
        'pos_return' => 'يعود المرتجع كما كان، مع كمياته ومبلغه.',
        _ => 'تعود الكميات ورصيد الحساب، ويُدخل المبلغ المدفوع من جديد.',
      }, style: const TextStyle(fontSize: 12)),
    ],
  );

  static String _quantity(Object? value) {
    final number = SaleData.number(value) ?? 0;
    return number == number.roundToDouble()
        ? number.toStringAsFixed(0)
        : '$number';
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: FutureBuilder(
      future: _invoice,
      builder: (context, answer) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: answer.hasError
                ? Text('${answer.error}')
                : answer.hasData
                ? _details(answer.data!)
                : const LinearProgressIndicator(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إغلاق'),
          ),
          if (answer.hasData) ...[
            if (widget.kind != 'pos_return')
              OutlinedButton(
                onPressed: () => _bringBack(answer.data!, copy: true),
                child: const Text('نسخة جديدة'),
              ),
            FilledButton(
              key: const Key('deleted-restore'),
              onPressed: () => _bringBack(answer.data!, copy: false),
              child: const Text('استرجاع'),
            ),
          ],
        ],
      ),
    ),
  );
}
