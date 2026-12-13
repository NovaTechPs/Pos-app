import 'sale_data.dart';

/// The customer's balance printed on a receipt saved without internet: the server sends the
/// real one with every confirmed sale, but a queued sale has only what the device knows.
///
/// It starts from the balance last read from the server ([known]), adds the customer's other
/// sales and vouchers still waiting to sync ([pending], as the offline outbox keeps them), then
/// this sale: its total less what the customer paid. A payment above the total lowers it.
class OfflineBalance {
  const OfflineBalance._();

  /// Fills `previous_balance` and `current_balance` on a queued sale [order] for a customer,
  /// unless the order already carries the server's balance or has no customer.
  static Map<String, dynamic> fill(
    Map<String, dynamic> order, {
    required double? known,
    List<Map<String, dynamic>> pending = const [],
  }) {
    final customerId = SaleData.id(order['customer_id']);
    if (customerId == null ||
        known == null ||
        order['current_balance'] != null ||
        order['type'] == 'return') {
      return order;
    }
    var previous = known;
    for (final record in pending) {
      final other = record['order'];
      if (other is! Map || other['id'] == order['id']) continue;
      final otherCustomer = SaleData.id(
        other['customer_id'] ?? other['party_id'],
      );
      if (otherCustomer != customerId) continue;
      previous += _effect(other, voucher: record['result_key'] == 'voucher');
    }
    final current = previous + _effect(order);
    return {
      ...order,
      'previous_balance': _round(previous),
      'current_balance': _round(current),
    };
  }

  /// What a sale or voucher adds to what the customer owes.
  static double _effect(Map order, {bool voucher = false}) {
    if (voucher || order['type'] == 'receipt') {
      return -(SaleData.number(order['amount'] ?? order['total']) ?? 0);
    }
    final total = SaleData.number(order['total'] ?? order['total_amount']) ?? 0;
    final paid = SaleData.number(order['paid_amount']) ?? total;
    return total - paid;
  }

  static double _round(double value) => (value * 100).roundToDouble() / 100;
}
