import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/models/invoice_reference.dart';
import 'package:waslapos_app/models/report_filters.dart';
import 'package:waslapos_app/screens/reports_screen.dart';
import 'package:waslapos_app/screens/purchase_screen.dart';
import 'package:waslapos_app/screens/sales_invoice_screen.dart';
import 'package:waslapos_app/services/note_edit_service.dart';
import 'package:waslapos_app/services/purchase_service.dart';
import 'package:waslapos_app/services/report_center_service.dart';
import 'package:waslapos_app/services/sales_invoice_service.dart';
import 'package:waslapos_app/services/voucher_edit_service.dart';

/// Note 4 is a debit note the user may change.
class _FakeNotes extends NoteEditService {
  final saved = <double>[];

  @override
  Future<Map<String, dynamic>> fetch(int id) async => {
    'id': id,
    'title': 'إشعار مدين',
    'note_number': 'DN-000004',
    'party': 'ابو رشيد',
    'amount': 40,
    'note_date': '2026-11-01',
    'notes': 'فرق سعر',
    'editable': true,
  };

  @override
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String notes,
    int? partyId,
  }) async {
    saved.add(amount);
    return ('تم تعديل إشعار مدين رقم DN-000004.', await fetch(id));
  }
}

/// Voucher 2 is a receipt the user may change.
class _FakeVouchers extends VoucherEditService {
  final saved = <double>[];

  @override
  Future<Map<String, dynamic>> fetch(int id) async => {
    'id': id,
    'title': 'سند قبض',
    'voucher_number': 'R-2',
    'party': 'ابو رشيد',
    'amount': 30,
    'payment_date': '2026-11-01',
    'payment_method': 'cash',
    'notes': '',
    'editable': true,
  };

  @override
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String method,
    required String notes,
  }) async {
    saved.add(amount);
    return ('تم تحديث سند القبض R-2.', await fetch(id));
  }
}

/// Only invoice 7 is a sales invoice the invoice screen edits; purchase 9 likewise.
class _FakeSales extends SalesInvoiceService {
  @override
  Future<Map<String, dynamic>> fetch(
    int branchId, {
    int? id,
    int? before,
    int? after,
    String? search,
  }) async {
    if (id != 7) throw Exception('لا توجد فاتورة مبيعات');
    return {'id': 7, 'invoice_number': 'W-7', 'items': []};
  }
}

class _FakePurchases extends PurchaseService {
  @override
  Future<Map<String, dynamic>> fetch(
    int branchId, {
    int? before,
    int? after,
    String? search,
  }) async {
    if (search != '9') throw Exception('لا توجد فاتورة مشتريات');
    return {'id': 9, 'reference_number': 'P9', 'items': []};
  }
}

class _FakeReports extends ReportCenterService {
  final calls = <(String, Map<String, String>, int)>[];
  final partySearches = <String>[];
  final opened = <Map>[];
  var offline = false;
  Map<String, dynamic> documentRef = {'source_order': 1, 'source_id': 5};

  @override
  Future<Map<String, dynamic>> statementDocument(Map document) async {
    opened.add(document);
    if (offline) throw Exception('لا يوجد اتصال بالإنترنت');
    return {
      'title': 'فاتورة مبيعات S-77',
      'party': 'ابو رشيد',
      'date': '2026-11-01',
      'notes': 'تسليم مساءً',
      'lines': [
        {'name': 'بيبسي', 'quantity': 2, 'price': '60.00', 'total': '120.00'},
      ],
      'totals': [
        {'label': 'الإجمالي', 'value': '120.00'},
        {'label': 'المدفوع', 'value': '0.00'},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> index() async => {
    'groups': [
      {
        'name': 'الحسابات',
        'reports': [
          {
            'key': 'statement',
            'title': 'كشف حساب زبون / مورد',
            'all_branches': true,
          },
          {'key': 'balances', 'title': 'الذمم المدينة والدائنة'},
        ],
      },
      {
        'name': 'المبيعات',
        'reports': [
          {
            'key': 'sales',
            'title': 'ملخص المبيعات يوم بيوم',
            'all_branches': false,
            'branch_ids': [2],
          },
        ],
      },
    ],
    'branches': [
      {'id': 1, 'name': 'الرئيسي'},
      {'id': 2, 'name': 'فانوس'},
    ],
    'own_branch_id': 2,
    'can_see_profit': true,
  };

  @override
  Future<Map<String, dynamic>> show(
    String report,
    Map<String, String> filters, {
    int page = 1,
  }) async {
    calls.add((report, filters, page));
    return {
      'title': report == 'sales' ? 'ملخص المبيعات يوم بيوم' : 'كشف حساب',
      'from': filters['from'],
      'to': filters['to'],
      'branch_name': filters['branch_id'] == '2' ? 'فانوس' : 'كل الفروع',
      'columns': [
        {'key': 'day', 'label': 'اليوم'},
        {'key': 'net', 'label': 'الصافي'},
        if (report != 'sales') {'key': 'reference', 'label': 'المستند'},
      ],
      'rows': [
        [
          '2026-11-0$page',
          '150.00',
          if (report != 'sales') 'RCP-20261212143005-AB12C',
        ],
      ],
      'summary': [
        {'label': 'صافي المبيعات', 'value': '150.00'},
      ],
      'notes': ['ملاحظة للتجربة'],
      if (report == 'statement') 'documents': [documentRef],
      'page': page,
      'last_page': 2,
      'total': 31,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> parties(
    String search, {
    String type = 'all',
  }) async {
    partySearches.add(search);
    return [
      {'id': 7, 'name': 'ابو رشيد', 'code': 'C-7', 'type': 'customer'},
    ];
  }
}

void main() {
  test('filters send only what each report shows, like the web', () {
    final filters = ReportFilters.forReport('sales', DateTime(2026, 11, 27))
      ..branchId = 3
      ..partyId = 9
      ..productId = 4
      ..search = 'شاي'
      ..source = 'pos'
      ..invoiceScope = 'all';

    expect(filters.query('sales'), {
      'from': '2026-11-01',
      'to': '2026-11-27',
      'branch_id': '3',
      'invoice_scope': 'all',
      'source': 'pos',
    });
    expect(filters.query('product-sales', canSeeProfit: true), {
      'from': '2026-11-01',
      'to': '2026-11-27',
      'branch_id': '3',
      'product_id': '4',
      'search': 'شاي',
      'source': 'pos',
      'product_view': 'summary',
      'cost_method': 'recorded',
    });
    expect(filters.query('product-sales').containsKey('cost_method'), isFalse);
    expect(filters.query('statement')['party_id'], '9');

    // «بيانات التوصيل» only when ticked, and only for the invoice reports.
    expect(
      filters.query('pos-invoices').containsKey('delivery_details'),
      isFalse,
    );
    filters.deliveryDetails = true;
    for (final report in ['statement', 'pos-invoices', 'product-history']) {
      expect(filters.query(report)['delivery_details'], '1');
    }
    expect(filters.query('sales').containsKey('delivery_details'), isFalse);
    filters.deliveryDetails = false;
    expect(
      ReportFilters.forReport('expiring', DateTime(2026, 11, 27)).to,
      DateTime(2026, 12, 27),
    );

    filters.setFrom(DateTime(2026, 12, 5));
    expect(ReportFilters.date(filters.to), '2026-12-05');
    filters.setTo(DateTime(2026, 11, 2));
    expect(ReportFilters.date(filters.from), '2026-11-02');

    final periods = ReportFilters.periods(DateTime(2026, 1, 10, 15));
    expect(periods['الشهر السابق'], (
      DateTime(2025, 12),
      DateTime(2025, 12, 31),
    ));
    expect(periods['آخر 30 يوم']!.$1, DateTime(2025, 12, 12));
  });

  test('long server voucher numbers show short in lists', () {
    expect(InvoiceReference.compact('RCV-20261212143005-AB12'), 'RCV-AB12');
    expect(InvoiceReference.compact('VCH-RET-1765540000-123'), 'VCH-RET-123');
    expect(InvoiceReference.compact('EXP-1765540000-456'), 'EXP-456');
    expect(
      InvoiceReference.compact('REF-0f8e2a1c-1111-2222-3333-444455abcdef'),
      'REF-ABCDEF',
    );
    for (final kept in ['OFF000012', 'INV-81', 'ADV-000042', 'تسليم مساءً']) {
      expect(InvoiceReference.compact(kept), kept);
    }
  });

  testWidgets(
    'reports open by group, need an account for the statement and page through rows',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _FakeReports();
      await tester.pumpWidget(
        MaterialApp(
          home: ReportsScreen(
            user: const {'id': 1},
            service: service,
            now: () => DateTime(2026, 11, 27),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The statement waits for an account, as on the web.
      expect(service.calls, isEmpty);
      expect(find.text('اختر حساباً'), findsOneWidget);
      await tester.tap(find.byKey(const Key('report-show')));
      await tester.pumpAndSettle();
      expect(find.text('اختر زبوناً أو مورداً أولاً.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('report-party')));
      await tester.pumpAndSettle();
      expect(service.partySearches, ['']);
      await tester.tap(find.byKey(const Key('report-lookup-0')));
      await tester.pumpAndSettle();
      expect(service.calls.single.$1, 'statement');
      expect(service.calls.single.$2['party_id'], '7');
      expect(find.text('ابو رشيد'), findsOneWidget);

      // A report limited to one branch uses it, and pages through the rows.
      await tester.tap(find.byKey(const Key('report-group-المبيعات')));
      await tester.pumpAndSettle();
      expect(service.calls.last.$1, 'sales');
      expect(service.calls.last.$2['branch_id'], '2');
      expect(find.text('الفرع: فانوس'), findsOneWidget);
      expect(find.text('صافي المبيعات: 150.00'), findsOneWidget);
      expect(find.text('2026-11-01'), findsOneWidget);
      expect(find.text('صفحة 1 من 2 — 31 سطر'), findsOneWidget);

      await tester.tap(find.byKey(const Key('report-next')));
      await tester.pumpAndSettle();
      expect(service.calls.last.$3, 2);
      expect(find.text('2026-11-02'), findsOneWidget);

      // Each column has its own search box over the rows shown.
      await tester.enterText(
        find.byKey(const ValueKey('report-column-search-sales-1')),
        '999',
      );
      await tester.pump();
      expect(find.text('2026-11-02'), findsNothing);
      expect(find.text('لا توجد أسطر تطابق البحث في الأعمدة.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('report-column-search-sales-1')),
        '150',
      );
      await tester.pump();
      expect(find.text('2026-11-02'), findsOneWidget);

      // A quick period reloads the report for it.
      await tester.tap(find.text('أمس'));
      await tester.pumpAndSettle();
      expect(service.calls.last.$2['from'], '2026-11-26');
      expect(service.calls.last.$2['to'], '2026-11-26');
      expect(service.calls.last.$3, 1);
    },
  );

  testWidgets('a statement row opens its invoice or voucher', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _FakeReports();
    await tester.pumpWidget(
      MaterialApp(
        home: ReportsScreen(
          user: const {'id': 1},
          service: service,
          now: () => DateTime(2026, 11, 27),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-party')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-lookup-0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('report-open-hint')), findsOneWidget);

    // Ticking «بيانات التوصيل» reloads the statement with the delivery details.
    expect(service.calls.last.$2.containsKey('delivery_details'), isFalse);
    await tester.tap(
      find.byKey(const Key('report-delivery-details-statement')),
    );
    await tester.pumpAndSettle();
    expect(service.calls.last.$1, 'statement');
    expect(service.calls.last.$2['delivery_details'], '1');
    // A long server voucher number shows short; search finds it either way.
    expect(find.text('RCP-AB12C'), findsOneWidget);
    expect(find.text('RCP-20261212143005-AB12C'), findsNothing);
    for (final query in ['rcp-ab12c', '20261212143005', 'zzz']) {
      await tester.enterText(
        find.byKey(const ValueKey('report-column-search-statement-2')),
        query,
      );
      await tester.pump();
      expect(
        find.text('RCP-AB12C'),
        query == 'zzz' ? findsNothing : findsOneWidget,
      );
    }
    await tester.enterText(
      find.byKey(const ValueKey('report-column-search-statement-2')),
      '',
    );
    await tester.pump();
    await tester.tap(find.text('2026-11-01'));
    await tester.pumpAndSettle();
    expect(service.opened, [
      {'source_order': 1, 'source_id': 5},
    ]);
    expect(find.text('فاتورة مبيعات S-77'), findsOneWidget);
    expect(find.text('بيبسي'), findsOneWidget);
    expect(find.text('2 × 60.00'), findsOneWidget);
    expect(find.text('ملاحظات: تسليم مساءً'), findsOneWidget);
    expect(find.text('طباعة'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
    expect(find.text('فاتورة مبيعات S-77'), findsNothing);

    // Without internet the row says so, and opens once it is back.
    service.offline = true;
    await tester.tap(find.text('2026-11-01'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('statement-document-error')), findsOneWidget);
    service.offline = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.text('فاتورة مبيعات S-77'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    // Other reports' rows open nothing.
    await tester.tap(find.byKey(const Key('report-group-المبيعات')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026-11-01'));
    await tester.pumpAndSettle();
    expect(service.opened, hasLength(3));
    // Reports without invoices have no delivery details to show.
    expect(
      find.byKey(const Key('report-delivery-details-sales')),
      findsNothing,
    );
  });

  testWidgets(
    'a row\'s sales or purchase invoice opens in its screen to edit',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _FakeReports()
        ..documentRef = {'source_order': 1, 'source_id': 7};
      final opened = <(String, Widget)>[];
      final vouchers = _FakeVouchers();
      final notes = _FakeNotes();
      await tester.pumpWidget(
        MaterialApp(
          home: ReportsScreen(
            user: const {'id': 1, 'branch_id': 3},
            service: service,
            salesInvoices: _FakeSales(),
            purchases: _FakePurchases(),
            vouchers: vouchers,
            notes: notes,
            openEditor: (context, title, screen) async =>
                opened.add((title, screen)),
            now: () => DateTime(2026, 11, 27),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-party')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-lookup-0')));
      await tester.pumpAndSettle();
      final loads = service.calls.length;

      await tester.tap(find.text('2026-11-01'));
      await tester.pumpAndSettle();
      expect(opened.single.$1, 'فاتورة مبيعات W-7');
      final sales = opened.single.$2 as SalesInvoiceScreen;
      expect(sales.openInvoice?['id'], 7);
      // Not the read-only view, and the report reloads after editing.
      expect(service.opened, isEmpty);
      expect(service.calls.length, loads + 1);

      service.documentRef = {'source_order': 3, 'source_id': 9};
      await tester.tap(find.byKey(const Key('report-show')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-11-01'));
      await tester.pumpAndSettle();
      expect(opened.last.$1, 'فاتورة مشتريات P9');
      expect((opened.last.$2 as PurchaseScreen).openPurchase?['id'], 9);

      // A receipt opens in the voucher editor and saves; the report reloads.
      service.documentRef = {'source_order': 5, 'source_id': 2};
      await tester.tap(find.byKey(const Key('report-show')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-11-01'));
      await tester.pumpAndSettle();
      expect(find.text('سند قبض R-2'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('voucher-amount')), '45');
      final before = service.calls.length;
      await tester.tap(find.byKey(const Key('voucher-save')));
      await tester.pumpAndSettle();
      expect(vouchers.saved, [45]);
      expect(find.text('سند قبض R-2'), findsNothing);
      expect(service.calls.length, before + 1);

      // What was paid when the invoice was saved opens that invoice.
      service.documentRef = {'source_order': 6, 'source_id': 7};
      await tester.tap(find.byKey(const Key('report-show')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-11-01'));
      await tester.pumpAndSettle();
      expect(opened.last.$1, 'فاتورة مبيعات W-7');

      // A debit or credit note opens in the note editor and saves.
      service.documentRef = {'source_order': 8, 'source_id': 4};
      await tester.tap(find.byKey(const Key('report-show')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-11-01'));
      await tester.pumpAndSettle();
      expect(find.text('إشعار مدين DN-000004'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('note-amount')), '25');
      await tester.tap(find.byKey(const Key('note-save')));
      await tester.pumpAndSettle();
      expect(notes.saved, [25]);
      expect(find.text('إشعار مدين DN-000004'), findsNothing);

      // A purchase return has no editor in the app: it opens read-only.
      service.documentRef = {'source_order': 4, 'source_id': 6};
      await tester.tap(find.byKey(const Key('report-show')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026-11-01'));
      await tester.pumpAndSettle();
      expect(opened, hasLength(3));
      expect(service.opened, [
        {'source_order': 4, 'source_id': 6},
      ]);
    },
  );
}
