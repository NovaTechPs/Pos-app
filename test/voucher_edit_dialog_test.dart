import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/services/voucher_edit_service.dart';
import 'package:waslapos_app/widgets/voucher_edit_dialog.dart';

class _Vouchers extends VoucherEditService {
  _Vouchers({this.editable = true, this.offline = false});
  final bool editable;
  bool offline;
  final saves = <(double, String, String, String)>[];

  @override
  Future<Map<String, dynamic>> fetch(int id) async {
    if (offline) throw Exception('لا يوجد اتصال بالإنترنت');
    return {
      'id': id,
      'title': 'سند صرف',
      'voucher_number': 'P-3',
      'party': 'مورد الأواني',
      'amount': 80,
      'payment_date': '2026-12-01',
      'payment_method': 'cash',
      'notes': 'دفعة أولى',
      'linked': 'PUR-9',
      'editable': editable,
      if (!editable) 'refusal': 'لا تملك صلاحية تعديل هذا السند.',
    };
  }

  @override
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String method,
    required String notes,
  }) async {
    saves.add((amount, date, method, notes));
    return ('تم تحديث سند الصرف P-3.', await fetch(id));
  }
}

/// A receipt or payment voucher tapped in a report opens here to change.
void main() {
  Future<bool?> open(WidgetTester tester, _Vouchers service) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showVoucherEditor(
                context,
                3,
                service: service,
              ),
              child: const Text('افتح'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('a voucher opens with its details and saves the changes', (
    tester,
  ) async {
    final service = _Vouchers();
    await open(tester, service);
    expect(find.text('سند صرف P-3'), findsOneWidget);
    expect(find.text('الطرف: مورد الأواني'), findsOneWidget);
    expect(find.text('على الفاتورة: PUR-9'), findsOneWidget);
    expect(find.text('2026-12-01'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('voucher-amount')), '50');
    await tester.enterText(find.byKey(const Key('voucher-notes')), 'تعديل');
    await tester.tap(find.byKey(const Key('voucher-method')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بطاقة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voucher-save')));
    await tester.pumpAndSettle();

    expect(service.saves, [(50.0, '2026-12-01', 'card', 'تعديل')]);
    expect(find.text('سند صرف P-3'), findsNothing);
    expect(find.text('تم تحديث سند الصرف P-3.'), findsOneWidget);
  });

  testWidgets('a voucher the user may not change opens to read', (
    tester,
  ) async {
    await open(tester, _Vouchers(editable: false));
    expect(find.byKey(const Key('voucher-refusal')), findsOneWidget);
    expect(find.byKey(const Key('voucher-save')), findsNothing);
    final amount = tester.widget<TextField>(
      find.byKey(const Key('voucher-amount')),
    );
    expect(amount.enabled, isFalse);
  });

  testWidgets('without internet it says so and opens once it is back', (
    tester,
  ) async {
    final service = _Vouchers(offline: true);
    await open(tester, service);
    expect(find.byKey(const Key('voucher-error')), findsOneWidget);
    service.offline = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.text('سند صرف P-3'), findsOneWidget);
  });
}
