import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/widgets/cash_return_dialog.dart';

void main() {
  Future<Future<CashReturnDecision?>> open(WidgetTester tester) async {
    late Future<CashReturnDecision?> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = showCashReturnDialog(
              context,
              lines: [
                {'name': 'شامبو', 'quantity': -1},
              ],
              total: 35,
              paymentMethod: 'cash',
              hasCustomer: false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  bool hasFocus(WidgetTester tester, Key key) =>
      tester.widget<FilledButton>(find.byKey(key)).focusNode!.hasFocus;

  testWidgets('Enter moves from field to field and saves on the button', (
    tester,
  ) async {
    final result = await open(tester);
    await tester.enterText(find.byKey(const Key('return-reason')), 'تالف');

    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus,
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('return-refund')),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode,
    );

    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    // The payment method dropdown takes Enter without opening its menu.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('بطاقة'), findsNothing);
    expect(hasFocus(tester, const Key('return-confirm')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final decision = await result;
    expect(decision?.reason, 'تالف');
    expect(decision?.refund, 35);
  });

  testWidgets('F3 saves the return from any field', (tester) async {
    final result = await open(tester);
    await tester.enterText(find.byKey(const Key('return-reason')), 'سبب');

    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();

    expect(find.text('تأكيد المرتجع'), findsNothing);
    expect((await result)?.reason, 'سبب');
  });
}
