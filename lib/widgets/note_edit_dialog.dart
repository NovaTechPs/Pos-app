import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/note_edit_service.dart';
import 'customer_picker.dart';

/// Opens a saved debit or credit note to change; true when it was saved.
Future<bool> showNoteEditor(
  BuildContext context,
  int id, {
  NoteEditService service = const NoteEditService(),
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _NoteEditDialog(id: id, service: service),
    ) ??
    false;

class _NoteEditDialog extends StatefulWidget {
  const _NoteEditDialog({required this.id, required this.service});
  final int id;
  final NoteEditService service;

  @override
  State<_NoteEditDialog> createState() => _NoteEditDialogState();
}

class _NoteEditDialogState extends State<_NoteEditDialog> {
  Map<String, dynamic>? _note;
  String? _error;
  bool _saving = false;
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();
  int? _party;
  List<dynamic> _parties = const [];

  /// The account the note is on now; null from a server that does not change it yet.
  int? get _savedParty => SaleData.id(_note?['party_id']);

  Future<List<dynamic>> _loadParties() async {
    final parties = await widget.service.parties();
    // The note's own account may be stopped, so the list leaves it out.
    final rows = [
      if (!parties.any((row) => SaleData.id((row as Map)['id']) == _savedParty))
        ..._parties.where(
          (row) => SaleData.id((row as Map)['id']) == _savedParty,
        ),
      ...parties,
    ];
    if (mounted) setState(() => _parties = rows);
    return rows;
  }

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

  String get _dateText =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    setState(() {
      _error = null;
      _note = null;
    });
    try {
      final note = await widget.service.fetch(widget.id);
      if (!mounted) return;
      setState(() {
        _note = note;
        _party = _savedParty;
        _parties = [
          if (_party != null) {'id': _party, 'name': note['party'] ?? '—'},
        ];
        _amount.text = _trim(num.tryParse('${note['amount']}') ?? 0);
        _notes.text = '${note['notes'] ?? ''}';
        _date = DateTime.tryParse('${note['note_date']}') ?? DateTime.now();
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'تعذر فتح الإشعار. الإشعارات تُفتح من السيرفر، فتأكد من الاتصال '
              'بالإنترنت ثم اضغط «إعادة المحاولة».\n$error',
        );
      }
    }
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغ الإشعار.');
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
        notes: _notes.text,
        partyId: _party == _savedParty ? null : _party,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = 'تعذر حفظ الإشعار: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    final editable = note?['editable'] == true;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(
          note == null ? 'الإشعار' : '${note['title']} ${note['note_number']}',
        ),
        content: SizedBox(
          width: 440,
          child: note == null && _error == null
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
                      if (note != null) ...[
                        if (editable && _savedParty != null)
                          CustomerPicker(
                            key: const Key('note-party'),
                            label: 'الزبون أو المورد',
                            customers: _parties,
                            value: _party,
                            allowNone: false,
                            onRefresh: _loadParties,
                            onChanged: (party) =>
                                setState(() => _party = party),
                          )
                        else
                          Text('الطرف: ${note['party'] ?? '—'}'),
                        if (!editable && note['refusal'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${note['refusal']}',
                              key: const Key('note-refusal'),
                              style: const TextStyle(color: Color(0xFFB45309)),
                            ),
                          ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('note-amount'),
                                controller: _amount,
                                enabled: editable,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'المبلغ',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('note-date'),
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
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('note-notes'),
                          controller: _notes,
                          enabled: editable,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'البيان',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            _error!,
                            key: const Key('note-error'),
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
          if (note == null && _error != null)
            TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('إغلاق'),
          ),
          if (editable)
            FilledButton.icon(
              key: const Key('note-save'),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('حفظ التعديل'),
            ),
        ],
      ),
    );
  }
}
