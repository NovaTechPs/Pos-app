import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/accounts_service.dart';
import '../services/stock_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/saved_copy_notice.dart';

String _money(Object? value) =>
    (SaleData.number(value) ?? 0).toStringAsFixed(2);

/// «التسوية اليومية»: the cash the day's closed shifts handed over, against what was counted.
/// A day opens from its last copy without internet; approving it needs the server.
class DailySettlementScreen extends StatefulWidget {
  const DailySettlementScreen({
    super.key,
    required this.user,
    this.service = const AccountsService(),
  });
  final Map<String, dynamic> user;
  final AccountsService service;

  @override
  State<DailySettlementScreen> createState() => _DailySettlementScreenState();
}

class _DailySettlementScreenState extends State<DailySettlementScreen> {
  final _cash = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();
  Map<String, dynamic>? _page;
  bool _loading = false;
  String? _error;

  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;
  Map get _day => _page?['day'] as Map? ?? const {};
  double get _expected => SaleData.number(_day['expected_cash']) ?? 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _cash.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final date = _date;
    setState(() {
      _loading = true;
      _error = null;
      _page = null;
    });
    try {
      final page = await widget.service.settlement(
        _branch,
        StockService.day(date),
      );
      if (!mounted || date != _date) return;
      setState(() {
        _page = page;
        _cash.text = _money(_day['actual_cash']);
        _notes.text = '${_day['notes'] ?? ''}';
      });
    } catch (error) {
      if (mounted && date == _date) setState(() => _error = '$error');
    } finally {
      if (mounted && date == _date) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2015),
      lastDate: DateTime.now(),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
    await _load();
  }

  Future<void> _approve() async {
    final cash = SaleData.number(_cash.text);
    if (cash == null || cash < 0) {
      setState(() => _error = 'أدخل النقد الفعلي.');
      return;
    }
    final approved = await showRecordForm(
      context,
      title:
          'اعتماد يومية ${StockService.day(_date)} بنقد فعلي ${_money(cash)}؟ لا يمكن تعديلها بعد الاعتماد.',
      saveLabel: 'اعتماد',
      fields: const [],
      save: (_) => widget.service.approveSettlement(
        _branch,
        StockService.day(_date),
        actualCash: cash,
        expectedCash: _expected,
        notes: _notes.text,
      ),
    );
    if (!approved || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('اعتُمدت اليومية.')));
    await _load();
  }

  Widget _row(String label, String value, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w700, color: color),
        ),
      ],
    ),
  );

  Widget _difference() {
    final value = double.parse(
      ((SaleData.number(_cash.text) ?? 0) - _expected).toStringAsFixed(2),
    );
    return _row(
      value == 0
          ? 'الفرق: مطابق'
          : value < 0
          ? 'عجز'
          : 'زيادة',
      value.abs().toStringAsFixed(2),
      color: value == 0
          ? Colors.green.shade700
          : value < 0
          ? Colors.red.shade700
          : Colors.orange.shade800,
    );
  }

  Widget _shift(Map shift) {
    final open = shift['status'] == 'open';
    final difference = SaleData.number(shift['difference']) ?? 0;
    return Card(
      child: ListTile(
        title: Text('${shift['user'] ?? 'غير محدد'}'),
        subtitle: Text(
          [
            '${shift['opened_at'] ?? ''} — ${shift['closed_at'] ?? ''}',
            'المبيعات ${_money(shift['total_sales'])}',
            if (!open && difference != 0)
              '${difference < 0 ? 'عجز' : 'زيادة'} ${difference.abs().toStringAsFixed(2)}',
          ].join(' · '),
        ),
        trailing: Text(
          open ? 'مفتوح' : _money(shift['actual_cash']),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: open ? Colors.orange.shade800 : null,
          ),
        ),
      ),
    );
  }

  List<Widget> _content() {
    final settled = _day['settled'] == true;
    final open = SaleData.id(_day['open_shifts']) ?? 0;
    final shifts = (_day['shifts'] as List? ?? const []).whereType<Map>();
    return [
      SavedCopyNotice(_page),
      if (settled)
        Card(
          color: Colors.green.shade50,
          child: ListTile(
            leading: Icon(Icons.verified, color: Colors.green.shade800),
            title: const Text('هذه اليومية معتمدة ولا يمكن تعديلها.'),
            subtitle: _day['closed_by'] == null
                ? null
                : Text('اعتمدها ${_day['closed_by']}'),
          ),
        )
      else if (open > 0)
        Card(
          color: Colors.orange.shade50,
          child: ListTile(
            leading: Icon(Icons.warning_amber, color: Colors.orange.shade900),
            title: Text('يوجد $open شيفت مفتوح؛ أغلقه قبل اعتماد اليومية.'),
          ),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _row('المبيعات', _money(_day['total_sales'])),
              _row('المرتجعات', _money(_day['total_returns'])),
              _row('النقد المتوقع', _money(_expected)),
              const SizedBox(height: 8),
              TextField(
                key: const Key('settlement-cash'),
                controller: _cash,
                enabled: !settled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'النقد الفعلي'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              _difference(),
              TextField(
                controller: _notes,
                enabled: !settled,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات',
                  counterText: '',
                ),
              ),
              if (!settled) ...[
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('settlement-approve'),
                  onPressed: open > 0 ? null : _approve,
                  child: const Text('اعتماد اليومية'),
                ),
              ],
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
        child: Text(
          shifts.isEmpty ? 'لا توجد شيفتات في هذا اليوم.' : 'شيفتات اليوم',
        ),
      ),
      for (final shift in shifts) _shift(shift),
    ];
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('التسوية اليومية'),
        actions: [
          TextButton.icon(
            key: const Key('settlement-date'),
            onPressed: _pickDate,
            icon: const Icon(Icons.event, size: 18),
            label: Text(StockService.day(_date)),
          ),
          IconButton(
            tooltip: 'تحديث',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_page != null) ..._content(),
        ],
      ),
    ),
  );
}
