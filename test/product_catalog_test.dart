import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/models/product_catalog.dart';

void main() {
  test('search finds «جرانيت» and «غرانيت» by either spelling', () {
    final catalog = ProductCatalog([
      {
        'products': [
          {'id': 1, 'name': 'طنجرة جرانيت سكب حجم 24 سم'},
          {'id': 2, 'name': 'طنجرة سكب غرانيت'},
          {'id': 3, 'name': 'طنجرة ستانلس'},
        ],
      },
    ]);
    for (final query in ['طنجرة سكب غرانيت', 'طنجره سكب جرانيت']) {
      expect(catalog.search(query, null).map((product) => product['id']), [
        1,
        2,
      ]);
    }
  });

  test('search treats ة as ه and every alef form as ا', () {
    final catalog = ProductCatalog([
      {
        'products': [
          {'id': 1, 'name': 'علبة أرز'},
          {'id': 2, 'name': 'علبه ارز'},
          {'id': 3, 'name': 'إبريق'},
        ],
      },
    ]);
    List<Object?> ids(String query) =>
        catalog.search(query, null).map((product) => product['id']).toList();

    expect(ids('علبة'), [1, 2]);
    expect(ids('علبه'), [1, 2]);
    expect(ids('أرز'), [1, 2]);
    expect(ids('ارز'), [1, 2]);
    expect(ids('ابريق'), [3]);
  });

  test('search accepts hamza forms, «ال», Arabic-Indic digits and words in any order', () {
    final catalog = ProductCatalog([
      {
        'products': [
          {'id': 1, 'name': 'إبريق شاي زجاج', 'product_number': 'I00003568'},
          {'id': 2, 'name': 'مسؤول ضوء', 'barcode': '7290123'},
          {'id': 3, 'name': 'طاولة قهوة خشب'},
          {'id': 4, 'name': 'كأس مائي'},
        ],
      },
    ]);
    List<Object?> ids(String query) =>
        catalog.search(query, null).map((product) => product['id']).toList();

    // Keywords in any order, with or without «ال».
    expect(ids('زجاج ابريق'), [1]);
    expect(ids('الابريق'), [1]);
    expect(ids('والطاولة'), [3]);
    expect(ids('خشب القهوه'), [3]);
    // ة/ه, ؤ/و, ء and ئ/ي.
    expect(ids('طاوله'), [3]);
    expect(ids('مسوول'), [2]);
    expect(ids('ضو'), [2]);
    expect(ids('كاس مايي'), [4]);
    // Arabic-Indic digits typed on phones find numbers and barcodes.
    expect(ids('٣٥٦٨'), [1]);
    expect(ids('۷۲۹۰۱۲۳'), [2]);
  });
  test(
    'search lists the most stock first and keeps an exact barcode on top',
    () {
      final catalog = ProductCatalog([
        {
          'products': [
            {'id': 1, 'name': 'كوستر قش تركي', 'stock_quantity': 2},
            {'id': 2, 'name': 'كوستر قش اطار', 'stock_quantity': '40'},
            {'id': 3, 'name': 'كوستر قش حجم 50', 'stock_quantity': null},
            {'id': 4, 'name': 'كوستر قش صغير', 'stock_quantity': 15},
            {'id': 5, 'name': 'صنف آخر', 'barcode': '777', 'stock_quantity': 1},
            {
              'id': 6,
              'name': 'صنف ثاني',
              'barcode': '7771',
              'stock_quantity': 90,
            },
          ],
        },
      ]);
      List<Object?> ids(String query) =>
          catalog.search(query, null).map((product) => product['id']).toList();

      expect(ids('كوستر قش'), [2, 4, 1, 3]);
      expect(ids('777'), [5, 6]);
      expect(ids(''), [6, 2, 4, 1, 5, 3]);
    },
  );
  test(
    'search lists best sellers first and items with no stock anywhere last',
    () {
      final catalog = ProductCatalog([
        {
          'id': 1,
          'products': [
            // Out in every branch: last however well it sold.
            {
              'id': 1,
              'name': 'شاي',
              'sold_quantity': 900,
              'stock_quantity': 0,
              'total_stock_quantity': 0,
            },
            {
              'id': 2,
              'name': 'شاي',
              'sold_quantity': 5,
              'stock_quantity': 80,
              'total_stock_quantity': 80,
            },
            // Out here but in another branch: still ranked by its sales.
            {
              'id': 3,
              'name': 'شاي',
              'sold_quantity': 300,
              'stock_quantity': 0,
              'total_stock_quantity': 4,
            },
            {
              'id': 4,
              'name': 'شاي',
              'sold_quantity': '40',
              'stock_quantity': 2,
              'total_stock_quantity': 2,
            },
            {
              'id': 5,
              'name': 'شاي',
              'stock_quantity': 9,
              'total_stock_quantity': 9,
            },
            {
              'id': 6,
              'name': 'شاي',
              'barcode': 'شاي',
              'stock_quantity': 0,
              'total_stock_quantity': 0,
            },
          ],
        },
      ]);
      List<Object?> ids(String query, [int? category]) => catalog
          .search(query, category)
          .map((product) => product['id'])
          .toList();

      expect(ids('شاي'), [6, 3, 4, 2, 5, 1]);
      // Before anything is typed the list starts from the best sellers too.
      expect(ids(''), [3, 4, 2, 5, 1, 6]);
      expect(ids('', 1), [3, 4, 2, 5, 1, 6]);
    },
  );
  test('search ranks branch stock first, then shared stock for items out in the branch', () {
    final catalog = ProductCatalog([
      {
        'products': [
          {
            'id': 1,
            'name': 'شاي',
            'stock_quantity': 0,
            'shared_stock_quantity': 50,
          },
          {
            'id': 2,
            'name': 'شاي',
            'stock_quantity': 3,
            'shared_stock_quantity': 3,
          },
          {
            'id': 3,
            'name': 'شاي',
            'stock_quantity': 0,
            'shared_stock_quantity': 200,
          },
          {
            'id': 4,
            'name': 'شاي',
            'stock_quantity': 10,
            'shared_stock_quantity': 12,
          },
          {
            'id': 5,
            'name': 'شاي',
            'stock_quantity': -2,
            'shared_stock_quantity': 0,
          },
        ],
      },
    ]);
    expect(
      catalog.search('شاي', null).map((product) => product['id']).toList(),
      [4, 2, 3, 1, 5],
    );
  });
  test(
    'complete barcode detection never consumes a prefix of a longer code',
    () {
      final catalog = ProductCatalog([
        {
          'products': [
            {'id': 1, 'barcode': '001'},
            {'id': 2, 'barcode': '00123'},
            {
              'id': 3,
              'barcode': 'ABC',
              'barcodes': [
                {'barcode': 'ABC456'},
              ],
            },
          ],
        },
      ]);
      expect(catalog.isCompleteBarcode('001'), false);
      expect(catalog.isCompleteBarcode('0012'), false);
      expect(catalog.isCompleteBarcode('00123'), true);
      expect(catalog.isCompleteBarcode('abc'), false);
      expect(catalog.isCompleteBarcode(' abc456 '), true);
    },
  );
  test('Arabic catalog search matches word order spelling marks and product number', () {
    final catalog = ProductCatalog([
      {
        'id': 1,
        'products': [
          {
            'id': 12,
            'product_number': 'P-250',
            'name': 'قَهْوَة أحمد عربي',
            'barcode': '0012',
          },
        ],
      },
    ]);
    expect(catalog.search('عربى احمد', null).single['id'], 12);
    expect(catalog.search('P-250', null).single['id'], 12);
    expect(catalog.search('قهوة', null).single['id'], 12);
  });
  final categories = [
    {
      'id': 1,
      'products': [
        {
          'id': 1,
          'name': 'Coffee',
          'barcode': '001',
          'barcodes': [
            {'barcode': 'ALIAS'},
          ],
        },
        {'id': 2, 'name': 'Tea', 'barcode': '002'},
      ],
    },
    {
      'id': 2,
      'products': [
        {'id': 3, 'name': 'Milk', 'barcode': '003'},
      ],
    },
  ];
  test('indexed barcode preserves aliases, case, zeros and misses', () {
    final catalog = ProductCatalog(categories);
    expect(catalog.findBarcode(' alias ')?['id'], 1);
    expect(catalog.findBarcode('001')?['id'], 1);
    expect(catalog.findBarcode('1'), isNull);
    expect(catalog.findBarcode(''), isNull);
    final copy = catalog.findBarcode('001')!;
    copy['name'] = 'changed';
    expect(catalog.findBarcode('001')?['name'], 'Coffee');
  });
  test(
    'search caches unchanged views and honors categories and barcode fragments',
    () {
      final catalog = ProductCatalog(categories);
      final first = catalog.search('', 1);
      expect(first.length, 2);
      expect(identical(first, catalog.search('', 1)), isTrue);
      expect(catalog.search('', 2).single['id'], 3);
      expect(catalog.search('MIL', 1).single['id'], 3);
      expect(catalog.search('lia', null).single['id'], 1);
      expect(catalog.search('nothing', null), isEmpty);
    },
  );
  test(
    'new catalog replaces stale prices and duplicate codes keep first match',
    () {
      final catalog = ProductCatalog([
        {
          'id': 1,
          'products': [
            {'id': 1, 'name': 'A', 'barcode': 'x', 'retail_price': 12},
            {'id': 2, 'name': 'B', 'barcode': 'x', 'retail_price': 25},
          ],
        },
      ]);
      expect(catalog.findBarcode('x')?['id'], 1);
      expect(catalog.findBarcode('x')?['retail_price'], 12);
    },
  );
}
