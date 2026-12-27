import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/management_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

/// «الموظفون» for managers: the staff, their attendance and their advance requests.
class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({
    super.key,
    required this.user,
    this.service = const ManagementService(),
  });
  final Map<String, dynamic> user;
  final ManagementService service;

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  final _employees = GlobalKey<RecordListState>();
  final _advances = GlobalKey<RecordListState>();

  static const _employment = {
    'full_time': 'دوام كامل',
    'part_time': 'دوام جزئي',
    'contract': 'عقد',
    'daily': 'يومي',
  };
  static const _salary = {
    'monthly': 'شهري',
    'hourly': 'بالساعة',
    'daily': 'يومي',
    'production': 'بالإنتاج',
  };
  static const _advanceStatus = {
    'pending': 'بانتظار الموافقة',
    'active': 'معتمدة',
    'rejected': 'مرفوضة',
    'completed': 'صُرفت بالكامل',
  };

  static String _name(Object? employee) => employee is Map
      ? '${employee['first_name'] ?? ''} ${employee['last_name'] ?? ''}'.trim()
      : '';

  static double _number(Object? value) => SaleData.number(value) ?? 0;

  void _message(Object text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$text')));
    }
  }

  Future<void> _edit([Map<String, dynamic>? employee]) async {
    final hired = DateTime.tryParse('${employee?['hire_date'] ?? ''}');
    final saved = await showRecordForm(
      context,
      title: employee == null ? 'إضافة موظف' : 'تعديل ${_name(employee)}',
      fields: [
        RecordField(
          'employee_code',
          'رقم الموظف',
          initial: employee?['employee_code'],
          required: true,
        ),
        RecordField(
          'first_name',
          'الاسم الأول',
          initial: employee?['first_name'],
          required: true,
        ),
        RecordField(
          'last_name',
          'اسم العائلة',
          initial: employee?['last_name'],
          required: true,
        ),
        RecordField('phone', 'الهاتف', initial: employee?['phone']),
        RecordField(
          'employment_type',
          'نوع الدوام',
          initial: employee?['employment_type'] ?? 'full_time',
          options: _employment,
          required: true,
        ),
        RecordField(
          'salary_type',
          'نوع الراتب',
          initial: employee?['salary_type'] ?? 'monthly',
          options: _salary,
          required: true,
        ),
        RecordField(
          'basic_salary',
          'الراتب الأساسي',
          initial: employee?['basic_salary'],
          number: true,
        ),
        RecordField(
          'hourly_rate',
          'أجر الساعة',
          initial: employee?['hourly_rate'],
          number: true,
        ),
        RecordField(
          'hire_date',
          'تاريخ التعيين',
          initial: (hired?.toLocal() ?? DateTime.now())
              .toIso8601String()
              .substring(0, 10),
          date: true,
          required: true,
        ),
        if (employee != null)
          RecordField(
            'is_active',
            'الحالة',
            initial:
                employee['is_active'] != false && employee['is_active'] != 0,
            options: const {true: 'نشط', false: 'موقوف'},
            required: true,
          ),
      ],
      save: (values) => widget.service.saveEmployee({
        ...values,
        // The server's salary columns hold a number, never nothing.
        for (final pay in ['basic_salary', 'hourly_rate'])
          pay: values[pay] ?? 0,
        // A new employee joins the manager's branch.
        if (employee == null)
          'branch_id': ?SaleData.id(widget.user['branch_id']),
      }, id: SaleData.id(employee?['id'])),
    );
    if (!saved) return;
    _message('تم حفظ بيانات الموظف.');
    unawaited(_employees.currentState?.reload());
  }

  Future<void> _answer(Map<String, dynamic> advance, bool accept) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(accept ? 'اعتماد السلفة؟' : 'رفض السلفة؟'),
        content: Text(
          '${_name(advance['employee'])} — ${_number(advance['amount']).toStringAsFixed(2)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(accept ? 'اعتماد' : 'رفض'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await widget.service.answerAdvance(
        SaleData.id(advance['id'])!,
        accept: accept,
      );
      _message(accept ? 'تم اعتماد السلفة.' : 'تم رفض السلفة.');
    } catch (error) {
      _message(error);
    }
    unawaited(_advances.currentState?.reload());
  }

  Future<void> _pay(Map<String, dynamic> advance) async {
    final left = _number(advance['amount']) - _number(advance['paid_amount']);
    final saved = await showRecordForm(
      context,
      title: 'صرف سلفة ${_name(advance['employee'])}',
      saveLabel: 'صرف',
      fields: [
        RecordField(
          'amount',
          'المبلغ (المتبقي ${left.toStringAsFixed(2)})',
          initial: left.toStringAsFixed(2),
          number: true,
          positive: true,
          max: double.parse(left.toStringAsFixed(2)),
          required: true,
        ),
        const RecordField(
          'method',
          'طريقة الدفع',
          initial: 'cash',
          options: {
            'cash': 'نقداً',
            'bank_transfer': 'تحويل بنكي',
            'cheque': 'شيك',
          },
          required: true,
        ),
      ],
      save: (values) => widget.service.payAdvance(
        SaleData.id(advance['id'])!,
        amount: values['amount'] as double,
        method: values['method'] as String,
      ),
    );
    if (saved) _message('تم صرف السلفة وتسجيل سند صرف بها.');
    // Also after a lost answer: the list shows whether it was paid.
    unawaited(_advances.currentState?.reload());
  }

  Widget _advanceCard(Map<String, dynamic> advance) {
    final status = advance['status'];
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(
              _name(advance['employee']),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                _advanceStatus[status] ?? '$status',
                if (_number(advance['paid_amount']) > 0)
                  'صُرف ${_number(advance['paid_amount']).toStringAsFixed(2)}',
                if ('${advance['notes'] ?? ''}'.isNotEmpty)
                  '${advance['notes']}',
              ].join(' · '),
            ),
            trailing: Text(
              _number(advance['amount']).toStringAsFixed(2),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (status == 'pending' || status == 'active')
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(
                spacing: 8,
                children: status == 'pending'
                    ? [
                        FilledButton(
                          onPressed: () => _answer(advance, true),
                          child: const Text('اعتماد'),
                        ),
                        OutlinedButton(
                          onPressed: () => _answer(advance, false),
                          child: const Text('رفض'),
                        ),
                      ]
                    : [
                        FilledButton(
                          onPressed: () => _pay(advance),
                          child: const Text('صرف'),
                        ),
                      ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الموظفون'),
          actions: [
            TextButton.icon(
              onPressed: _edit,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('إضافة موظف'),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'الموظفون'),
              Tab(text: 'الحضور'),
              Tab(text: 'السلف'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            RecordList(
              key: _employees,
              load: widget.service.employees,
              listKey: 'employees',
              empty: 'لا يوجد موظفون.',
              itemBuilder: (_, employee) => Card(
                child: ListTile(
                  title: Text(
                    _name(employee),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      '${employee['employee_code'] ?? ''}',
                      '${employee['phone'] ?? ''}',
                      _employment[employee['employment_type']] ?? '',
                    ].where((part) => part.isNotEmpty).join(' · '),
                  ),
                  trailing:
                      employee['is_active'] == false ||
                          employee['is_active'] == 0
                      ? const Text('موقوف')
                      : const Icon(Icons.edit_outlined),
                  onTap: () => _edit(employee),
                ),
              ),
            ),
            RecordList(
              load: widget.service.attendance,
              listKey: 'attendance',
              empty: 'لا توجد حركات حضور.',
              itemBuilder: (_, day) => Card(
                child: ListTile(
                  title: Text(
                    _name(day['employee']),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(recordDay(day['date'])),
                  trailing: Text(
                    'حضور ${day['check_in'] ?? '—'}\nانصراف ${day['check_out'] ?? '—'}',
                  ),
                ),
              ),
            ),
            RecordList(
              key: _advances,
              load: widget.service.advances,
              listKey: 'advances',
              empty: 'لا توجد طلبات سلف.',
              itemBuilder: (_, advance) => _advanceCard(advance),
            ),
          ],
        ),
      ),
    ),
  );
}
