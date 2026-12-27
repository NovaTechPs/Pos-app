import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/management_service.dart';
import '../widgets/record_list.dart';
import '../widgets/voucher_edit_dialog.dart';

/// «سجل السندات»: saved receipts and payments by type and period; a tap opens one to edit.
class VouchersScreen extends StatefulWidget {
  const VouchersScreen({super.key, this.service = const ManagementService()});
  final ManagementService service;

  @override
  State<VouchersScreen> createState() => _VouchersScreenState();
}

class _VouchersScreenState extends State<VouchersScreen> {
  final _list = GlobalKey<RecordListState>();
  static const _types = {'': 'الكل', 'receipt': 'قبض', 'payment': 'دفع وصرف'};
  static const _methods = {
    'cash': 'نقداً',
    'card': 'بطاقة',
    'bank_transfer': 'تحويل بنكي',
    'cheque': 'شيك',
  };
  String _type = '';
  DateTimeRange? _period;

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  Future<void> _pickPeriod() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _period,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null && mounted) setState(() => _period = picked);
  }

  Future<void> _open(Map<String, dynamic> voucher) async {
    final id = SaleData.id(voucher['id']);
    if (id == null) return;
    if (await showVoucherEditor(context, id)) {
      unawaited(_list.currentState?.reload());
    }
  }

  @override
  Widget build(BuildContext context) {
    final period = _period;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل السندات'),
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
          query: (_type, _period),
          load: (page) => widget.service.vouchers(
            page,
            type: _type,
            from: period == null ? null : _day(period.start),
            to: period == null ? null : _day(period.end),
          ),
          listKey: 'vouchers',
          empty: 'لا توجد سندات.',
          header: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final entry in _types.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _type == entry.key,
                    onSelected: (_) => setState(() => _type = entry.key),
                  ),
                InputChip(
                  avatar: const Icon(Icons.date_range, size: 18),
                  label: Text(
                    period == null
                        ? 'كل الفترات'
                        : '${_day(period.start)} — ${_day(period.end)}',
                  ),
                  onPressed: _pickPeriod,
                  onDeleted: period == null
                      ? null
                      : () => setState(() => _period = null),
                ),
              ],
            ),
          ),
          itemBuilder: (_, voucher) {
            final receipt = voucher['type'] == 'receipt';
            final color = receipt ? Colors.green.shade700 : Colors.red.shade700;
            final party = (voucher['party'] as Map?)?['name'];
            return Card(
              child: ListTile(
                leading: Icon(
                  receipt ? Icons.south_west : Icons.north_east,
                  color: color,
                ),
                title: Text(
                  '${party ?? (receipt ? 'سند قبض' : 'سند صرف')}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  [
                    '${voucher['voucher_number'] ?? ''}',
                    recordDay(voucher['payment_date']),
                    _methods[voucher['payment_method']] ??
                        '${voucher['payment_method'] ?? ''}',
                    '${voucher['notes'] ?? ''}',
                  ].where((part) => part.isNotEmpty).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  (SaleData.number(voucher['amount']) ?? 0).toStringAsFixed(2),
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
                onTap: () => _open(voucher),
              ),
            );
          },
        ),
      ),
    );
  }
}
