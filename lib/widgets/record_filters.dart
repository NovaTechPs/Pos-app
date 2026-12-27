import 'package:flutter/material.dart';

import '../services/stock_service.dart';

/// The filters the server applies to a paged list: a search sent with Enter, a period and a
/// choice. They are the query parameters themselves.
class RecordFilters extends StatelessWidget {
  const RecordFilters({
    super.key,
    required this.filters,
    required this.onChanged,
    required this.searchLabel,
    required this.choiceKey,
    required this.choiceLabel,
    required this.choices,
  });

  final Map<String, String> filters;
  final ValueChanged<Map<String, String>> onChanged;
  final String searchLabel, choiceKey, choiceLabel;
  final Map<String, String> choices;

  void _set(Map<String, String?> changes) => onChanged({
    for (final entry in {...filters, ...changes}.entries)
      if (entry.value case final value? when value.isNotEmpty) entry.key: value,
  });

  Future<void> _pickPeriod(BuildContext context) async {
    final from = DateTime.tryParse(filters['from'] ?? '');
    final to = DateTime.tryParse(filters['to'] ?? '');
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: from == null || to == null
          ? null
          : DateTimeRange(start: from, end: to),
      firstDate: DateTime(2015),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (picked != null) {
      _set({
        'from': StockService.day(picked.start),
        'to': StockService.day(picked.end),
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPeriod = filters.containsKey('from');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('record-filter-search'),
            decoration: InputDecoration(
              labelText: searchLabel,
              prefixIcon: const Icon(Icons.search),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (text) => _set({'search': text.trim()}),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const Key('record-filter-choice'),
                  initialValue: filters[choiceKey] ?? '',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: choiceLabel),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('الكل')),
                    for (final choice in choices.entries)
                      DropdownMenuItem(
                        value: choice.key,
                        child: Text(choice.value),
                      ),
                  ],
                  onChanged: (value) => _set({choiceKey: value}),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: InputChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    hasPeriod
                        ? '${filters['from']} — ${filters['to']}'
                        : 'كل الفترات',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _pickPeriod(context),
                  onDeleted: hasPeriod
                      ? () => _set({'from': null, 'to': null})
                      : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
