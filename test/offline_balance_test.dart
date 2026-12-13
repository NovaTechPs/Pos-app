import 'package:flutter_test/flutter_test.dart';
import 'package:waslapos_app/models/offline_balance.dart';

/// The balance printed on a receipt saved without internet.
void main() {
  test('a payment above the invoice lowers the balance by the difference', () {
    // As on the receipt: 910 sold, 1510 paid, 1459 owed before.
    final order = OfflineBalance.fill({
      'id': 'local:a',
      'customer_id': 7,
      'total': 910,
      'paid_amount': 1510,
    }, known: 1459);

    expect(order['previous_balance'], 1459);
    expect(order['current_balance'], 859);
  });

  test('the customer\'s other sales and vouchers waiting to sync count', () {
    final order = OfflineBalance.fill(
      {'id': 'local:c', 'customer_id': 7, 'total': 100, 'paid_amount': 0},
      known: 50,
      pending: [
        // An unpaid sale of 200 to this customer, still queued.
        {
          'order': {
            'id': 'local:a',
            'customer_id': 7,
            'total': 200,
            'paid_amount': 0,
          },
        },
        // A receipt of 30 from this customer, still queued.
        {
          'result_key': 'voucher',
          'order': {'id': 'local:b', 'party_id': 7, 'amount': 30},
        },
        // Another customer's sale, and this sale itself, do not count again.
        {
          'order': {
            'id': 'local:x',
            'customer_id': 8,
            'total': 999,
            'paid_amount': 0,
          },
        },
        {
          'order': {
            'id': 'local:c',
            'customer_id': 7,
            'total': 100,
            'paid_amount': 0,
          },
        },
      ],
    );

    expect(order['previous_balance'], 220);
    expect(order['current_balance'], 320);
  });

  test('a sale fully paid in cash keeps the balance', () {
    final order = OfflineBalance.fill({
      'id': 'local:a',
      'customer_id': 7,
      'total': 80,
    }, known: 40);
    expect(order['current_balance'], 40);
  });

  test('nothing is added without a customer, a known balance, or for the server\'s own', () {
    expect(
      OfflineBalance.fill({
        'total': 10,
      }, known: 5).containsKey('current_balance'),
      isFalse,
    );
    expect(
      OfflineBalance.fill({
        'customer_id': 7,
        'total': 10,
      }, known: null).containsKey('current_balance'),
      isFalse,
    );
    expect(
      OfflineBalance.fill({
        'customer_id': 7,
        'total': 10,
        'current_balance': 3,
      }, known: 5)['current_balance'],
      3,
    );
  });
}
