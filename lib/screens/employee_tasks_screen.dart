import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/office_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

const _statuses = {
  'pending': 'جديدة',
  'in_progress': 'قيد التنفيذ',
  'completed': 'منجزة',
  'cancelled': 'ملغاة',
};
const _shown = {
  'open': 'المفتوحة',
  'overdue': 'المتأخرة',
  'completed': 'المنجزة',
  'cancelled': 'الملغاة',
  'all': 'الكل',
};
const _priorities = {'low': 'منخفضة', 'normal': 'عادية', 'high': 'عالية'};
const _frequencies = {
  'daily': 'يومياً',
  'weekly': 'أسبوعياً',
  'monthly': 'شهرياً',
};
const _weekdays = {
  'sat': 'السبت',
  'sun': 'الأحد',
  'mon': 'الاثنين',
  'tue': 'الثلاثاء',
  'wed': 'الأربعاء',
  'thu': 'الخميس',
  'fri': 'الجمعة',
};

/// «المهام»: an employee carries out their own tasks; a manager also gives and changes them.
/// New tasks, steps and statuses work without internet too.
class EmployeeTasksScreen extends StatefulWidget {
  const EmployeeTasksScreen({super.key, this.service = const OfficeService()});
  final OfficeService service;

  @override
  State<EmployeeTasksScreen> createState() => _EmployeeTasksScreenState();
}

class _EmployeeTasksScreenState extends State<EmployeeTasksScreen> {
  final _list = GlobalKey<RecordListState>();
  final _recurring = GlobalKey<RecordListState>();
  Map<String, String> _filters = const {};
  Map<Object, String> _employees = const {};
  Map _summary = const {};
  bool _manages = false, _busy = false;

  Future<Map<String, dynamic>> _load(int page) async {
    final data = await widget.service.tasks(page, filters: _filters);
    if (mounted) {
      setState(() {
        _manages = data['can_manage'] == true;
        _summary = data['summary'] as Map? ?? const {};
        _employees = {
          for (final row in (data['employees'] as List? ?? []).whereType<Map>())
            SaleData.id(row['id'])!: '${row['name']}',
        };
      });
    }
    return data;
  }

  void _message(Object text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$text')));
    }
  }

  /// Runs one change at a time, then shows the list as it is now.
  Future<void> _change(Future<Object?> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change();
    } catch (error) {
      _message(error);
    }
    await _list.currentState?.reload();
    if (mounted) setState(() => _busy = false);
  }

  List<RecordField> _fields(Map? task) => [
    RecordField(
      'employee_id',
      'الموظف',
      initial: SaleData.id(task?['employee_id']),
      options: _employees,
      required: true,
    ),
    RecordField(
      'title',
      'عنوان المهمة',
      initial: task?['title'],
      required: true,
    ),
    RecordField(
      'description',
      'التفاصيل',
      initial: task?['description'],
      lines: 2,
    ),
    RecordField(
      'priority',
      'الأولوية',
      initial: task?['priority'] ?? 'normal',
      options: _priorities,
      required: true,
    ),
    RecordField(
      'steps',
      'الخطوات (كل خطوة في سطر)',
      initial: [
        for (final step in task?['steps'] as List? ?? const [])
          step is Map ? step['title'] : step,
      ].join('\n'),
      lines: 3,
    ),
  ];

  static Map<String, dynamic> _values(Map<String, dynamic> values) => {
    ...values,
    'steps': '${values['steps'] ?? ''}'
        .split('\n')
        .map((step) => step.trim())
        .where((step) => step.isNotEmpty)
        .toList(),
  };

  Future<void> _edit([Map<String, dynamic>? task]) async {
    var message = 'تم حفظ المهمة.';
    final saved = await showRecordForm(
      context,
      title: task == null ? 'مهمة جديدة' : 'تعديل المهمة',
      fields: [
        ..._fields(task),
        RecordField(
          'due_date',
          'موعد الإنجاز',
          initial: task?['due_date'],
          date: true,
        ),
      ],
      save: (form) async {
        final values = _values(form);
        if (task != null) {
          return widget.service.updateTask(SaleData.id(task['id'])!, values);
        }
        final sent = await widget.service.addTask(
          values,
          employeeName: _employees[values['employee_id']] ?? '',
        );
        if (sent == null) message = keptOnDevice;
      },
    );
    if (!saved) return;
    _message(message);
    unawaited(_list.currentState?.reload());
  }

  Future<void> _editRecurring([Map<String, dynamic>? task]) async {
    final key = OfficeService.once();
    final saved = await showRecordForm(
      context,
      title: task == null ? 'مهمة متكررة جديدة' : 'تعديل المهمة المتكررة',
      fields: [
        ..._fields(task),
        RecordField(
          'frequency',
          'التكرار',
          initial: task?['frequency'] ?? 'daily',
          options: _frequencies,
          required: true,
        ),
        RecordField(
          'weekdays',
          'الأيام',
          initial: task?['weekdays'] ?? const [],
          options: _weekdays,
          many: true,
          shownIf: (choices) => choices['frequency'] == 'weekly',
        ),
        RecordField(
          'day_of_month',
          'يوم الشهر',
          initial: task?['day_of_month'] ?? 1,
          options: {for (var day = 1; day <= 31; day++) day: '$day'},
          required: true,
          shownIf: (choices) => choices['frequency'] == 'monthly',
        ),
      ],
      save: (form) => widget.service.saveRecurring({
        ..._values(form),
        if (task == null) ...key,
      }, id: SaleData.id(task?['id'])),
    );
    if (!saved) return;
    _message('تم حفظ المهمة المتكررة. تظهر للموظف تلقائياً في أيامها.');
    unawaited(_recurring.currentState?.reload());
    unawaited(_list.currentState?.reload());
  }

  Future<void> _delete(
    String title,
    Future<void> Function() delete,
    GlobalKey<RecordListState> list,
  ) async {
    final deleted = await showRecordForm(
      context,
      title: title,
      saveLabel: 'حذف',
      fields: const [],
      save: (_) => delete(),
    );
    if (deleted) unawaited(list.currentState?.reload());
  }

  Widget _card(Map<String, dynamic> task) {
    final id = SaleData.id(task['id']);
    final status = '${task['status']}';
    final open = status == 'pending' || status == 'in_progress';
    final due = '${task['due_date'] ?? ''}';
    final late =
        open &&
        due.isNotEmpty &&
        due.compareTo(DateTime.now().toIso8601String().substring(0, 10)) < 0;
    final steps = (task['steps'] as List? ?? []).whereType<Map>().toList();
    void set(String status) =>
        _change(() => widget.service.setTaskStatus(task, status));
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(
              '${task['title']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                if (_manages) '${task['employee_name'] ?? ''}',
                _statuses[status] ?? status,
                if (task['priority'] == 'high') 'أولوية عالية',
                if (due.isNotEmpty) late ? 'متأخرة منذ $due' : 'حتى $due',
                if (task['recurring'] == true) 'متكررة',
                if ('${task['description'] ?? ''}'.isNotEmpty)
                  '${task['description']}',
                if (id == null || task['waiting'] == true) 'بانتظار الإرسال',
              ].join(' · '),
              style: late
                  ? TextStyle(color: Theme.of(context).colorScheme.error)
                  : null,
            ),
            trailing: !_manages || id == null
                ? null
                : PopupMenuButton<String>(
                    onSelected: (action) => switch (action) {
                      'edit' => _edit(task),
                      'delete' => _delete(
                        'حذف المهمة «${task['title']}»؟',
                        () => widget.service.deleteTask(id),
                        _list,
                      ),
                      _ => set(action),
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('تعديل')),
                      if (open)
                        const PopupMenuItem(
                          value: 'cancelled',
                          child: Text('إلغاء المهمة'),
                        ),
                      const PopupMenuItem(value: 'delete', child: Text('حذف')),
                    ],
                  ),
          ),
          for (final step in steps)
            CheckboxListTile(
              key: ValueKey('task-step-${step['id'] ?? step['title']}'),
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('${step['title']}'),
              value: step['done'] == true,
              onChanged: _busy || !open || id == null
                  ? null
                  : (done) => _change(
                      () => widget.service.setTaskStep(
                        task,
                        SaleData.id(step['id'])!,
                        done == true,
                      ),
                    ),
            ),
          if (id != null && (open || _manages || status == 'completed'))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  if (status == 'pending')
                    OutlinedButton(
                      onPressed: _busy ? null : () => set('in_progress'),
                      child: const Text('بدء'),
                    ),
                  if (open)
                    FilledButton(
                      onPressed:
                          _busy || steps.any((step) => step['done'] != true)
                          ? null
                          : () => set('completed'),
                      child: const Text('إنهاء'),
                    ),
                  if (!open)
                    OutlinedButton(
                      onPressed: _busy ? null : () => set('in_progress'),
                      child: const Text('إعادة فتح'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'مفتوحة ${_summary['open'] ?? 0} · متأخرة ${_summary['overdue'] ?? 0}'
          ' · اليوم ${_summary['today'] ?? 0} · أُنجزت هذا الأسبوع ${_summary['completed_week'] ?? 0}',
        ),
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(
            labelText: 'ابحث في المهام، ثم Enter',
            prefixIcon: Icon(Icons.search),
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (text) => _filter('search', text.trim()),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const Key('task-status'),
                initialValue: _filters['status'] ?? 'open',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الحالة'),
                items: [
                  for (final status in _shown.entries)
                    DropdownMenuItem(
                      value: status.key,
                      child: Text(status.value),
                    ),
                ],
                onChanged: (value) =>
                    _filter('status', value == 'open' ? '' : value!),
              ),
            ),
            if (_manages) ...[
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _filters['employee_id'] ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الموظف'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('الكل')),
                    for (final employee in _employees.entries)
                      DropdownMenuItem(
                        value: '${employee.key}',
                        child: Text(
                          employee.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => _filter('employee_id', value!),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );

  void _filter(String name, String value) => setState(
    () => _filters = {
      for (final filter in _filters.entries)
        if (filter.key != name) filter.key: filter.value,
      if (value.isNotEmpty) name: value,
    },
  );

  Widget _recurringCard(Map<String, dynamic> task) {
    final id = SaleData.id(task['id'])!;
    return Card(
      child: ListTile(
        title: Text(
          '${task['title']}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${task['employee_name']} · ${task['schedule']}'),
        onTap: () => _editRecurring(task),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: task['active'] == true,
              onChanged: (active) async {
                try {
                  await widget.service.activateRecurring(id, active);
                } catch (error) {
                  _message(error);
                }
                unawaited(_recurring.currentState?.reload());
              },
            ),
            IconButton(
              tooltip: 'حذف',
              onPressed: () => _delete(
                'حذف المهمة المتكررة «${task['title']}»؟ المهام التي أُنشئت منها تبقى.',
                () => widget.service.deleteRecurring(id),
                _recurring,
              ),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tasks = RecordList(
      key: _list,
      query: _filters,
      load: _load,
      listKey: 'tasks',
      empty: 'لا توجد مهام مطابقة.',
      header: _header(),
      itemBuilder: (_, task) => _card(task),
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('المهام'),
            actions: [
              if (_manages)
                PopupMenuButton<bool>(
                  key: const Key('task-add'),
                  tooltip: 'إضافة',
                  icon: const Icon(Icons.add),
                  onSelected: (recurring) =>
                      recurring ? _editRecurring() : _edit(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: false, child: Text('مهمة جديدة')),
                    PopupMenuItem(value: true, child: Text('مهمة متكررة')),
                  ],
                ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: () {
                  _list.currentState?.reload();
                  _recurring.currentState?.reload();
                },
                icon: const Icon(Icons.refresh),
              ),
            ],
            bottom: !_manages
                ? null
                : const TabBar(
                    tabs: [
                      Tab(text: 'المهام'),
                      Tab(text: 'المتكررة'),
                    ],
                  ),
          ),
          body: TabBarView(
            physics: _manages ? null : const NeverScrollableScrollPhysics(),
            children: [
              tasks,
              RecordList(
                key: _recurring,
                load: (_) => widget.service.recurringTasks(),
                listKey: 'recurring',
                empty: 'لا توجد مهام متكررة.',
                itemBuilder: (_, task) => _recurringCard(task),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
