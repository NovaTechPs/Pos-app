import 'dart:async';

import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../services/stock_service.dart';
import '../widgets/product_picker.dart';
import '../widgets/record_form_dialog.dart';
import '../widgets/record_list.dart';

/// «العروض»: the branch's quantity offers («3 بـ 25»). Adding and editing also work without
/// internet; the sale screens use an offer once the server has it.
class OffersScreen extends StatefulWidget {
  const OffersScreen({
    super.key,
    required this.user,
    this.service = const StockService(),
  });
  final Map<String, dynamic> user;
  final StockService service;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  final _list = GlobalKey<RecordListState>();
  bool _canEdit = false;
  String _status = 'all';

  static const _statuses = {
    'all': 'الكل',
    'running': 'سارٍ',
    'coming': 'قادم',
    'ended': 'منتهٍ',
    'stopped': 'معطّل',
  };

  int get _branch => SaleData.id(widget.user['branch_id']) ?? 0;

  Future<Map<String, dynamic>> _load(int _) async {
    final data = await widget.service.offers(_branch);
    if (mounted) setState(() => _canEdit = data['can_edit'] == true);
    return data;
  }

  static DateTime? _at(Object? date) =>
      DateTime.tryParse('${date ?? ''}')?.toLocal();

  static String _day(Object? date) {
    final at = _at(date);
    return at == null ? '' : StockService.day(at);
  }

  static String _statusOf(Map<String, dynamic> offer) {
    if (offer['is_active'] == false) return 'stopped';
    final now = DateTime.now();
    if (_at(offer['end_at'])?.isBefore(now) ?? false) return 'ended';
    if (_at(offer['start_at'])?.isAfter(now) ?? false) return 'coming';
    return 'running';
  }

  void _done(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    unawaited(_list.currentState?.reload());
  }

  Future<void> _add() async {
    final product = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) =>
            _PickProductScreen(branchId: _branch, service: widget.service),
      ),
    );
    if (product != null && mounted) await _edit(product);
  }

  Future<void> _edit(
    Map<String, dynamic> product, [
    Map<String, dynamic>? offer,
  ]) async {
    final retail = SaleData.number(
      offer?['retail_price'] ?? product['retail_price'],
    );
    final start = offer == null
        ? StockService.day(DateTime.now())
        : _day(offer['start_at']);
    final end = _day(offer?['end_at']);
    var message = keptOnDevice;
    final saved = await showRecordForm(
      context,
      title: '${offer == null ? 'عرض على' : 'تعديل عرض'} ${product['name']}',
      fields: [
        RecordField(
          'offer_quantity',
          'كمية العرض',
          initial: offer == null ? '' : stockQuantity(offer['offer_quantity']),
          number: true,
          positive: true,
          required: true,
          max: 999999999,
        ),
        RecordField(
          'offer_price',
          'سعر الكمية كاملة',
          initial: offer?['offer_price'],
          number: true,
          required: true,
          max: 999999999,
        ),
        RecordField(
          'retail_price',
          'سعر المفرق للحبة',
          initial: retail?.toStringAsFixed(2),
          number: true,
          required: true,
          max: 999999999,
        ),
        RecordField(
          'start_at',
          'بداية العرض',
          initial: start,
          date: true,
          required: true,
        ),
        RecordField(
          'end_at',
          'نهاية العرض (اتركها فارغة إن كان مفتوحاً)',
          initial: end,
          date: true,
        ),
        RecordField(
          'is_active',
          'الحالة',
          initial: offer?['is_active'] != false,
          required: true,
          options: const {true: 'مفعّل', false: 'معطّل'},
        ),
      ],
      save: (values) async {
        final sent = await widget.service.saveOffer(
          {
            'branch_id': _branch,
            'offer_quantity': values['offer_quantity'],
            'offer_price': values['offer_price'],
            // Named only when changed, so an old copy never puts back an old price.
            if (retail == null ||
                (values['retail_price'] as double).toStringAsFixed(2) !=
                    retail.toStringAsFixed(2))
              'retail_price': values['retail_price'],
            // An untouched day keeps the hour set on the web.
            'start_at': values['start_at'] == start && offer != null
                ? offer['start_at']
                : '${values['start_at']} 00:00:00',
            'end_at': values['end_at'] == null
                ? null
                : values['end_at'] == end
                ? offer!['end_at']
                : '${values['end_at']} 23:59:59',
            'is_active': values['is_active'],
          },
          product: {'id': SaleData.id(product['id']), 'name': product['name']},
          offer: offer,
        );
        if (sent != null) message = 'تم حفظ العرض.';
      },
    );
    if (saved && mounted) _done(message);
  }

  Future<void> _delete(Map<String, dynamic> offer) async {
    final deleted = await showRecordForm(
      context,
      title: 'حذف العرض على ${(offer['product'] as Map?)?['name'] ?? ''}؟',
      saveLabel: 'حذف',
      fields: const [],
      save: (_) =>
          widget.service.deleteOffer(_branch, SaleData.id(offer['id'])!),
    );
    if (deleted && mounted) _done('تم حذف العرض.');
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('العروض'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _list.currentState?.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: _canEdit
          ? FloatingActionButton.extended(
              heroTag: null,
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('إضافة عرض'),
            )
          : null,
      body: RecordList(
        key: _list,
        load: _load,
        listKey: 'offers',
        empty: 'لا توجد عروض مطابقة.',
        searchLabel: 'بحث باسم الصنف أو رقمه',
        searchText: (offer) {
          final product = offer['product'] as Map?;
          return '${product?['name'] ?? ''} ${product?['product_number'] ?? ''}';
        },
        where: (offer) => _status == 'all' || _statusOf(offer) == _status,
        header: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final status in _statuses.entries)
                ChoiceChip(
                  label: Text(status.value),
                  selected: _status == status.key,
                  onSelected: (_) => setState(() => _status = status.key),
                ),
            ],
          ),
        ),
        itemBuilder: (_, offer) {
          final product = Map<String, dynamic>.from(
            offer['product'] as Map? ?? const {'name': 'صنف محذوف'},
          );
          final end = _day(offer['end_at']);
          final editable =
              _canEdit &&
              SaleData.id(offer['id']) != null &&
              product['id'] != null;
          return Card(
            child: ListTile(
              title: Text(
                '${product['name']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  'من ${_day(offer['start_at'])} ${end.isEmpty ? 'بلا نهاية' : 'إلى $end'}',
                  _statuses[_statusOf(offer)]!,
                  if (offer['offline_pending'] == true) 'بانتظار الإرسال',
                ].join(' · '),
              ),
              onTap: editable ? () => _edit(product, offer) : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${stockQuantity(offer['offer_quantity'])} بـ ${(SaleData.number(offer['offer_price']) ?? 0).toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (_canEdit && SaleData.id(offer['id']) != null)
                    IconButton(
                      tooltip: 'حذف',
                      onPressed: () => _delete(offer),
                      icon: const Icon(Icons.delete_outline),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// Picks the product a new offer is for.
class _PickProductScreen extends StatefulWidget {
  const _PickProductScreen({required this.branchId, required this.service});
  final int branchId;
  final StockService service;

  @override
  State<_PickProductScreen> createState() => _PickProductScreenState();
}

class _PickProductScreenState extends State<_PickProductScreen> {
  late Future<ProductCatalog> _products = _load();

  Future<ProductCatalog> _load() async {
    final data = await widget.service.products(widget.branchId);
    return ProductCatalog([
      {
        'products': [
          for (final row in (data['products'] as List).whereType<Map>())
            if (SaleData.id(row['id']) != null) row,
        ],
      },
    ]);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('اختر صنف العرض')),
      body: FutureBuilder<ProductCatalog>(
        future: _products,
        builder: (context, answer) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (answer.connectionState != ConnectionState.done)
              const LinearProgressIndicator()
            else if (answer.hasError) ...[
              Text('${answer.error}', textAlign: TextAlign.center),
              TextButton(
                onPressed: () => setState(() => _products = _load()),
                child: const Text('إعادة المحاولة'),
              ),
            ],
            ProductPicker(
              products: answer.data,
              onPicked: (product, {required scanned}) =>
                  Navigator.pop(context, Map<String, dynamic>.from(product)),
            ),
          ],
        ),
      ),
    ),
  );
}
