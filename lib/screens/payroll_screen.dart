import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/api_exception.dart';
import '../services/office_service.dart';
import '../services/stock_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';
import '../widgets/saved_copy_notice.dart';
import 'deleted_invoices_screen.dart' show paymentMethods;

const _periodStatus = {
  'draft': 'مسودة',
  'processing': 'محتسبة',
  'approved': 'معتمدة',
  'paid': 'مدفوعة',
};
const _requestStatus = {
  'pending': 'بانتظار الموافقة',
  'approved': 'معتمد',
  'rejected': 'مرفوض',
  'cancelled': 'ملغى',
};
const _leaves = {
  'annual': 'سنوية',
  'sick': 'مرضية',
  'emergency': 'طارئة',
  'unpaid': 'بدون راتب',
};
const _kinds = {'bonus': 'مكافأة', 'deduction': 'خصم'};

String _money(Object? value) =>
    (SaleData.number(value) ?? 0).toStringAsFixed(2);

const _bold = TextStyle(fontWeight: FontWeight.w700);

/// «الرواتب»: the payrolls of each period, an employee's account for a month, bonuses and
/// deductions, leave and departure requests, and one-off jobs. Bonuses and deductions can be
/// added without internet; the rest is then shown from its last copy.
class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key, this.service = const OfficeService()});
  final OfficeService service;

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  final _periods = GlobalKey<RecordListState>();
  final _adjustments = GlobalKey<RecordListState>();
  final _requests = GlobalKey<RecordListState>();
  final _jobs = GlobalKey<RecordListState>();
  Map _can = const {};
  Map<Object, String> _categories = const {};
  String _requestType = 'leave';

  OfficeService get _service => widget.service;

  void _message(Object text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$text')));
    }
  }

  Future<Map<String, dynamic>> _loadPeriods(int _) async {
    final data = await _service.periods();
    if (mounted) setState(() => _can = data['can'] as Map? ?? const {});
    return data;
  }

  /// Asks for [fields] after reading the employees, then reads [list] again.
  Future<void> _ask(
    String title,
    List<RecordField> Function(Map<Object, String> employees) fields,
    Future<String> Function(
      Map<String, dynamic> values,
      Map<Object, String> employees,
    )
    save,
    GlobalKey<RecordListState> list,
  ) async {
    final Map<Object, String> employees;
    try {
      employees = _names(await _service.payrollEmployees());
    } catch (error) {
      return _message(error);
    }
    if (!mounted) return;
    var message = '';
    final saved = await showRecordForm(
      context,
      title: title,
      fields: fields(employees),
      save: (values) async => message = await save(values, employees),
    );
    if (saved) _message(message);
    // Also after a lost answer: the list shows whether it was saved.
    unawaited(list.currentState?.reload());
  }

  Future<void> _delete(
    String title,
    Future<void> Function() delete,
    GlobalKey<RecordListState> list,
  ) async {
    await showRecordForm(
      context,
      title: title,
      saveLabel: 'حذف',
      fields: const [],
      save: (_) => delete(),
    );
    unawaited(list.currentState?.reload());
  }

  static RecordField _employee(Map<Object, String> employees) =>
      RecordField('employee_id', 'الموظف', options: employees, required: true);

  static RecordField _day(String name, String label) => RecordField(
    name,
    label,
    initial: StockService.day(DateTime.now()),
    date: true,
    required: true,
  );

  // Periods ----------------------------------------------------------------

  Future<void> _addPeriod() async {
    final now = DateTime.now();
    final key = OfficeService.once();
    final saved = await showRecordForm(
      context,
      title: 'فترة رواتب جديدة',
      fields: [
        RecordField(
          'title',
          'العنوان',
          initial: 'رواتب ${now.month}/${now.year}',
          required: true,
        ),
        RecordField(
          'start_date',
          'من',
          initial: StockService.day(DateTime(now.year, now.month)),
          date: true,
          required: true,
        ),
        RecordField(
          'end_date',
          'إلى',
          initial: StockService.day(DateTime(now.year, now.month + 1, 0)),
          date: true,
          required: true,
        ),
      ],
      save: (values) => _service.addPeriod({...values, ...key}),
    );
    if (saved) _message('أُنشئت الفترة. افتحها لاحتساب الرواتب.');
    unawaited(_periods.currentState?.reload());
  }

  Widget _periodCard(Map<String, dynamic> period) => Card(
    child: ListTile(
      title: Text('${period['title']}', style: _bold),
      subtitle: Text(
        [
          '${period['start_date']} — ${period['end_date']}',
          _periodStatus[period['status']] ?? '${period['status']}',
          '${period['employees']} موظف',
          'مدفوع ${_money(period['paid'])}',
        ].join(' · '),
      ),
      trailing: Text(_money(period['net']), style: _bold),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => PayrollPeriodScreen(
              id: SaleData.id(period['id'])!,
              can: _can,
              service: _service,
            ),
          ),
        );
        unawaited(_periods.currentState?.reload());
      },
    ),
  );

  // Bonuses and deductions -------------------------------------------------

  Future<Map<String, dynamic>> _loadAdjustments(int _) async {
    final data = await _service.adjustments();
    if (mounted) {
      setState(
        () => _categories = {
          if (data['categories'] case final Map categories)
            for (final category in categories.entries)
              '${category.key}': '${category.value}',
        },
      );
    }
    return data;
  }

  Future<void> _addAdjustment() => _ask(
    'مكافأة أو خصم',
    (employees) => [
      const RecordField(
        'kind',
        'النوع',
        initial: 'bonus',
        options: _kinds,
        required: true,
      ),
      _employee(employees),
      RecordField(
        'category',
        'سبب الخصم',
        initial: 'other',
        options: _categories,
        shownIf: (choices) => choices['kind'] == 'deduction',
      ),
      const RecordField(
        'amount',
        'المبلغ',
        number: true,
        positive: true,
        required: true,
      ),
      _day('date', 'التاريخ'),
      const RecordField('reason', 'البيان', required: true),
    ],
    (values, employees) async {
      final sent = await _service.addAdjustment({
        for (final value in values.entries)
          if (value.key != 'category' || values['kind'] == 'deduction')
            value.key: value.value,
      }, employeeName: employees[values['employee_id']] ?? '');
      return sent == null ? keptOnDevice : '${sent['message'] ?? 'تم الحفظ.'}';
    },
    _adjustments,
  );

  Widget _adjustmentCard(Map<String, dynamic> row) {
    final id = SaleData.id(row['id']);
    final bonus = row['kind'] == 'bonus';
    return Card(
      child: ListTile(
        title: Text('${row['employee_name']}', style: _bold),
        subtitle: Text(
          [
            _kinds[row['kind']] ?? '',
            if (!bonus) _categories[row['category']] ?? '',
            '${row['date']}',
            '${row['reason'] ?? ''}',
            if (id == null) 'بانتظار الإرسال',
          ].where((part) => part.isNotEmpty).join(' · '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${bonus ? '+' : '−'}${_money(row['amount'])}',
              style: _bold.copyWith(
                color: bonus ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
            if (id != null && _can['edit'] == true)
              IconButton(
                tooltip: 'حذف',
                onPressed: () => _delete(
                  'حذف ${_kinds[row['kind']]} ${row['employee_name']}؟',
                  () => _service.deleteAdjustment('${row['kind']}', id),
                  _adjustments,
                ),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
    );
  }

  // Leave and departure requests -------------------------------------------

  Future<void> _addRequest() {
    final leave = _requestType == 'leave';
    final type = _requestType;
    final key = OfficeService.once();
    return _ask(
      leave ? 'تسجيل إجازة' : 'تسجيل مغادرة',
      (employees) => [
        _employee(employees),
        if (leave) ...[
          const RecordField(
            'type',
            'نوع الإجازة',
            initial: 'annual',
            options: _leaves,
            required: true,
          ),
          _day('start_date', 'من'),
          _day('end_date', 'إلى'),
        ] else ...[
          _day('date', 'التاريخ'),
          const RecordField(
            'start_time',
            'من الساعة (مثل 09:30)',
            required: true,
          ),
          const RecordField(
            'end_time',
            'إلى الساعة (مثل 14:00)',
            required: true,
          ),
          const RecordField(
            'ends_next_day',
            'تنتهي في',
            initial: false,
            options: {false: 'اليوم نفسه', true: 'اليوم التالي'},
            required: true,
          ),
          const RecordField(
            'is_deductible',
            'الخصم من الراتب',
            initial: true,
            options: {true: 'تُخصم', false: 'لا تُخصم'},
            required: true,
          ),
        ],
        const RecordField('reason', 'السبب'),
      ],
      (values, _) async {
        final sent = await _service.addRequest(type, {
          ...values,
          for (final time in ['start_time', 'end_time'])
            if (values[time] != null) time: _time('${values[time]}'),
          ...key,
        });
        return '${sent['message'] ?? 'تم التسجيل.'}';
      },
      _requests,
    );
  }

  /// «9:30» as the server reads it: «09:30».
  static String _time(String text) {
    final parts = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
    if (parts == null ||
        int.parse(parts[1]!) > 23 ||
        int.parse(parts[2]!) > 59) {
      throw const ApiException('اكتب الوقت بنظام 24 ساعة، مثل 09:30 أو 14:00.');
    }
    return '${parts[1]!.padLeft(2, '0')}:${parts[2]}';
  }

  Future<void> _review(Map<String, dynamic> row, bool approve) async {
    final done = await showRecordForm(
      context,
      title: '${approve ? 'اعتماد' : 'رفض'} طلب ${row['employee_name']}؟',
      saveLabel: approve ? 'اعتماد' : 'رفض',
      fields: const [],
      save: (_) => _service.review(
        _requestType,
        SaleData.id(row['id'])!,
        approve: approve,
      ),
    );
    if (done) _message(approve ? 'تم اعتماد الطلب.' : 'تم رفض الطلب.');
    unawaited(_requests.currentState?.reload());
  }

  Widget _requestCard(Map<String, dynamic> row) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: Text('${row['employee_name']}', style: _bold),
          subtitle: Text(
            [
              if (row['type'] != null) ...[
                'إجازة ${_leaves[row['type']] ?? row['type']}',
                '${row['start_date']} — ${row['end_date']}',
              ] else ...[
                '${row['date']}',
                '${row['start_time']} — ${row['end_time']}',
                row['is_deductible'] == true ? 'تُخصم' : 'لا تُخصم',
              ],
              if ('${row['reason'] ?? ''}'.isNotEmpty) '${row['reason']}',
            ].join(' · '),
          ),
          trailing: Text(_requestStatus[row['status']] ?? '${row['status']}'),
        ),
        if (row['status'] == 'pending' && _can['edit'] == true)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => _review(row, true),
                  child: const Text('اعتماد'),
                ),
                OutlinedButton(
                  onPressed: () => _review(row, false),
                  child: const Text('رفض'),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  // One-off jobs -----------------------------------------------------------

  Future<void> _addJob() async {
    final key = OfficeService.once();
    final saved = await showRecordForm(
      context,
      title: 'عمل مؤقت (يُدفع الآن بسند صرف)',
      saveLabel: 'حفظ ودفع',
      fields: [
        const RecordField('worker_name', 'اسم العامل', required: true),
        const RecordField('worker_phone', 'الهاتف'),
        const RecordField('title', 'العمل', required: true),
        _day('job_date', 'التاريخ'),
        const RecordField(
          'amount',
          'الأجرة',
          number: true,
          positive: true,
          required: true,
        ),
        const RecordField(
          'payment_method',
          'طريقة الدفع',
          initial: 'cash',
          options: paymentMethods,
          required: true,
        ),
        const RecordField('notes', 'ملاحظات'),
      ],
      save: (values) => _service.addCasualJob({...values, ...key}),
    );
    if (saved) _message('سُجّل العمل ودُفعت أجرته بسند صرف.');
    unawaited(_jobs.currentState?.reload());
  }

  Widget _jobCard(Map<String, dynamic> job) => Card(
    child: ListTile(
      title: Text('${job['title']} — ${job['worker_name']}', style: _bold),
      subtitle: Text(
        [
          '${job['job_date']}',
          paymentMethods[job['payment_method']] ?? '${job['payment_method']}',
          if ('${job['notes'] ?? ''}'.isNotEmpty) '${job['notes']}',
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_money(job['amount']), style: _bold),
          if (_can['edit'] == true)
            IconButton(
              tooltip: 'حذف',
              onPressed: () => _delete(
                'حذف «${job['title']}» وسند صرفه؟',
                () => _service.deleteCasualJob(SaleData.id(job['id'])!),
                _jobs,
              ),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    ),
  );

  Widget _add(String label, bool allowed, VoidCallback onPressed) => !allowed
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: FilledButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.add),
            label: Text(label),
          ),
        );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الرواتب'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'المسيرات'),
              Tab(text: 'حساب موظف'),
              Tab(text: 'المكافآت والخصومات'),
              Tab(text: 'الإجازات والمغادرات'),
              Tab(text: 'أعمال مؤقتة'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            RecordList(
              key: _periods,
              load: _loadPeriods,
              listKey: 'periods',
              empty: 'لا توجد فترات رواتب.',
              header: _add('فترة جديدة', _can['create'] == true, _addPeriod),
              itemBuilder: (_, period) => _periodCard(period),
            ),
            _Ledger(service: _service),
            RecordList(
              key: _adjustments,
              load: _loadAdjustments,
              listKey: 'adjustments',
              empty: 'لا توجد مكافآت أو خصومات.',
              header: _add(
                'مكافأة أو خصم',
                _can['edit'] == true,
                _addAdjustment,
              ),
              itemBuilder: (_, row) => _adjustmentCard(row),
            ),
            RecordList(
              key: _requests,
              query: _requestType,
              load: (page) => _service.requests(_requestType, page),
              listKey: 'requests',
              empty: 'لا توجد طلبات.',
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'leave', label: Text('الإجازات')),
                      ButtonSegment(
                        value: 'departure',
                        label: Text('المغادرات'),
                      ),
                    ],
                    selected: {_requestType},
                    onSelectionChanged: (picked) =>
                        setState(() => _requestType = picked.single),
                  ),
                  const SizedBox(height: 8),
                  _add(
                    _requestType == 'leave' ? 'تسجيل إجازة' : 'تسجيل مغادرة',
                    _can['edit'] == true,
                    _addRequest,
                  ),
                ],
              ),
              itemBuilder: (_, row) => _requestCard(row),
            ),
            RecordList(
              key: _jobs,
              load: (_) => _service.casualJobs(),
              listKey: 'jobs',
              empty: 'لا توجد أعمال مؤقتة.',
              header: _add('عمل مؤقت', _can['pay'] == true, _addJob),
              itemBuilder: (_, job) => _jobCard(job),
            ),
          ],
        ),
      ),
    ),
  );
}

Map<Object, String> _names(Map<String, dynamic> data) => {
  for (final row in (data['employees'] as List).whereType<Map>())
    SaleData.id(row['id'])!: '${row['name']}',
};

/// What an employee earned, was deducted and was paid in a month.
class _Ledger extends StatefulWidget {
  const _Ledger({required this.service});
  final OfficeService service;

  @override
  State<_Ledger> createState() => _LedgerState();
}

class _LedgerState extends State<_Ledger> {
  static const _rows = {
    'daily_rate': 'أجر اليوم',
    'actual_worked_days': 'أيام العمل',
    'paid_leave_days': 'إجازات مدفوعة (أيام)',
    'unpaid_absent_days': 'غياب غير مدفوع (أيام)',
    'earned_salary': 'الراتب المستحق',
    'bonuses': 'المكافآت',
    'deductions': 'الخصومات',
    'advances': 'أقساط السلف',
    'net_due': 'الصافي',
    'payments': 'المدفوع هذا الشهر',
    'carryover_balance': 'مرحّل من دفعات سابقة',
    'remaining': 'المتبقي للموظف',
  };

  Map<Object, String>? _employees;
  int? _employee;
  String _month = StockService.day(DateTime.now()).substring(0, 7);
  Map<String, dynamic>? _data;
  bool _busy = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
      _data = null;
    });
    try {
      _employees ??= _names(await widget.service.payrollEmployees());
      final data = _employee == null
          ? null
          : await widget.service.ledger(_employee!, _month);
      if (mounted && request == _request) setState(() => _data = data);
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = '$error');
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final ledger = _data?['ledger'] as Map?;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<int>(
                key: const Key('ledger-employee'),
                initialValue: _employee,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الموظف'),
                items: [
                  for (final employee in (_employees ?? const {}).entries)
                    DropdownMenuItem(
                      value: employee.key as int,
                      child: Text(
                        employee.value,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  _employee = value;
                  _load();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                initialValue: _month,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الشهر'),
                items: [
                  for (var back = 0; back < 24; back++)
                    if (StockService.day(DateTime(now.year, now.month - back))
                            .substring(0, 7)
                        case final month)
                      DropdownMenuItem(value: month, child: Text(month)),
                ],
                onChanged: (value) {
                  _month = value!;
                  _load();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) ...[
          Text(_error!, textAlign: TextAlign.center),
          TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ],
        if (ledger == null && !_busy && _error == null)
          const Text('اختر الموظف لعرض حسابه.', textAlign: TextAlign.center),
        if (ledger != null) ...[
          SavedCopyNotice(_data),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (final row in _rows.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text(row.value)),
                          Text(
                            _money(ledger[row.key]),
                            style:
                                row.key == 'net_due' || row.key == 'remaining'
                                ? _bold
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          for (final payment
              in (ledger['history'] as List? ?? []).whereType<Map>())
            ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: Text(_money(payment['amount'])),
              subtitle: Text(
                [
                  '${payment['date'] ?? ''}',
                  paymentMethods[payment['method']] ?? '${payment['method']}',
                  if ('${payment['notes'] ?? ''}'.isNotEmpty)
                    '${payment['notes']}',
                ].join(' · '),
              ),
            ),
        ],
      ],
    );
  }
}

/// The payrolls of one period: calculated, reviewed, approved, then paid.
class PayrollPeriodScreen extends StatefulWidget {
  const PayrollPeriodScreen({
    super.key,
    required this.id,
    required this.can,
    this.service = const OfficeService(),
  });
  final int id;
  final Map can;
  final OfficeService service;

  @override
  State<PayrollPeriodScreen> createState() => _PayrollPeriodScreenState();
}

class _PayrollPeriodScreenState extends State<PayrollPeriodScreen> {
  final _list = GlobalKey<RecordListState>();
  Map _period = const {};

  bool get _fixed =>
      _period['status'] == 'approved' || _period['status'] == 'paid';

  Future<Map<String, dynamic>> _load(int _) async {
    final data = await widget.service.period(widget.id);
    if (mounted) setState(() => _period = data['period'] as Map);
    return data;
  }

  Future<void> _confirm(
    String title,
    String label,
    List<RecordField> fields,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> values) save,
  ) async {
    var message = '';
    final saved = await showRecordForm(
      context,
      title: title,
      saveLabel: label,
      fields: fields,
      save: (values) async =>
          message = '${(await save(values))['message'] ?? 'تم الحفظ.'}',
    );
    if (saved && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
    unawaited(_list.currentState?.reload());
  }

  void _pay(Map<String, dynamic> payroll) {
    final left = SaleData.number(payroll['remaining']) ?? 0;
    final key = OfficeService.once();
    _confirm(
      'دفع راتب ${payroll['employee_name']}',
      'دفع',
      [
        RecordField(
          'amount',
          'المبلغ (المتبقي ${_money(left)}، والزائد يُرحّل)',
          initial: left > 0 ? _money(left) : null,
          number: true,
          positive: true,
          required: true,
        ),
        RecordField(
          'payment_date',
          'التاريخ',
          initial: StockService.day(DateTime.now()),
          date: true,
          required: true,
        ),
        const RecordField(
          'payment_method',
          'طريقة الدفع',
          initial: 'cash',
          options: paymentMethods,
          required: true,
        ),
        const RecordField('notes', 'ملاحظات'),
      ],
      (values) => widget.service.paySalary(widget.id, {
        ...values,
        'employee_id': payroll['employee_id'],
        ...key,
      }),
    );
  }

  Widget _card(Map<String, dynamic> payroll) => Card(
    child: ExpansionTile(
      title: Text('${payroll['employee_name']}', style: _bold),
      subtitle: Text(
        'الصافي ${_money(payroll['net'])} · المدفوع ${_money(payroll['paid'])}'
        ' · المتبقي ${_money(payroll['remaining'])}',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        for (final row in {
          'الراتب الأساسي': payroll['basic_salary'],
          'الإضافات': payroll['allowances'],
          'الخصومات': payroll['deductions'],
          'أقساط السلف': payroll['advance'],
        }.entries)
          Row(
            children: [
              Expanded(child: Text(row.key)),
              Text(_money(row.value)),
            ],
          ),
        for (final item in (payroll['items'] as List? ?? []).whereType<Map>())
          Row(
            children: [
              Expanded(
                child: Text(
                  '• ${item['title']}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              Text(
                _money(item['amount']),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        if (_fixed && widget.can['pay'] == true)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              onPressed: () => _pay(payroll),
              child: const Text('دفع'),
            ),
          ),
      ],
    ),
  );

  Widget _header() {
    if (_period.isEmpty) return const SizedBox.shrink();
    final net = SaleData.number(_period['net']) ?? 0;
    final edits = widget.can['edit'] == true && !_fixed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${_period['start_date']} — ${_period['end_date']}'
          ' · ${_periodStatus[_period['status']] ?? _period['status']}'
          ' · الصافي ${_money(net)}',
        ),
        const SizedBox(height: 8),
        if (edits)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => _confirm(
                  'احتساب رواتب «${_period['title']}» من الحضور والبنود الحالية؟',
                  'احتساب',
                  const [],
                  (_) => widget.service.calculate(widget.id),
                ),
                child: Text(
                  _period['employees'] == 0 ? 'احتساب' : 'إعادة الاحتساب',
                ),
              ),
              if (_period['employees'] != 0)
                FilledButton(
                  key: const Key('payroll-approve'),
                  onPressed: () => _confirm(
                    'اعتماد المسير بصافي ${_money(net)}؟ لا يمكن تعديله بعد الاعتماد.',
                    'اعتماد',
                    const [],
                    (_) => widget.service.approve(widget.id, net: net),
                  ),
                  child: const Text('اعتماد'),
                ),
            ],
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: Text('${_period['title'] ?? 'مسير الرواتب'}')),
      body: RecordList(
        key: _list,
        load: _load,
        listKey: 'payrolls',
        empty: 'لم تُحتسب رواتب هذه الفترة بعد.',
        header: _header(),
        itemBuilder: (_, payroll) => _card(payroll),
      ),
    ),
  );
}
