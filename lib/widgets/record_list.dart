import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import 'saved_copy_notice.dart';

/// A page of server records: loading, error with retry, search, the saved-copy notice, and
/// «عرض المزيد» when the server sends the list in pages.
class RecordList extends StatefulWidget {
  const RecordList({
    super.key,
    required this.load,
    required this.listKey,
    required this.itemBuilder,
    required this.empty,
    this.searchText,
    this.searchLabel = 'بحث',
    this.header,
    this.where,
    this.query,
  });

  final Future<Map<String, dynamic>> Function(int page) load;

  /// Where the answer holds the rows: a list, or Laravel's page of one.
  final String listKey;
  final Widget Function(BuildContext context, Map<String, dynamic> row)
  itemBuilder;
  final String empty;

  /// What a row is found by; no search box when null.
  final String Function(Map<String, dynamic> row)? searchText;
  final String searchLabel;
  final Widget? header;
  final bool Function(Map<String, dynamic> row)? where;

  /// The filters [load] uses; the list is read again when they change.
  final Object? query;

  @override
  State<RecordList> createState() => RecordListState();
}

class RecordListState extends State<RecordList> {
  final _rows = <Map<String, dynamic>>[];

  /// Each row's search text, prepared once: the products list has thousands of rows.
  final _searchTexts = Map<Map<String, dynamic>, String>.identity();
  Map<String, dynamic>? _first;
  int _page = 0, _lastPage = 1;

  /// The latest request: an answer to an older one (other filters) is dropped.
  int _request = 0;
  bool _busy = false;
  String? _error;
  String _search = '';

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(RecordList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) reload();
  }

  Future<void> reload() => _load(1);

  Future<void> _load(int page) async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await widget.load(page);
      if (!mounted || request != _request) return;
      final list = data[widget.listKey];
      final rows = list is Map ? list['data'] : list;
      if (rows is! List) throw const FormatException('تعذر قراءة القائمة.');
      setState(() {
        if (page == 1) {
          _rows.clear();
          _searchTexts.clear();
          _first = data;
        }
        _rows.addAll(
          rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)),
        );
        _page = page;
        _lastPage = list is Map ? int.tryParse('${list['last_page']}') ?? 1 : 1;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = error is FormatException ? error.message : '$error';
        // Never leave another filter's rows under the new one.
        if (page == 1) {
          _rows.clear();
          _first = null;
        }
      });
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = ProductCatalog.normalizeSearch(_search);
    final rows = [
      for (final row in _rows)
        if ((widget.where?.call(row) ?? true) &&
            (widget.searchText == null ||
                ProductCatalog.matchesWords(
                  _searchTexts[row] ??= ProductCatalog.normalizeSearch(
                    widget.searchText!(row),
                  ),
                  query,
                )))
          row,
    ];
    final top = [
      ?widget.header,
      if (widget.searchText != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            key: const Key('record-search'),
            decoration: InputDecoration(
              labelText: widget.searchLabel,
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (text) => setState(() => _search = text),
          ),
        ),
      SavedCopyNotice(_first),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => _load(_page + 1),
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        )
      else if (!_busy && rows.isEmpty)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            query.isEmpty ? widget.empty : 'لا توجد نتائج مطابقة.',
            textAlign: TextAlign.center,
          ),
        ),
    ];
    final more = _error == null && _page > 0 && _page < _lastPage;
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        itemCount: top.length + rows.length + (more ? 1 : 0),
        itemBuilder: (context, index) {
          if (index < top.length) return top[index];
          final row = index - top.length;
          if (row < rows.length) return widget.itemBuilder(context, rows[row]);
          return TextButton(
            onPressed: _busy ? null : () => _load(_page + 1),
            child: const Text('عرض المزيد'),
          );
        },
      ),
    );
  }
}

/// The day of a server date, or an empty text.
String recordDay(Object? date) {
  final at = DateTime.tryParse('${date ?? ''}')?.toLocal();
  return at == null ? '' : SavedCopyNotice.time(at).split(' ').first;
}
