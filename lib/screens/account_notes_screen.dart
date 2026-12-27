import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/accounts_service.dart';
import '../services/customer_service.dart';
import '../services/note_edit_service.dart';
import '../services/stock_service.dart';
import '../widgets/customer_picker.dart';
import '../widgets/note_edit_dialog.dart';
import '../widgets/record_filters.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

const _types = {'credit': 'إشعار دائن', 'debit': 'إشعار مدين'};

/// «إشعارات دائن ومدين»: changes to an account's balance with no cash. New notes also work
/// without internet; changing or deleting a saved one needs the server.
class AccountNotesScreen extends StatefulWidget {
  const AccountNotesScreen({
    super.key,
    this.service = const AccountsService(),
    this.editService = const NoteEditService(),
    this.parties,
  });
  final AccountsService service;
  final NoteEditService editService;

  /// Replaces reading the customers and suppliers (tests).
  final Future<List<dynamic>> Function()? parties;

  @override
  State<AccountNotesScreen> createState() => _AccountNotesScreenState();
}

class _AccountNotesScreenState extends State<AccountNotesScreen> {
  final _list = GlobalKey<RecordListState>();
  Map<String, String> _filters = const {};
  Map _can = const {};

  Future<Map<String, dynamic>> _load(int page) async {
    final data = await widget.service.notes(page, filters: _filters);
    if (mounted) setState(() => _can = data['can'] as Map? ?? const {});
    return data;
  }

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _add() async {
    final message = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NewNote(
        service: widget.service,
        parties: widget.parties ?? CustomerService().fetchWholesaleParties,
      ),
    );
    if (message != null && mounted) _done(message);
  }

  Future<void> _edit(int id) async {
    final saved = await showNoteEditor(
      context,
      id,
      service: widget.editService,
    );
    if (saved && mounted) unawaited(_list.currentState?.reload());
  }

  Future<void> _delete(Map<String, dynamic> note) async {
    final deleted = await showRecordForm(
      context,
      title:
          'حذف ${_types[note['type']]} ${note['note_number']} وإعادة الرصيد كما كان؟',
      saveLabel: 'حذف',
      fields: const [],
      save: (_) => widget.service.deleteNote(SaleData.id(note['id'])!),
    );
    if (deleted && mounted) _done('حُذف الإشعار وأُعيد رصيد الحساب.');
  }

  Widget _card(Map<String, dynamic> note) {
    final id = SaleData.id(note['id']);
    final debit = note['type'] == 'debit';
    return Card(
      child: ListTile(
        title: Text(
          '${note['party_name'] ?? 'حساب غير محدد'}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            '${_types[note['type']]} ${note['note_number'] ?? ''}'.trim(),
            '${note['note_date'] ?? ''}',
            if ('${note['notes'] ?? ''}'.isNotEmpty) '${note['notes']}',
            if (id == null) 'بانتظار الإرسال',
          ].join(' · '),
        ),
        onTap: id != null && _can['edit'] == true ? () => _edit(id) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              (SaleData.number(note['amount']) ?? 0).toStringAsFixed(2),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: debit ? Colors.red.shade700 : Colors.green.shade700,
              ),
            ),
            if (id != null && _can['delete'] == true)
              IconButton(
                tooltip: 'حذف',
                onPressed: () => _delete(note),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('إشعارات دائن ومدين'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: _can['create'] != true
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('إشعار جديد'),
            ),
      body: RecordList(
        key: _list,
        query: _filters,
        load: _load,
        listKey: 'notes',
        empty: 'لا توجد إشعارات مطابقة.',
        header: RecordFilters(
          filters: _filters,
          onChanged: (filters) => setState(() => _filters = filters),
          searchLabel: 'رقم الإشعار أو الحساب أو البيان، ثم Enter',
          choiceKey: 'type',
          choiceLabel: 'النوع',
          choices: _types,
        ),
        itemBuilder: (_, note) => _card(note),
      ),
    ),
  );
}

class _NewNote extends StatefulWidget {
  const _NewNote({required this.service, required this.parties});
  final AccountsService service;
  final Future<List<dynamic>> Function() parties;

  @override
  State<_NewNote> createState() => _NewNoteState();
}

class _NewNoteState extends State<_NewNote> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  List<dynamic>? _parties;
  String _type = 'credit';
  int? _party;
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final parties = await widget.parties();
      if (mounted) setState(() => _parties = parties);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Map? get _chosen => _parties
      ?.whereType<Map>()
      .where((row) => SaleData.id(row['id']) == _party)
      .firstOrNull;

  /// What the note does to the account, in words: the two names are easily confused.
  String get _effect => switch ((_chosen?['type'], _type)) {
    ('supplier', 'credit') => 'يزيد ما علينا للمورد.',
    ('supplier', _) => 'يُنقص ما علينا للمورد.',
    (_, 'credit') => 'يُنقص ما على الزبون.',
    _ => 'يزيد ما على الزبون.',
  };

  Future<void> _save() async {
    final amount = SaleData.number(_amount.text);
    if (_party == null || amount == null || amount < .01) {
      setState(
        () => _error = _party == null
            ? 'اختر الزبون أو المورد.'
            : 'أدخل مبلغاً أكبر من صفر.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final sent = await widget.service.addNote({
        'type': _type,
        'party_id': _party,
        'amount': amount,
        'note_date': StockService.day(_date),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      }, partyName: '${_chosen?['name'] ?? ''}');
      if (mounted) {
        Navigator.pop(
          context,
          sent == null ? keptOnDevice : '${sent['message'] ?? 'حُفظ الإشعار.'}',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('إشعار جديد'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: [
                    for (final type in _types.entries)
                      ButtonSegment(value: type.key, label: Text(type.value)),
                  ],
                  selected: {_type},
                  onSelectionChanged: _saving
                      ? null
                      : (picked) => setState(() => _type = picked.single),
                ),
                const SizedBox(height: 12),
                if (_parties == null && _error == null)
                  const LinearProgressIndicator()
                else
                  IgnorePointer(
                    ignoring: _saving,
                    child: CustomerPicker(
                      key: const Key('new-note-party'),
                      customers: _parties ?? const [],
                      value: _party,
                      placeholder: 'اختر الزبون أو المورد',
                      label: 'الحساب',
                      onChanged: (value) => setState(() => _party = value),
                    ),
                  ),
                if (_party != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_effect, style: const TextStyle(fontSize: 12)),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('new-note-amount'),
                        controller: _amount,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: 'المبلغ'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _pickDate,
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(StockService.day(_date)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('new-note-notes'),
                  controller: _notes,
                  enabled: !_saving,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'البيان',
                    counterText: '',
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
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
          if (_parties == null && _error != null)
            TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const Key('new-note-save'),
            onPressed: _saving || _parties == null ? null : _save,
            child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ'),
          ),
        ],
      ),
    ),
  );
}
