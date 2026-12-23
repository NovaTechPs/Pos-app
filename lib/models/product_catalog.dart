import '../services/barcode_service.dart';
import 'sale_data.dart';

/// A screen-local index, replaced whenever prices or catalog data are refreshed.
class ProductCatalog {
  ProductCatalog(List<dynamic> categories) {
    for (final category in categories) {
      final categoryId = SaleData.id(category['id']);
      final entries = <_Entry>[];
      for (final product in (category['products'] as List? ?? const [])) {
        final codes = BarcodeService.codes(product).toList(growable: false);
        final entry = _Entry(
          product,
          normalizeSearch(
            '${product['name']} ${product['id']} ${product['product_number'] ?? ''}',
          ),
          codes,
        );
        _entries.add(entry);
        entries.add(entry);
        for (final code in codes) {
          _barcodes.putIfAbsent(code, () => product);
        }
      }
      (_categories[categoryId] ??= []).addAll(entries);
    }
    _all = _ranked(_entries, '');
    final codes = _barcodes.keys.toList()..sort();
    for (var i = 0; i + 1 < codes.length; i++) {
      if (codes[i + 1].startsWith(codes[i])) _barcodePrefixes.add(codes[i]);
    }
  }

  final _entries = <_Entry>[];
  final _categories = <int?, List<_Entry>>{};
  final _rankedCategories = <int?, List<dynamic>>{};
  final _barcodes = <String, dynamic>{};
  final _barcodePrefixes = <String>{};
  bool isCompleteBarcode(String value) {
    final code = BarcodeService.normalize(value);
    return _barcodes.containsKey(code) && !_barcodePrefixes.contains(code);
  }

  late final List<dynamic> _all;
  String? _lastQuery;
  int? _lastCategory;
  List<dynamic>? _lastResult;

  Map<String, dynamic>? findBarcode(String code) {
    final product = _barcodes[BarcodeService.normalize(code)];
    return product == null ? null : Map<String, dynamic>.from(product);
  }

  List<dynamic> search(String value, int? categoryId) {
    final query = normalizeSearch(value);
    if (_lastResult != null &&
        query == _lastQuery &&
        categoryId == _lastCategory) {
      return _lastResult!;
    }
    _lastQuery = query;
    _lastCategory = categoryId;
    final words = query.split(' ');
    return _lastResult = query.isEmpty
        ? (categoryId == null
              ? _all
              : _rankedCategories[categoryId] ??= _ranked(
                  _categories[categoryId] ?? const [],
                  '',
                ))
        : _ranked(
            _entries
                .where(
                  (entry) =>
                      words.every((word) => _hasWord(entry.name, word)) ||
                      entry.codes.any((code) => code.contains(query)),
                )
                .toList(),
            query,
          );
  }

  /// Exact barcode or product number first (a scan stays on top); items with no
  /// stock in any branch go last. Otherwise the best sellers come first, then the
  /// most stock in this branch, then items out in the branch by their shared stock.
  /// Equal items keep their catalog order. An empty [query] has no exact match.
  static List<dynamic> _ranked(List<_Entry> matches, String query) {
    int exact(_Entry entry) =>
        query.isNotEmpty &&
            (entry.codes.contains(query) ||
                normalizeSearch('${entry.product['product_number'] ?? ''}') ==
                    query)
        ? 0
        : 1;
    double? value(_Entry entry, String key) =>
        SaleData.number(entry.product[key]);
    double local(_Entry entry) => value(entry, 'stock_quantity') ?? 0;
    // Older servers send no total: the shared stock, else this branch's, stands in.
    double everywhere(_Entry entry) =>
        value(entry, 'total_stock_quantity') ??
        value(entry, 'shared_stock_quantity') ??
        local(entry);
    int empty(_Entry entry) => everywhere(entry) > 0 ? 0 : 1;
    double sold(_Entry entry) => value(entry, 'sold_quantity') ?? 0;
    int tier(_Entry entry) => local(entry) > 0 ? 0 : 1;
    double stock(_Entry entry) => local(entry) > 0
        ? local(entry)
        : value(entry, 'shared_stock_quantity') ?? 0;
    final ranked = [
      for (var i = 0; i < matches.length; i++)
        (
          i,
          matches[i],
          exact(matches[i]),
          empty(matches[i]),
          sold(matches[i]),
          tier(matches[i]),
          stock(matches[i]),
        ),
    ];
    ranked.sort((a, b) {
      var order = a.$3.compareTo(b.$3);
      if (order == 0) order = a.$4.compareTo(b.$4);
      if (order == 0) order = b.$5.compareTo(a.$5);
      if (order == 0) order = a.$6.compareTo(b.$6);
      if (order == 0) order = b.$7.compareTo(a.$7);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
    return List<dynamic>.unmodifiable(ranked.map((item) => item.$2.product));
  }

  /// True when every word of an already normalized [query] appears in [text], in any order,
  /// the same way the product search matches (\u00AB\u0628\u064A\u0628\u0633\u064A \u0644\u062A\u0631\u00BB finds \u00AB\u0644\u062A\u0631 \u0628\u064A\u0628\u0633\u064A\u00BB).
  static bool matchesWords(String text, String query) {
    if (query.isEmpty) return true;
    return query.split(' ').every((word) => _hasWord(text, word));
  }

  /// A word is found as typed, or without a leading «ال»/«وال»/«بال»… so «الابريق»
  /// still finds «ابريق».
  static bool _hasWord(String text, String word) {
    if (text.contains(word)) return true;
    final bare = word.replaceFirst(_article, '');
    return bare.length >= 2 && bare != word && text.contains(bare);
  }

  static final _article = RegExp('^(?:[وفبكل])?ال');
  static final _digits = RegExp('[٠-٩۰-۹]');

  static final _marks = RegExp(r'[\u064B-\u065F\u0670\u0640]');
  static final _alef = RegExp('[أإآٱ]');
  static final _spaces = RegExp(r'\s+');

  /// One spelling for search: no diacritics or tatweel, ا for every alef, ي for ى/ئ, و for ؤ,
  /// ه for ة, «جرانيت» for «غرانيت», no lone hamza, and Western digits for the Arabic-Indic ones phone keyboards type.
  static String normalizeSearch(String value) => value
      .toLowerCase()
      .replaceAll(_marks, '')
      .replaceAll(_alef, 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ئ', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ء', '')
      .replaceAll('ة', 'ه')
      .replaceAll('غرانيت', 'جرانيت')
      .replaceAllMapped(_digits, (match) {
        final unit = match[0]!.codeUnitAt(0);
        return '${unit >= 0x06F0 ? unit - 0x06F0 : unit - 0x0660}';
      })
      .replaceAll(_spaces, ' ')
      .trim();
}

class _Entry {
  const _Entry(this.product, this.name, this.codes);
  final dynamic product;
  final String name;
  final List<String> codes;
}
