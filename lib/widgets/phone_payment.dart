import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The web POS phone layout's payment parts, shared by the phone sale screens:
/// the «تفاصيل الدفع» row, the sticky bottom bar (save · details · net) and the
/// «تفاصيل الدفع» bottom sheet (methods, amount tiles, «حفظ وطباعة» and «تطبيق»).
class PhonePaymentColors {
  static const slate50 = Color(0xFFF8FAFC);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate300 = Color(0xFFCBD5E1);
  static const slate500 = Color(0xFF64748B);
  static const slate600 = Color(0xFF475569);
  static const slate700 = Color(0xFF334155);
  static const slate900 = Color(0xFF0F172A);
  static const blue50 = Color(0xFFEFF6FF);
  static const blue300 = Color(0xFF93C5FD);
  static const blue700 = Color(0xFF1D4ED8);
  static const indigo500 = Color(0xFF6366F1);
  static const indigo700 = Color(0xFF4338CA);
  static const green100 = Color(0xFFDCFCE7);
  static const green300 = Color(0xFF86EFAC);
  static const green700 = Color(0xFF15803D);
  static const green900 = Color(0xFF14532D);
  static const emerald50 = Color(0xFFECFDF5);
  static const emerald200 = Color(0xFFA7F3D0);
  static const emerald700 = Color(0xFF047857);
  static const emerald800 = Color(0xFF065F46);
  static const amber50 = Color(0xFFFFFBEB);
  static const amber200 = Color(0xFFFDE68A);
  static const amber700 = Color(0xFFB45309);
  static const rose100 = Color(0xFFFFE4E6);
  static const rose300 = Color(0xFFFDA4AF);
  static const rose600 = Color(0xFFE11D48);
  static const rose700 = Color(0xFFBE123C);
  static const rose800 = Color(0xFF9F1239);
}

typedef _C = PhonePaymentColors;

const phonePaymentMethods = [
  ('cash', 'نقدي', Icons.payments_outlined),
  ('card', 'بطاقة', Icons.credit_card),
  ('bank_transfer', 'تحويل', Icons.account_balance_outlined),
  ('cheque', 'شيك', Icons.edit_square),
];

String phoneMethodLabel(String method) =>
    phonePaymentMethods
        .where((entry) => entry.$1 == method)
        .map((entry) => entry.$2)
        .firstOrNull ??
    method;

/// The web's number_format: 1,234.50.
String phoneMoneyGrouped(double value) {
  final fixed = value.abs().toStringAsFixed(2);
  final whole = fixed.split('.').first;
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${value < 0 ? '-' : ''}$grouped.${fixed.split('.').last}';
}

/// What the sheet and the bar show, read again each time the screen changes.
class PhonePaymentData {
  const PhonePaymentData({
    required this.subtotal,
    required this.net,
    required this.paid,
    required this.method,
    this.returnMode = false,
    this.locked = false,
    this.paymentLocked = false,
    this.discountPercent = false,
    this.savedInvoice = false,
    this.hasLines = true,
  });

  /// «الإجمالي»: the lines before the discount.
  final double subtotal;

  /// «الصافي للدفع»: below zero on a return («المسترد»).
  final double net;

  /// What was typed in «المدفوع» (zero while empty).
  final double paid;
  final String method;
  final bool returnMode;

  /// A saved invoice only being viewed: every field is read-only.
  final bool locked;

  /// The payment and its method can't change (a saved invoice's receipt).
  final bool paymentLocked;
  final bool discountPercent;

  /// «حفظ وطباعة» just prints a saved invoice: it reads «طباعة».
  final bool savedInvoice;
  final bool hasLines;
}

/// «تفاصيل الدفع» row under the invoice: the method and what was paid; a tap opens the sheet.
class PhonePaymentRow extends StatelessWidget {
  const PhonePaymentRow({
    super.key,
    required this.method,
    required this.paid,
    required this.onTap,
  });

  final String method;
  final double paid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _C.slate200),
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        key: const Key('phone-payment-row'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                const Icon(Icons.credit_card, size: 20, color: _C.slate700),
                const SizedBox(width: 8),
                const Text(
                  'تفاصيل الدفع',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _C.slate900,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${phoneMethodLabel(method)} · المدفوع ',
                        ),
                        TextSpan(text: phoneMoneyGrouped(paid)),
                      ],
                    ),
                    key: const Key('phone-payment-summary'),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _C.slate600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.keyboard_arrow_down,
                  size: 18,
                  color: _C.slate500,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The web's sticky phone bar: «حفظ الفاتورة», «تفاصيل الدفع» and «الصافي للدفع».
class PhoneCheckoutBar extends StatelessWidget {
  const PhoneCheckoutBar({
    super.key,
    required this.net,
    required this.onSave,
    required this.onDetails,
    this.saveLabel = 'حفظ الفاتورة',
    this.returnMode = false,
    this.busy = false,
  });

  final double net;
  final VoidCallback? onSave;
  final VoidCallback onDetails;
  final String saveLabel;
  final bool returnMode;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final refund = net < 0;
    return SafeArea(
      top: false,
      child: Container(
        key: const Key('phone-checkout-bar'),
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _C.slate200),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F0F172A),
              blurRadius: 24,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SizedBox(
          height: 48,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Opacity(
                  opacity: onSave == null ? .45 : 1,
                  child: Material(
                    color: returnMode ? _C.rose600 : _C.blue700,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: const Key('phone-save'),
                      onTap: busy ? null : onSave,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.check,
                                      size: 20,
                                      color: Colors.white,
                                    ),
                              const SizedBox(width: 6),
                              Text(
                                saveLabel,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  side: const BorderSide(color: _C.slate300),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: InkWell(
                  key: const Key('phone-payment-details'),
                  onTap: onDetails,
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.credit_card, size: 20, color: _C.slate900),
                        SizedBox(width: 4),
                        Text(
                          'تفاصيل الدفع',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _C.slate900,
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_up,
                          size: 16,
                          color: _C.slate900,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  key: const Key('phone-net'),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: refund ? _C.rose100 : _C.green100,
                    border: Border.all(
                      color: refund ? _C.rose300 : _C.green300,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          refund ? 'المسترد' : 'الصافي للدفع',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: refund ? _C.rose700 : _C.green700,
                          ),
                        ),
                        Text(
                          '₪ ${phoneMoneyGrouped(net.abs())}',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 20,
                            height: 1.2,
                            fontWeight: FontWeight.w900,
                            color: refund ? _C.rose800 : _C.green900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the web's «تفاصيل الدفع» sheet over the phone sale screen.
Future<void> showPhonePaymentSheet(
  BuildContext context, {
  required Listenable refresh,
  required PhonePaymentData Function() data,
  required ValueChanged<String> onMethod,
  required TextEditingController discount,
  required ValueChanged<String> onDiscount,
  VoidCallback? onDiscountType,
  TextEditingController? delivery,
  ValueChanged<String>? onDelivery,
  required TextEditingController paid,
  required ValueChanged<String> onPaid,
  required VoidCallback onSavePrint,
  List<Widget> extras = const [],
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.white,
  barrierColor: const Color(0x730F172A),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  constraints: BoxConstraints(
    maxHeight: MediaQuery.sizeOf(context).height * .88,
  ),
  builder: (_) => Directionality(
    textDirection: TextDirection.rtl,
    child: _PhonePaymentSheet(
      refresh: refresh,
      data: data,
      onMethod: onMethod,
      discount: discount,
      onDiscount: onDiscount,
      onDiscountType: onDiscountType,
      delivery: delivery,
      onDelivery: onDelivery,
      paid: paid,
      onPaid: onPaid,
      onSavePrint: onSavePrint,
      extras: extras,
    ),
  ),
);

class _PhonePaymentSheet extends StatefulWidget {
  const _PhonePaymentSheet({
    required this.refresh,
    required this.data,
    required this.onMethod,
    required this.discount,
    required this.onDiscount,
    required this.onDiscountType,
    required this.delivery,
    required this.onDelivery,
    required this.paid,
    required this.onPaid,
    required this.onSavePrint,
    required this.extras,
  });

  final Listenable refresh;
  final PhonePaymentData Function() data;
  final ValueChanged<String> onMethod;
  final TextEditingController discount;
  final ValueChanged<String> onDiscount;
  final VoidCallback? onDiscountType;
  final TextEditingController? delivery;
  final ValueChanged<String>? onDelivery;
  final TextEditingController paid;
  final ValueChanged<String> onPaid;
  final VoidCallback onSavePrint;
  final List<Widget> extras;

  @override
  State<_PhonePaymentSheet> createState() => _PhonePaymentSheetState();
}

class _PhonePaymentSheetState extends State<_PhonePaymentSheet> {
  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_rebuild);
  }

  /// The sheet types into its own fields, mirrored with the screen's: the screen may
  /// rewrite its field while it builds, which must not rebuild this route mid-build.
  final _locals = <TextEditingController, TextEditingController>{};
  final _mirrors = <TextEditingController, VoidCallback>{};

  TextEditingController _local(TextEditingController source) =>
      _locals.putIfAbsent(source, () {
        final local = TextEditingController(text: source.text);
        void mirror() => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && local.text != source.text) {
            local.value = TextEditingValue(
              text: source.text,
              selection: TextSelection.collapsed(offset: source.text.length),
            );
          }
        });
        source.addListener(mirror);
        _mirrors[source] = mirror;
        return local;
      });

  @override
  void dispose() {
    widget.refresh.removeListener(_rebuild);
    for (final entry in _mirrors.entries) {
      entry.key.removeListener(entry.value);
    }
    for (final local in _locals.values) {
      local.dispose();
    }
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Widget _tile({
    required Key key,
    required String label,
    required Widget child,
    Color labelColor = _C.slate500,
    Color background = _C.slate50,
    Color border = _C.slate200,
    double borderWidth = 1,
    Widget? trailing,
  }) => Container(
    key: key,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border, width: borderWidth),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: labelColor,
                ),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 4), trailing],
          ],
        ),
        const SizedBox(height: 4),
        child,
      ],
    ),
  );

  Widget _field(
    Key key,
    TextEditingController controller,
    ValueChanged<String>? onChanged, {
    Color color = _C.indigo700,
    Color focus = _C.indigo500,
  }) => SizedBox(
    height: 40,
    child: TextField(
      key: key,
      controller: _local(controller),
      enabled: onChanged != null,
      textAlign: TextAlign.center,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
      decoration: InputDecoration(
        hintText: '0.00',
        isCollapsed: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _C.slate200),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: _C.slate200),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: focus, width: 1.5),
        ),
      ),
      onChanged: onChanged == null
          ? null
          : (value) {
              if (controller.text != value) controller.text = value;
              onChanged(value);
              _rebuild();
            },
    ),
  );

  Widget _value(String text, Color color) => Container(
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w900,
          color: color,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = widget.data();
    final editable = !data.locked;
    final payable = editable && !data.paymentLocked;
    final due = data.net.abs();
    final remaining = math.max(0.0, due - data.paid);
    final owing = remaining > .005;
    final change = due <= 0 ? 0.0 : math.max(0.0, data.paid - due);
    final discountTile = _tile(
      key: const Key('phone-tile-discount'),
      label: 'الخصم',
      trailing: widget.onDiscountType == null
          ? null
          : InkWell(
              key: const Key('phone-discount-type'),
              onTap: editable
                  ? () {
                      widget.onDiscountType!();
                      _rebuild();
                    }
                  : null,
              child: Text(
                data.discountPercent ? '%' : 'مبلغ',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: _C.indigo700,
                ),
              ),
            ),
      child: _field(
        const Key('phone-discount-input'),
        widget.discount,
        editable ? widget.onDiscount : null,
      ),
    );
    final deliveryTile = widget.delivery == null
        ? null
        : _tile(
            key: const Key('phone-tile-delivery'),
            label: 'التوصيل',
            child: _field(
              const Key('phone-delivery-input'),
              widget.delivery!,
              editable ? widget.onDelivery : null,
            ),
          );
    final paidTile = _tile(
      key: const Key('phone-tile-paid'),
      label: data.returnMode ? 'المصروف' : 'المدفوع',
      labelColor: _C.blue700,
      background: _C.blue50,
      border: _C.blue300,
      borderWidth: 2,
      child: _field(
        const Key('phone-paid-input'),
        widget.paid,
        payable ? widget.onPaid : null,
        color: _C.blue700,
        focus: _C.blue700,
      ),
    );
    final changeTile = _tile(
      key: const Key('phone-tile-change'),
      label: owing ? 'المتبقي' : 'الباقي',
      labelColor: owing ? _C.rose700 : _C.emerald700,
      background: _C.emerald50,
      border: _C.emerald200,
      child: KeyedSubtree(
        key: const Key('phone-change-value'),
        child: _value(
          phoneMoneyGrouped(owing ? remaining : change),
          owing ? _C.rose700 : _C.emerald700,
        ),
      ),
    );
    final subtotalTile = _tile(
      key: const Key('phone-tile-subtotal'),
      label: 'الإجمالي',
      child: _value(phoneMoneyGrouped(data.subtotal), _C.slate900),
    );
    final netTile = _tile(
      key: const Key('phone-tile-net'),
      label: data.net < 0 ? 'المسترد' : 'الصافي للدفع',
      labelColor: _C.amber700,
      background: _C.amber50,
      border: _C.amber200,
      child: KeyedSubtree(
        key: const Key('phone-net-value'),
        child: _value(phoneMoneyGrouped(due), _C.amber700),
      ),
    );
    final firstRow = [discountTile, ?deliveryTile, paidTile, changeTile];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          key: const Key('phone-payment-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 5,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: _C.slate300,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                const Icon(Icons.credit_card, size: 20, color: _C.blue700),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'تفاصيل الدفع',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: _C.slate900,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'إغلاق تفاصيل الدفع',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: _C.slate700),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (value, label, icon) in phonePaymentMethods)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: _methodButton(
                        value,
                        label,
                        icon,
                        selected: data.method == value,
                        enabled: payable,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, tile) in firstRow.indexed) ...[
                  if (index > 0) const SizedBox(width: 8),
                  Expanded(child: tile),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: subtotalTile),
                const SizedBox(width: 8),
                Expanded(child: netTile),
              ],
            ),
            ...widget.extras,
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 10,
                    child: Opacity(
                      opacity: data.hasLines ? 1 : .4,
                      child: Material(
                        color: _C.emerald50,
                        shape: RoundedRectangleBorder(
                          side: const BorderSide(color: _C.emerald200),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: InkWell(
                          key: const Key('phone-save-print'),
                          onTap: data.hasLines
                              ? () {
                                  Navigator.pop(context);
                                  widget.onSavePrint();
                                }
                              : null,
                          borderRadius: BorderRadius.circular(12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.print_outlined,
                                size: 20,
                                color: _C.emerald800,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                data.savedInvoice ? 'طباعة' : 'حفظ وطباعة',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: _C.emerald800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 16,
                    child: Material(
                      color: _C.blue700,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        key: const Key('phone-payment-apply'),
                        onTap: () => Navigator.pop(context),
                        borderRadius: BorderRadius.circular(12),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check, size: 20, color: Colors.white),
                            SizedBox(width: 8),
                            Text(
                              'تطبيق',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _methodButton(
    String value,
    String label,
    IconData icon, {
    required bool selected,
    required bool enabled,
  }) => Opacity(
    opacity: enabled ? 1 : .5,
    child: Material(
      color: selected ? _C.blue700 : Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: selected ? _C.blue700 : _C.slate300),
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        key: Key('phone-method-$value'),
        onTap: enabled
            ? () {
                widget.onMethod(value);
                _rebuild();
              }
            : null,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 56,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? Colors.white : _C.slate700,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: selected ? Colors.white : _C.slate700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
