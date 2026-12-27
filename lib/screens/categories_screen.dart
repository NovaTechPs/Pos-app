import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/stock_service.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

/// «التصنيفات»: the product categories; adding and editing also work without internet.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key, this.service = const StockService()});
  final StockService service;

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final _list = GlobalKey<RecordListState>();

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  static bool _active(Map<String, dynamic> category) =>
      category['is_active'] != false && category['is_active'] != 0;

  Future<void> _edit([Map<String, dynamic>? category]) async {
    var message = keptOnDevice;
    final saved = await showRecordForm(
      context,
      title: category == null ? 'إضافة تصنيف' : 'تعديل التصنيف',
      fields: [
        RecordField(
          'name',
          'الاسم',
          initial: category?['name'],
          required: true,
        ),
        RecordField('code', 'الرمز', initial: category?['code']),
        RecordField('description', 'الوصف', initial: category?['description']),
        RecordField(
          'is_active',
          'الحالة',
          initial: category == null || _active(category),
          required: true,
          options: const {true: 'فعّال', false: 'موقوف'},
        ),
      ],
      save: (values) async {
        final sent = await widget.service.saveCategory(
          values,
          id: SaleData.id(category?['id']),
        );
        if (sent != null) message = 'تم حفظ التصنيف.';
      },
    );
    if (saved && mounted) _done(message);
  }

  Future<void> _delete(Map<String, dynamic> category) async {
    final deleted = await showRecordForm(
      context,
      title: 'حذف التصنيف «${category['name']}»؟',
      saveLabel: 'حذف',
      fields: const [],
      save: (_) => widget.service.deleteCategory(SaleData.id(category['id'])!),
    );
    if (deleted && mounted) _done('تم حذف التصنيف.');
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('التصنيفات'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _edit,
        icon: const Icon(Icons.add),
        label: const Text('إضافة تصنيف'),
      ),
      body: RecordList(
        key: _list,
        load: (_) => widget.service.categories(),
        listKey: 'categories',
        empty: 'لا توجد تصنيفات.',
        searchLabel: 'بحث بالاسم أو الرمز',
        searchText: (category) =>
            '${category['name']} ${category['code'] ?? ''}',
        itemBuilder: (_, category) {
          // A category added here has no number until it is sent.
          final known = SaleData.id(category['id']) != null;
          return Card(
            child: ListTile(
              title: Text(
                '${category['name']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  if (category['products_count'] != null)
                    '${category['products_count']} منتج',
                  if ('${category['code'] ?? ''}'.isNotEmpty)
                    '${category['code']}',
                  if (!_active(category)) 'موقوف',
                  if (category['offline_pending'] == true) 'بانتظار الإرسال',
                ].join(' · '),
              ),
              onTap: known ? () => _edit(category) : null,
              trailing: known
                  ? IconButton(
                      tooltip: 'حذف',
                      onPressed: () => _delete(category),
                      icon: const Icon(Icons.delete_outline),
                    )
                  : null,
            ),
          );
        },
      ),
    ),
  );
}
