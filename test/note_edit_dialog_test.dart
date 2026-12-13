import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/services/note_edit_service.dart';
import 'package:waslapos_app/widgets/note_edit_dialog.dart';

class _Notes extends NoteEditService {
  _Notes({this.editable = true});
  final bool editable;
  final saves = <(double, String, String)>[];

  @override
  Future<Map<String, dynamic>> fetch(int id) async => {
    'id': id,
    'title': 'إشعار دائن',
    'note_number': 'CN-000002',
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
  }) async {
    saves.add((amount, date, notes));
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
    expect(find.text('الطرف: محل النور'), findsOneWidget);
    expect(find.text('2026-12-03'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('note-amount')), '20');
    await tester.enterText(find.byKey(const Key('note-notes')), 'بعد المراجعة');
    await tester.tap(find.byKey(const Key('note-save')));
    await tester.pumpAndSettle();

    expect(service.saves, [(20.0, '2026-12-03', 'بعد المراجعة')]);
    expect(find.text('تم تعديل إشعار دائن رقم CN-000002.'), findsOneWidget);
  });

  testWidgets('a note the user may not change opens to read', (tester) async {
    await open(tester, _Notes(editable: false));
    expect(find.byKey(const Key('note-refusal')), findsOneWidget);
    expect(find.byKey(const Key('note-save')), findsNothing);
  });
}
