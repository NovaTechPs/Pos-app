import 'package:flutter/material.dart';

import '../models/sale_data.dart';

/// Shown for a change that waits on this device until the server can be reached.
const keptOnDevice = 'حُفظ على الجهاز، ويُرسل إلى الخادم تلقائياً عند الاتصال.';

/// One field of [showRecordForm]: text, a number, a date, a choice, or with [many] several.
class RecordField {
  const RecordField(
    this.name,
    this.label, {
    this.initial,
    this.required = false,
    this.number = false,
    this.positive = false,
    this.max,
    this.date = false,
    this.options,
    this.many = false,
    this.lines = 1,
    this.shownIf,
  });

  final String name, label;
  final Object? initial;
  final bool required, number, positive, date, many;

  /// The height of a text field; above one, Enter starts a new line.
  final int lines;
  final double? max;
  final Map<Object, String>? options;

  /// Shows the field only while this holds for the choices made; its value is sent anyway.
  final bool Function(Map<String, dynamic> choices)? shownIf;
}

/// Asks for [fields] and hands them to [save]. The dialog closes with true only once [save]
/// finished; its error is shown inside, with what was typed still there.
Future<bool> showRecordForm(
  BuildContext context, {
  required String title,
  required List<RecordField> fields,
  required Future<void> Function(Map<String, dynamic> values) save,
  String saveLabel = 'حفظ',
  String cancelLabel = 'إلغاء',
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecordForm(title, fields, save, saveLabel, cancelLabel),
    ) ??
    false;

class _RecordForm extends StatefulWidget {
  const _RecordForm(
    this.title,
    this.fields,
    this.save,
    this.saveLabel,
    this.cancelLabel,
  );
  final String title, saveLabel, cancelLabel;
  final List<RecordField> fields;
  final Future<void> Function(Map<String, dynamic> values) save;

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _form = GlobalKey<FormState>();
  late final _texts = {
    for (final field in widget.fields)
      if (field.options == null)
        field.name: TextEditingController(text: '${field.initial ?? ''}'),
  };
  late final _choices = {
    for (final field in widget.fields)
      if (field.options != null) field.name: field.initial,
  };
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  String? _check(RecordField field, String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return field.required ? 'حقل مطلوب' : null;
    if (field.date && DateTime.tryParse(text) == null) return 'تاريخ غير صالح';
    if (!field.number) return null;
    final number = SaleData.number(text);
    if (number == null || number < 0) return 'أدخل رقماً صحيحاً';
    if (field.positive && number <= 0) return 'أدخل قيمة أكبر من صفر';
    if (field.max != null && number > field.max!) {
      return 'الحد الأقصى ${field.max!.toStringAsFixed(2)}';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save({
        ..._choices,
        for (final field in widget.fields)
          if (_texts[field.name]?.text.trim() case final text?)
            field.name: text.isEmpty
                ? null
                : field.number
                ? SaleData.number(text)
                : text,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _pickDate(RecordField field) async {
    final text = _texts[field.name]!;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(text.text) ?? DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (picked != null) text.text = picked.toIso8601String().substring(0, 10);
  }

  Widget _input(RecordField field) {
    final options = field.options;
    if (options != null && field.many) {
      final chosen = {...?_choices[field.name] as Iterable?};
      return InputDecorator(
        decoration: InputDecoration(labelText: field.label),
        child: Wrap(
          spacing: 6,
          children: [
            for (final option in options.entries)
              FilterChip(
                label: Text(option.value),
                selected: chosen.contains(option.key),
                onSelected: _saving
                    ? null
                    : (on) => setState(
                        () => _choices[field.name] = [
                          for (final key in options.keys)
                            if (key == option.key ? on : chosen.contains(key))
                              key,
                        ],
                      ),
              ),
          ],
        ),
      );
    }
    if (options != null) {
      return DropdownButtonFormField<Object>(
        key: Key('field-${field.name}'),
        initialValue: options.containsKey(field.initial) ? field.initial : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: field.label),
        items: [
          for (final option in options.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        validator: (value) =>
            field.required && value == null ? 'حقل مطلوب' : null,
        onChanged: _saving
            ? null
            : (value) => setState(() => _choices[field.name] = value),
      );
    }
    return TextFormField(
      key: Key('field-${field.name}'),
      controller: _texts[field.name],
      enabled: !_saving,
      readOnly: field.date,
      onTap: field.date ? () => _pickDate(field) : null,
      minLines: field.lines > 1 ? field.lines : null,
      maxLines: field.lines > 1 ? field.lines + 4 : 1,
      keyboardType: field.number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(
        labelText: field.label,
        suffixIcon: !field.date
            ? null
            : field.required
            ? const Icon(Icons.calendar_today)
            : IconButton(
                tooltip: 'مسح التاريخ',
                onPressed: _saving ? null : () => _texts[field.name]!.clear(),
                icon: const Icon(Icons.clear),
              ),
      ),
      validator: (value) => _check(field, value),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final field in widget.fields)
                  if (field.shownIf?.call(_choices) ?? true)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _input(field),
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
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          key: const Key('record-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ…' : widget.saveLabel),
        ),
      ],
    ),
  );
}
