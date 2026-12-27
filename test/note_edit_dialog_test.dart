import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/services/note_edit_service.dart';
import 'package:waslapos_app/widgets/note_edit_dialog.dart';

class _Notes extends NoteEditService {
  _Notes({this.editable = true, this.partyId = 7});
  final bool editable;
  final int? partyId;
  final saves = <(double, String, String, int?)>[];

  @override
  Future<List<dynamic>> parties() async => [
    {'id': 7, 'name': 'محل النور', 'type': 'customer'},
    {'id': 9, 'name': 'مورد البدر', 'type': 'supplier', 'phone': '0599'},
  ];

  @override
  Future<Map<String, dynamic>> fetch(int id) async => {
    'id': id,
    'title': 'إشعار دائن',
    'note_number': 'CN-000002',
    'party_id': ?partyId,
    'party': 'محل النور',
    'amount': 15,
    'note_date': '2026-12-03',
    'notes': 'خصم كمية',
    'editable': editable,
    if (!editable) 'refusal': 'لا تملك صلاحية تعديل الإشعارات.',
  };

  @override
  Future<(String, Map<String, dynamic>)> save(
    int id, {
    required double amount,
    required String date,
    required String notes,
    int? partyId,
  }) async {
    saves.add((amount, date, notes, partyId));
    return ('تم تعديل إشعار دائن رقم CN-000002.', await fetch(id));
  }
}

/// A debit or credit note tapped in a report opens here to change.
void main() {
  Future<void> open(WidgetTester tester, _Notes service) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showNoteEditor(context, 2, service: service),
              child: const Text('افتح'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
  }

  testWidgets('a note opens with its details and saves the changes', (
    tester,
  ) async {
    final service = _Notes();
    await open(tester, service);
    expect(find.text('إشعار دائن CN-000002'), findsOneWidget);
    expect(find.text('محل النور'), findsOneWidget);
    expect(find.text('2026-12-03'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('note-amount')), '20');
    await tester.enterText(find.byKey(const Key('note-notes')), 'بعد المراجعة');
    await tester.tap(find.byKey(const Key('note-save')));
    await tester.pumpAndSettle();

    expect(service.saves, [(20.0, '2026-12-03', 'بعد المراجعة', null)]);
    expect(find.text('تم تعديل إشعار دائن رقم CN-000002.'), findsOneWidget);
  });

  testWidgets('a note moves to the account picked by name', (tester) async {
    final service = _Notes();
    await open(tester, service);
    await tester.tap(find.byKey(const Key('note-party')));
    await tester.pumpAndSettle();
    expect(find.text('عميل نقدي'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'البدر');
    await tester.pumpAndSettle();
    await tester.tap(find.text('مورد البدر'));
    await tester.pumpAndSettle();
    expect(find.text('مورد البدر'), findsOneWidget);

    await tester.tap(find.byKey(const Key('note-save')));
    await tester.pumpAndSettle();
    expect(service.saves, [(15.0, '2026-12-03', 'خصم كمية', 9)]);
  });

  testWidgets('a server that keeps the account shows its name to read', (
    tester,
  ) async {
    await open(tester, _Notes(partyId: null));
    expect(find.byKey(const Key('note-party')), findsNothing);
    expect(find.text('الطرف: محل النور'), findsOneWidget);
    expect(find.byKey(const Key('note-save')), findsOneWidget);
  });

  testWidgets('a note the user may not change opens to read', (tester) async {
    await open(tester, _Notes(editable: false));
    expect(find.byKey(const Key('note-refusal')), findsOneWidget);
    expect(find.byKey(const Key('note-save')), findsNothing);
  });
}
