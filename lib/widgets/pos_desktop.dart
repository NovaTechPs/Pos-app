part of 'pos_workspace.dart';

/// Colors, fonts and sizes of the web POS (Tailwind), so the Windows POS looks the same.
abstract final class _Web {
  static const slate50 = Color(0xFFF8FAFC);
  static const slate100 = Color(0xFFF1F5F9);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate300 = Color(0xFFCBD5E1);
  static const slate400 = Color(0xFF94A3B8);
  static const slate500 = Color(0xFF64748B);
  static const slate600 = Color(0xFF475569);
  static const slate700 = Color(0xFF334155);
  static const slate800 = Color(0xFF1E293B);
  static const slate900 = Color(0xFF0F172A);
  static const slate950 = Color(0xFF020617);
  static const blue50 = Color(0xFFEFF6FF);
  static const blue200 = Color(0xFFBFDBFE);
  static const blue500 = Color(0xFF3B82F6);
  static const blue600 = Color(0xFF2563EB);
  static const blue700 = Color(0xFF1D4ED8);
  static const indigo50 = Color(0xFFEEF2FF);
  static const indigo100 = Color(0xFFE0E7FF);
  static const indigo200 = Color(0xFFC7D2FE);
  static const indigo500 = Color(0xFF6366F1);
  static const indigo600 = Color(0xFF4F46E5);
  static const indigo700 = Color(0xFF4338CA);
  static const indigo800 = Color(0xFF3730A3);
  static const emerald50 = Color(0xFFECFDF5);
  static const emerald200 = Color(0xFFA7F3D0);
  static const emerald500 = Color(0xFF10B981);
  static const emerald600 = Color(0xFF059669);
  static const emerald700 = Color(0xFF047857);
  static const emerald800 = Color(0xFF065F46);
  static const green50 = Color(0xFFF0FDF4);
  static const green200 = Color(0xFFBBF7D0);
  static const green600 = Color(0xFF16A34A);
  static const green700 = Color(0xFF15803D);
  static const red50 = Color(0xFFFEF2F2);
  static const red200 = Color(0xFFFECACA);
  static const red600 = Color(0xFFDC2626);
  static const red700 = Color(0xFFB91C1C);
  static const rose50 = Color(0xFFFFF1F2);
  static const rose100 = Color(0xFFFFE4E6);
  static const rose200 = Color(0xFFFECDD3);
  static const rose500 = Color(0xFFF43F5E);
  static const rose600 = Color(0xFFE11D48);
  static const rose700 = Color(0xFFBE123C);
  static const amber50 = Color(0xFFFFFBEB);
  static const amber200 = Color(0xFFFDE68A);
  static const amber300 = Color(0xFFFCD34D);
  static const amber800 = Color(0xFF92400E);
  static const amber700 = Color(0xFFB45309);
  static const violet50 = Color(0xFFF5F3FF);
  static const violet200 = Color(0xFFDDD6FE);
  static const violet600 = Color(0xFF7C3AED);
  static const violet700 = Color(0xFF6D28D9);
  static const fuchsia600 = Color(0xFFC026D3);
  static const sky50 = Color(0xFFF0F9FF);
  static const sky200 = Color(0xFFBAE6FD);
  static const sky600 = Color(0xFF0284C7);
  static const sky700 = Color(0xFF0369A1);

  /// The web POS sets Tahoma on its controls and the browser's monospace (Consolas) on numbers.
  static const font = 'Tahoma';
  static const mono = 'Consolas';

  static TextStyle text(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color color = slate800,
    bool mono = false,
  }) => TextStyle(
    fontFamily: mono ? _Web.mono : font,
    // The toolbar glyphs (🎁 🔒 📦 💵 …) come from the Windows emoji font, as in the browser.
    fontFamilyFallback: const ['Segoe UI Emoji'],
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: 1.25,
  );

  static const weekdays = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  /// «الثلاثاء، 2026-11-24», as the web POS shows the date.
  static String date(DateTime day) =>
      '${weekdays[day.weekday - 1]}، ${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  static InputDecoration field({
    String? hint,
    Color fill = Colors.white,
    Color border = slate200,
    double borderWidth = .8,
    double radius = 12,
    Color hintColor = slate400,
    double hintSize = 14,
    EdgeInsets padding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: 9,
    ),
  }) {
    OutlineInputBorder outline(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: color, width: width),
    );
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: fill,
      hintText: hint,
      hintStyle: text(hintSize, color: hintColor),
      contentPadding: padding,
      border: outline(border, borderWidth),
      enabledBorder: outline(border, borderWidth),
      disabledBorder: outline(border, borderWidth),
      focusedBorder: outline(blue500, 1.6),
    );
  }

  /// hsl(hue 72% 96%) and friends, from the web «لون لكل صنف» invoice lines.
  static Color hsl(double hue, double saturation, double lightness) =>
      HSLColor.fromAHSL(1, hue % 360, saturation, lightness).toColor();
}

extension _ReferenceDesktop on _PosWorkspaceState {
  static const _blue = _Web.blue600;
  static const _line = _Web.slate200;
  static const _slate = _Web.slate900;

  /// A web payment-method button: indigo with a soft shadow when picked, white otherwise.
  Widget _methodButton(String value, String label, {required bool selected}) {
    final enabled = widget.viewingInvoiceNumber == null;
    return Opacity(
      opacity: enabled ? 1 : .5,
      child: Container(
        key: Key('pos-method-$value'),
        height: 38,
        decoration: BoxDecoration(
          color: selected ? _Web.indigo600 : Colors.white,
          border: Border.all(
            color: selected ? _Web.indigo600 : _Web.slate200,
            width: .8,
          ),
          borderRadius: BorderRadius.circular(12),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: enabled ? () => widget.onPayment(value) : null,
            borderRadius: BorderRadius.circular(12),
            hoverColor: selected ? null : _Web.indigo50,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _Web.text(
                  11.2,
                  weight: FontWeight.w900,
                  color: selected ? Colors.white : _Web.slate700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One web toolbar button: an optional glyph, the label and an optional key badge.
  Widget _webButton(
    String label, {
    required VoidCallback? onTap,
    String? icon,
    Widget? iconWidget,
    String? trailing,
    String? shortcut,
    String? sub,
    Color background = _Web.blue600,
    Color foreground = Colors.white,
    Color? border,
    Color? kbdColor,
    Color? kbdTextColor,
    Color? subColor,
    double height = 42,
    double fontSize = 12,
    Color? disabledBackground,
    Color? disabledForeground,
    bool twoLines = false,
    int? flex,
  }) {
    final enabled = onTap != null;
    final fill = enabled ? background : (disabledBackground ?? background);
    final ink = enabled ? foreground : (disabledForeground ?? foreground);
    final kbd = shortcut == null
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color:
                  kbdColor ??
                  (ink == Colors.white
                      ? Colors.black.withValues(alpha: .22)
                      : _Web.slate800.withValues(alpha: enabled ? 1 : .35)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              shortcut,
              style: _Web.text(
                twoLines ? 8 : 9,
                weight: FontWeight.w900,
                color: kbdTextColor ?? Colors.white,
                mono: true,
              ),
            ),
          );
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (iconWidget != null) ...[iconWidget, const SizedBox(width: 6)],
        if (icon != null) ...[
          Text(icon, style: _Web.text(fontSize + 1, color: ink)),
          const SizedBox(width: 6),
        ],
        Text(
          label,
          style: _Web.text(fontSize, weight: FontWeight.w900, color: ink),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 6),
          Text(trailing, style: _Web.text(fontSize + 1, color: ink)),
        ],
        if (!twoLines && kbd != null) ...[const SizedBox(width: 8), kbd],
      ],
    );
    final content = twoLines || sub != null
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              title,
              const SizedBox(height: 4),
              if (sub != null)
                Text(
                  sub,
                  style: _Web.text(
                    8,
                    weight: FontWeight.w700,
                    color: subColor ?? ink.withValues(alpha: .8),
                  ),
                )
              else
                ?kbd,
            ],
          )
        : title;
    final button = Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: border == null
            ? BorderSide.none
            : BorderSide(color: border, width: .8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: content),
            ),
          ),
        ),
      ),
    );
    final keyed = KeyedSubtree(
      key: ValueKey('pos-tool-$label'),
      child: enabled || disabledBackground != null
          ? button
          : Opacity(opacity: .45, child: button),
    );
    // The first toolbar row shares its width in the web proportions, so it always fits.
    return flex == null ? keyed : Expanded(flex: flex, child: keyed);
  }

  Widget _webPill(
    String label, {
    Key? key,
    String? icon,
    bool dot = false,
    Color background = _Web.slate50,
    Color border = _Web.slate200,
    Color foreground = _Web.slate600,
    FontWeight weight = FontWeight.w700,
  }) => Container(
    key: key,
    height: 29,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border, width: .8),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: foreground == _Web.emerald700
                  ? _Web.emerald500
                  : _Web.rose500,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
        ],
        if (icon != null) ...[
          Text(icon, style: _Web.text(10, color: foreground)),
          const SizedBox(width: 5),
        ],
        Text(
          label,
          style: _Web.text(10, weight: weight, color: foreground),
        ),
      ],
    ),
  );

  void _searchInvoice() {
    final query = _invoiceSearch.text.trim();
    if (query.isNotEmpty && widget.onInvoiceSearch != null) {
      widget.onInvoiceSearch!(query);
      _invoiceSearch.clear();
    } else {
      (widget.actions['بحث فاتورة'] ?? widget.actions['سجل الفواتير'])?.call();
    }
  }

  Widget _matchedToolbar(bool ready) {
    const gap = SizedBox(width: 8);
    final viewing = widget.viewingInvoiceNumber != null;
    final shiftOpen = widget.shiftId != null;
    final hasLines = widget.cart.isNotEmpty;
    final today = DateTime.now();
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line, width: .8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 42,
            child: Row(
              children: [
                Expanded(
                  flex: 242,
                  child: SizedBox(
                    height: 36,
                    child: TextField(
                      key: const Key('pos-invoice-search'),
                      controller: _invoiceSearch,
                      style: _Web.text(14, color: _Web.slate700),
                      decoration: _Web.field(
                        hint: 'ابحث برقم الفاتورة أو ID...',
                        fill: _Web.slate50,
                      ),
                      onSubmitted: (_) => _searchInvoice(),
                    ),
                  ),
                ),
                gap,
                _webButton(
                  'بحث',
                  onTap: _searchInvoice,
                  trailing: '⌕',
                  background: _Web.indigo600,
                  flex: 72,
                ),
                gap,
                _webButton(
                  'السابقة',
                  flex: 81,
                  onTap: widget.actions['الفاتورة السابقة'],
                  icon: '←',
                  fontSize: 11,
                  background: Colors.white,
                  foreground: _Web.slate700,
                  border: _line,
                ),
                gap,
                _webButton(
                  'التالية',
                  flex: 71,
                  // As on the web, «التالية» waits for a saved invoice to step from.
                  onTap: widget.viewingInvoiceNumber == null
                      ? null
                      : widget.actions['الفاتورة التالية'],
                  trailing: '→',
                  fontSize: 11,
                  background: Colors.white,
                  foreground: _Web.slate700,
                  border: _line,
                ),
                gap,
                _webButton(
                  'إضافة هدية',
                  flex: 116,
                  onTap:
                      widget.viewingInvoiceNumber != null || widget.returnMode
                      ? null
                      : widget.actions['إضافة هدية'],
                  iconWidget: const Icon(
                    Icons.card_giftcard,
                    size: 16,
                    color: Colors.white,
                  ),
                  background: _Web.fuchsia600,
                ),
                gap,
                _webButton(
                  'حذف الفاتورة',
                  flex: 105,
                  // As on the web: only a saved invoice on screen can be deleted, and the
                  // hint under the label shows only while there is none.
                  onTap: widget.viewingInvoiceNumber == null
                      ? null
                      : widget.actions['حذف الفاتورة'],
                  sub: widget.viewingInvoiceNumber == null
                      ? 'اختر فاتورة محفوظة'
                      : null,
                  background: _Web.red600,
                ),
                gap,
                _webButton(
                  'فاتورة جديدة',
                  flex: 130,
                  onTap: widget.actions['فاتورة جديدة'] ?? widget.onClear,
                  iconWidget: Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .2),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '+',
                      style: _Web.text(
                        16,
                        weight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  background: _Web.emerald600,
                ),
                if (shiftOpen && widget.actions['تسجيل مصروف'] != null) ...[
                  gap,
                  _webButton(
                    'مصروف من الصندوق',
                    flex: 169,
                    onTap: widget.actions['تسجيل مصروف'],
                    iconWidget: const Icon(
                      Icons.remove_circle_outline,
                      size: 16,
                      color: Colors.white,
                    ),
                    background: _Web.rose600,
                  ),
                ],
                gap,
                _webButton(
                  shiftOpen ? 'إغلاق الشيفت' : 'فتح الشيفت',
                  flex: 138,
                  onTap:
                      widget.actions[shiftOpen ? 'إغلاق الوردية' : 'فتح وردية'],
                  icon: shiftOpen ? '🔒' : '🔓',
                  background: shiftOpen ? _slate : _Web.emerald600,
                ),
                gap,
                ValueListenableBuilder<bool>(
                  valueListenable: ApiClient.offline,
                  builder: (_, offline, _) => _webButton(
                    offline ? 'أوفلاين / Offline' : 'أونلاين / Online',
                    flex: 119,
                    onTap: widget.actions['المزامنة'] ?? () {},
                    iconWidget: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: offline
                            ? const Color(0xFFF59E0B)
                            : _Web.emerald500,
                        shape: BoxShape.circle,
                      ),
                    ),
                    background: offline ? _Web.amber50 : _Web.emerald50,
                    foreground: offline ? _Web.amber800 : _Web.emerald800,
                    border: offline ? _Web.amber300 : _Web.emerald200,
                  ),
                ),
                gap,
                _webButton(
                  widget.returnMode ? 'وضع المرتجع مفعل' : 'مرتجع',
                  flex: widget.returnMode ? 140 : 88,
                  onTap:
                      widget.actions['مرتجع'] ??
                      widget.actions['مرتجعات المبيعات'],
                  icon: '↩',
                  background: widget.returnMode ? _Web.rose600 : Colors.white,
                  foreground: widget.returnMode ? Colors.white : _Web.slate700,
                  border: widget.returnMode ? _Web.rose500 : _line,
                ),
                gap,
                _webButton(
                  'التكلفة',
                  flex: 94,
                  onTap: hasLines ? widget.actions['التكلفة'] : null,
                  icon: '◇',
                  background: _Web.indigo50,
                  foreground: _Web.indigo700,
                  border: _Web.indigo200,
                ),
                gap,
                _webButton(
                  'تعليق',
                  flex: 117,
                  onTap: ready && widget.viewingInvoiceNumber == null
                      ? widget.onHold
                      : null,
                  iconWidget: const Icon(Icons.pause, size: 16, color: _slate),
                  shortcut: 'F2',
                  kbdColor: _Web.amber700,
                  background: _Web.amber300,
                  foreground: _slate,
                  border: _Web.amber300,
                ),
                gap,
                _webButton(
                  'معلقة',
                  flex: 96,
                  onTap: widget.onHeld,
                  shortcut: 'F1',
                  kbdColor: _Web.slate950,
                  background: _Web.slate800,
                ),
                gap,
                _webButton(
                  'الأصناف',
                  flex: 138,
                  onTap: widget.onProducts ?? () => widget.onCategory(null),
                  iconWidget: const Icon(
                    Icons.inventory_2_outlined,
                    size: 16,
                    color: Colors.white,
                  ),
                  shortcut: 'F10',
                  kbdColor: _Web.indigo800,
                  background: _Web.indigo600,
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          SizedBox(
            height: 45,
            child: Row(
              children: [
                // Pills, notes and more: shrink together when the window is narrow.
                Flexible(
                  flex: 590,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.viewingInvoiceNumber != null)
                          // As on the web: a saved invoice is read-only until «تعديل» (F3).
                          _webPill(
                            'عرض فاتورة محفوظة — للقراءة فقط',
                            key: const Key('pos-viewing-pill'),
                            dot: true,
                            background: _Web.amber50,
                            border: _Web.amber200,
                            foreground: _Web.amber700,
                            weight: FontWeight.w900,
                          )
                        else
                          _webPill(
                            widget.editingInvoiceId != null
                                ? 'تعديل فاتورة #${widget.editingInvoiceId}'
                                : hasLines
                                ? 'فاتورة قيد الإدخال'
                                : 'فاتورة جديدة جاهزة',
                            dot: true,
                            background: _Web.emerald50,
                            border: _Web.emerald200,
                            foreground: _Web.emerald700,
                            weight: FontWeight.w900,
                          ),
                        if (widget.returnMode) ...[
                          gap,
                          _webPill(
                            'مرتجع نقدي — أضف الأصناف ثم احفظ لصرف المبلغ',
                            icon: '↩',
                            background: _Web.rose50,
                            border: _Web.rose200,
                            foreground: _Web.rose700,
                            weight: FontWeight.w900,
                          ),
                        ],
                        gap,
                        _webPill(_Web.date(today), icon: '📅'),
                        gap,
                        _webPill(widget.cashier, icon: '👤'),
                        gap,
                        shiftOpen
                            ? _webPill(
                                'شيفت #${widget.shiftId} مفتوح',
                                dot: true,
                                background: _Web.emerald50,
                                border: _Web.emerald200,
                                foreground: _Web.emerald700,
                                weight: FontWeight.w900,
                              )
                            : _webPill(
                                'لا يوجد شيفت مفتوح',
                                dot: true,
                                background: _Web.rose50,
                                border: _Web.rose200,
                                foreground: _Web.rose700,
                                weight: FontWeight.w900,
                              ),
                        gap,
                        _webButton(
                          'ملاحظات',
                          onTap: widget.actions['ملاحظات'],
                          icon: '📝',
                          height: 34,
                          background: Colors.white,
                          foreground: _Web.slate700,
                          border: _line,
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'أدوات إضافية',
                          onSelected: (label) => widget.actions[label]?.call(),
                          itemBuilder: (_) => [
                            for (final label in [
                              'خصم نسبة',
                              'تعديل الصافي',
                              'سجل الفواتير',
                              'سند قبض',
                              'كشف حساب العميل',
                              'إضافة عميل',
                              'إعادة طباعة آخر فاتورة',
                            ])
                              if (widget.actions[label] != null)
                                PopupMenuItem(
                                  value: label,
                                  child: Text(label, style: _Web.text(12)),
                                ),
                          ],
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6),
                            child: Icon(
                              Icons.more_horiz,
                              size: 18,
                              color: _Web.slate500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // As the web's invoice buttons: drawn icons, a coloured hint under each label,
                // and a saved invoice's «حفظ وطباعة» turned into «طباعة».
                for (final button in [
                  _webButton(
                    viewing ? 'تعديل' : 'حفظ',
                    onTap: ready ? widget.actions['حفظ'] : null,
                    shortcut: 'F3',
                    kbdColor: _Web.slate700,
                    height: 45,
                    fontSize: 11.2,
                    twoLines: true,
                    background: _slate,
                    disabledBackground: _line,
                    disabledForeground: _Web.slate400,
                  ),
                  _webButton(
                    viewing ? 'طباعة' : 'حفظ وطباعة',
                    onTap: ready ? widget.actions['حفظ وطباعة'] : null,
                    shortcut: viewing ? null : 'F6',
                    kbdColor: Colors.black.withValues(alpha: .2),
                    sub: viewing ? 'الفاتورة محفوظة' : null,
                    subColor: Colors.white.withValues(alpha: .8),
                    height: 45,
                    fontSize: 11.2,
                    twoLines: true,
                    background: widget.returnMode
                        ? _Web.rose600
                        : _Web.emerald600,
                    disabledBackground: _line,
                    disabledForeground: _Web.slate400,
                  ),
                  _webButton(
                    'فاتورة جديدة',
                    onTap: hasLines || widget.editingInvoiceId != null
                        ? (widget.actions['فاتورة جديدة'] ?? widget.onClear)
                        : null,
                    shortcut: 'F4',
                    kbdColor: _Web.slate200,
                    kbdTextColor: _Web.slate600,
                    height: 45,
                    fontSize: 11.2,
                    twoLines: true,
                    background: _Web.slate50,
                    foreground: _Web.slate600,
                    border: _line,
                  ),
                  _webButton(
                    'PDF',
                    onTap: widget.actions['PDF'],
                    iconWidget: const Icon(
                      Icons.file_download_outlined,
                      size: 16,
                      color: _Web.red700,
                    ),
                    sub: 'فاتورة',
                    subColor: _Web.red600,
                    height: 45,
                    fontSize: 11.2,
                    background: _Web.red50,
                    foreground: _Web.red700,
                    border: _Web.red200,
                  ),
                  _webButton(
                    'نسخ',
                    onTap: hasLines ? widget.actions['نسخ'] : null,
                    iconWidget: const Icon(
                      Icons.file_copy_outlined,
                      size: 16,
                      color: _Web.violet700,
                    ),
                    sub: 'فاتورة جديدة',
                    subColor: _Web.violet600,
                    height: 45,
                    fontSize: 11.2,
                    background: _Web.violet50,
                    foreground: _Web.violet700,
                    border: _Web.violet200,
                  ),
                  // Not on the web: the invoice saved as a customer order («الطلبيات»).
                  _webButton(
                    'عرض سعر',
                    onTap:
                        hasLines && !viewing && widget.editingInvoiceId == null
                        ? widget.actions['حفظ كعرض سعر']
                        : null,
                    iconWidget: const Icon(
                      Icons.request_quote_outlined,
                      size: 16,
                      color: _Web.sky700,
                    ),
                    sub: 'حفظ كطلبية',
                    subColor: _Web.sky600,
                    height: 45,
                    fontSize: 11.2,
                    background: _Web.sky50,
                    foreground: _Web.sky700,
                    border: _Web.sky200,
                  ),
                  _webButton(
                    'واتساب',
                    onTap: widget.actions['واتساب'],
                    iconWidget: const Icon(
                      Icons.forum_outlined,
                      size: 16,
                      color: _Web.green700,
                    ),
                    sub: 'حفظ وإرسال',
                    subColor: _Web.green600,
                    height: 45,
                    fontSize: 11.2,
                    background: _Web.green50,
                    foreground: _Web.green700,
                    border: _Web.green200,
                  ),
                ]) ...[gap, Expanded(flex: 218, child: button)],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One web footer box: label row on top, then the value or its field.
  Widget _webAmount(
    String label, {
    required Widget child,
    Color labelColor = _Web.slate500,
    Color background = _Web.slate50,
    Color border = _line,
    Widget? trailing,
  }) => Expanded(
    child: Container(
      margin: const EdgeInsetsDirectional.only(start: 8),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border, width: .8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _Web.text(
                    9,
                    weight: FontWeight.w900,
                    color: labelColor,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    ),
  );

  Widget _webValue(String value, Color color, {double height = 40}) =>
      Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          value,
          style: _Web.text(
            16,
            weight: FontWeight.w900,
            color: color,
            mono: true,
          ),
        ),
      );

  /// The web's picked-customer button: indigo, the name over the phone, or «بدون رقم هاتف».
  Widget _pickedCustomer(String name) {
    final customer = widget.customers
        .whereType<Map>()
        .where((party) => SaleData.id(party['id']) == widget.customerId)
        .firstOrNull;
    final phone = '${customer?['phone'] ?? ''}'.trim();
    return Container(
      key: const Key('pos-customer-pick'),
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: _Web.indigo50,
        border: Border.all(color: _Web.indigo200, width: .8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _Web.text(
              11.5,
              weight: FontWeight.w900,
              color: _Web.indigo800,
            ),
          ),
          Text(
            phone.isEmpty ? 'بدون رقم هاتف' : phone,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textDirection: phone.isEmpty ? null : TextDirection.ltr,
            style: _Web.text(
              10,
              weight: FontWeight.w700,
              color: phone.isEmpty ? _Web.rose500 : _Web.indigo500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _referencePayment() {
    final viewing = widget.viewingInvoiceNumber != null;
    // As on the web: what is still due (even before anything is typed), else the change.
    final due = widget.total.abs();
    final paid = SaleData.number(_paid.text) ?? 0;
    final remaining = math.max(0.0, due - paid);
    final owing = remaining > .005;
    final change = due <= 0 ? 0.0 : math.max(0.0, paid - due);
    return Container(
      key: const Key('pos-payment-footer'),
      // As on the web, the recipient name sits beside the customer button, so the row stays short
      // and the invoice lines above get the room.
      height: 118,
      padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line, width: .8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 575,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _Web.slate50,
                border: Border.all(color: _line, width: .8),
                borderRadius: BorderRadius.circular(12),
              ),
              // As on the web: «الزبون» with «إزالة الزبون» beside it once one is picked, then the
              // customer button (name and phone, or «👤 إضافة زبون للفاتورة») beside the recipient
              // name; all locked while a saved invoice is only viewed.
              child: IgnorePointer(
                ignoring: viewing,
                child: Opacity(
                  opacity: viewing ? .6 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 20,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'الزبون',
                                style: _Web.text(
                                  10,
                                  weight: FontWeight.w900,
                                  color: _Web.slate800,
                                ),
                              ),
                            ),
                            // As the web's «كشف حساب الزبون» link: the picked customer's statement.
                            if (widget.customerId != null &&
                                widget.actions['كشف حساب العميل'] != null) ...[
                              InkWell(
                                key: const Key('pos-customer-statement'),
                                onTap: widget.actions['كشف حساب العميل'],
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  child: Text(
                                    'كشف حساب الزبون',
                                    style: _Web.text(
                                      10,
                                      weight: FontWeight.w700,
                                      color: _Web.indigo700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            // A customer picked by mistake: back to a cash sale with no customer.
                            if (widget.customerId != null)
                              Tooltip(
                                message: 'إزالة الزبون وجعل الفاتورة نقدية',
                                child: Material(
                                  color: _Web.rose50,
                                  shape: RoundedRectangleBorder(
                                    side: const BorderSide(color: _Web.rose200),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: InkWell(
                                    key: const Key('pos-customer-clear'),
                                    onTap: () => widget.onCustomer(null),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 1,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.close,
                                            size: 12,
                                            color: _Web.rose700,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'إزالة الزبون',
                                            style: _Web.text(
                                              10,
                                              weight: FontWeight.w900,
                                              color: _Web.rose700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: CustomerPicker(
                              customers: widget.customers,
                              value: widget.customerId,
                              placeholder: 'إضافة زبون للفاتورة',
                              onRefresh: widget.onRefreshCustomers,
                              onChanged: widget.onCustomer,
                              webDialog: true,
                              appearance: (name, chosen) => chosen
                                  ? _pickedCustomer(name)
                                  : Container(
                                      key: const Key('pos-customer-pick'),
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        border: Border.all(
                                          color: _Web.indigo200,
                                          width: .8,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '👤 إضافة زبون للفاتورة',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _Web.text(
                                          12,
                                          weight: FontWeight.w900,
                                          color: _Web.indigo700,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          // The web hides the recipient name on a delivery sale: the delivery
                          // window names the recipient instead.
                          if (widget.onRecipientName != null &&
                              widget.deliveryFee <= 0) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: SizedBox(
                                height: 40,
                                child: Tooltip(
                                  message: 'اسم المستلم على الفاتورة',
                                  child: TextField(
                                    key: const Key('pos-recipient-name'),
                                    controller: _recipient,
                                    maxLength: 191,
                                    style: _Web.text(
                                      12,
                                      weight: FontWeight.w700,
                                      color: _Web.slate900,
                                    ),
                                    decoration:
                                        _Web.field(
                                          hint: widget.customerId == null
                                              ? 'المستلم: زبون عام'
                                              : 'المستلم: اسم الزبون المحدد',
                                          hintSize: 12,
                                          radius: 8,
                                          border: _Web.slate200,
                                        ).copyWith(
                                          counterText: '',
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            borderSide: const BorderSide(
                                              color: _Web.indigo500,
                                              width: 1.2,
                                            ),
                                          ),
                                        ),
                                    onChanged: widget.onRecipientName,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      // As on the web, the delivery window's note shows with the customer.
                      if (widget.deliveryNote.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Tooltip(
                          message: widget.deliveryNote.trim(),
                          child: Text(
                            'ملاحظة التوصيل: ${widget.deliveryNote.trim()}',
                            key: const Key('pos-customer-delivery-note'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _Web.text(10, color: _Web.slate700),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 429,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _Web.slate50,
                border: Border.all(color: _line, width: .8),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'طريقة الدفع',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _Web.text(
                                10,
                                weight: FontWeight.w900,
                                color: _Web.slate800,
                              ),
                            ),
                            Text(
                              widget.returnMode
                                  ? 'طريقة صرف المرتجع'
                                  : 'اختر طريقة الدفع',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _Web.text(
                                9,
                                weight: FontWeight.w700,
                                color: _Web.slate500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: widget.returnMode
                              ? _Web.rose50
                              : _Web.emerald50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          widget.returnMode ? 'مرتجع' : 'بيع',
                          style: _Web.text(
                            9,
                            weight: FontWeight.w900,
                            color: widget.returnMode
                                ? _Web.rose700
                                : _Web.emerald700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  // As the web's desktop: four buttons in a row with no icons, the picked one
                  // filled indigo, locked while a saved invoice is only viewed.
                  Row(
                    children: [
                      for (final method in const [
                        ('cash', 'نقدي'),
                        ('card', 'بطاقة'),
                        ('bank_transfer', 'تحويل'),
                        ('cheque', 'شيك'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(end: 4),
                            child: _methodButton(
                              method.$1,
                              method.$2,
                              selected: widget.paymentMethod == method.$1,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 876,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _webAmount(
                  'الإجمالي',
                  child: KeyedSubtree(
                    key: const Key('pos-subtotal-value'),
                    child: _webValue(_moneyGrouped(widget.subtotal), _slate),
                  ),
                ),
                // As on the web: «مبلغ», or «%» while a percentage is in force (pressing it goes
                // back to an amount); typed, kept within the items, locked while only viewing.
                _webAmount(
                  'الخصم',
                  trailing: InkWell(
                    key: const Key('pos-discount-type'),
                    onTap:
                        widget.viewingInvoiceNumber == null &&
                            widget.discountPercent != null
                        ? widget.onDiscountFixed
                        : null,
                    child: Text(
                      widget.discountPercent != null ? '%' : 'مبلغ',
                      style: _Web.text(
                        10,
                        weight: FontWeight.w900,
                        color: _Web.indigo600,
                      ),
                    ),
                  ),
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      key: const Key('pos-discount-input'),
                      controller: _deskDiscount,
                      focusNode: _deskDiscountFocus,
                      enabled: widget.viewingInvoiceNumber == null,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: _Web.text(
                        16,
                        weight: FontWeight.w900,
                        color: _Web.indigo700,
                        mono: true,
                      ),
                      decoration:
                          _Web.field(
                            hint: '0.00',
                            hintSize: 16,
                            radius: 8,
                            border: _discountError == null
                                ? _Web.slate200
                                : _Web.rose500,
                          ).copyWith(
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: _Web.indigo500,
                                width: 1.2,
                              ),
                            ),
                          ),
                      onChanged: _typedDeskDiscount,
                    ),
                  ),
                ),
                _webAmount(
                  'التوصيل',
                  child: widget.onDeliveryFee == null
                      ? InkWell(
                          onTap: widget.actions['التوصيل'],
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(color: _line, width: .8),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              widget.deliveryFee == 0
                                  ? '0'
                                  : _money(widget.deliveryFee),
                              style: _Web.text(
                                14,
                                weight: FontWeight.w900,
                                color: _Web.blue700,
                              ),
                            ),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: widget.deliveryFee > 0 ? 30 : 36,
                              child: TextField(
                                key: const Key('pos-delivery-input'),
                                controller: _delivery,
                                textAlign: TextAlign.center,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: _Web.text(
                                  16,
                                  weight: FontWeight.w900,
                                  color: _Web.indigo700,
                                  mono: true,
                                ),
                                decoration: _Web.field(
                                  hint: '0.00',
                                  hintSize: 16,
                                  radius: 8,
                                  border: _Web.slate200,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                ),
                                onChanged: (value) {
                                  final amount = value.trim().isEmpty
                                      ? 0.0
                                      : SaleData.number(value);
                                  if (amount != null && amount >= 0) {
                                    widget.onDeliveryFee!(amount);
                                  }
                                },
                              ),
                            ),
                            // As on the web: once there is a fee, «بيانات التوصيل» opens the
                            // recipient and delivery company window.
                            if (widget.deliveryFee > 0) ...[
                              const SizedBox(height: 3),
                              Material(
                                color: _Web.indigo50,
                                shape: RoundedRectangleBorder(
                                  side: const BorderSide(color: _Web.indigo200),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: InkWell(
                                  key: const Key('pos-delivery-details'),
                                  onTap: widget.actions['بيانات التوصيل'],
                                  borderRadius: BorderRadius.circular(6),
                                  child: SizedBox(
                                    height: 19,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '🚚 بيانات التوصيل',
                                        style: _Web.text(
                                          10,
                                          weight: FontWeight.w900,
                                          color: _Web.indigo700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
                _webAmount(
                  widget.total < 0 ? 'المسترد' : 'الصافي للدفع',
                  labelColor: _Web.amber700,
                  background: _Web.amber50,
                  border: _Web.amber200,
                  // As on the web, the net is typed here and the discount follows.
                  child: widget.onFinalTotal == null
                      ? _webValue(
                          _money(widget.total),
                          _Web.amber700,
                          height: 52,
                        )
                      : Container(
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: TextField(
                            key: const Key('pos-net-input'),
                            controller: _net,
                            focusNode: _netFocus,
                            enabled: widget.cart.isNotEmpty,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: _Web.text(
                              16,
                              weight: FontWeight.w900,
                              color: _Web.amber700,
                              mono: true,
                            ),
                            decoration: InputDecoration(
                              hintText: '0.00',
                              hintStyle: _Web.text(
                                16,
                                weight: FontWeight.w900,
                                color: _Web.slate400,
                                mono: true,
                              ),
                              isCollapsed: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            onChanged: _typedNet,
                          ),
                        ),
                ),
                // As on the web: indigo, «المصروف» for a return, the hint «0.00», and locked
                // while a saved invoice is only viewed.
                _webAmount(
                  widget.returnMode ? 'المصروف' : 'المدفوع',
                  labelColor: _Web.indigo700,
                  background: _Web.indigo50,
                  border: _Web.indigo200,
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      key: const Key('pos-paid-input'),
                      controller: _paid,
                      enabled: widget.viewingInvoiceNumber == null,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: _Web.text(
                        16,
                        weight: FontWeight.w900,
                        color: _Web.indigo800,
                        mono: true,
                      ),
                      decoration:
                          _Web.field(
                            hint: '0.00',
                            hintSize: 16,
                            radius: 8,
                            border: _Web.indigo200,
                            borderWidth: 2,
                          ).copyWith(
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: _Web.indigo500,
                                width: 2,
                              ),
                            ),
                          ),
                      onChanged: (_) {
                        _refreshDesktop(() {});
                        _notifyTender();
                      },
                    ),
                  ),
                ),
                // The tile stays green as on the web; only the words turn red while money is due.
                _webAmount(
                  owing ? 'المتبقي' : 'الباقي',
                  labelColor: owing ? _Web.rose700 : _Web.emerald700,
                  background: _Web.emerald50,
                  border: _Web.emerald200,
                  child: KeyedSubtree(
                    key: const Key('pos-change-value'),
                    child: _webValue(
                      _moneyGrouped(owing ? remaining : change),
                      owing ? _Web.rose700 : _Web.emerald700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _webChip(String label, bool selected, VoidCallback onTap) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 6),
    child: Material(
      color: selected ? _blue : _Web.slate50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: selected ? _Web.blue500 : _line, width: .8),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 33,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          child: Text(
            label,
            style: _Web.text(
              10,
              weight: FontWeight.w900,
              color: selected ? Colors.white : _Web.slate700,
            ),
          ),
        ),
      ),
    ),
  );

  /// Web: Esc clears the price, Enter runs the product search.
  KeyEventResult _priceFilterKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && _priceFilter.text.isNotEmpty) {
      _clearPriceFilter();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _submitCatalogSearch();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _clearPriceFilter() {
    _priceFilter.clear();
    _onPriceFilter('');
  }

  Widget _referenceCatalog() {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line, width: .8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: _Web.slate50,
              border: Border(bottom: BorderSide(color: _line, width: .8)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Web: the search and the ↻ refresh share one row.
                Row(
                  children: [
                    Expanded(
                      child: Focus(
                        // Web: ↓ first result · Enter add/submit · Esc clear.
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent) {
                            return KeyEventResult.ignored;
                          }
                          final key = event.logicalKey;
                          if (key == LogicalKeyboardKey.arrowDown) {
                            if (_deskProducts.isNotEmpty) {
                              _productsKeyboard.currentState?.selectFirst();
                            }
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.enter ||
                              key == LogicalKeyboardKey.numpadEnter) {
                            _submitCatalogSearch();
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.escape &&
                              _catalogSearch.text.isNotEmpty) {
                            _clearCatalogSearch();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: SizedBox(
                          height: 34,
                          child: Semantics(
                            // Web keeps the search tips for screen readers only.
                            hint: 'الكلمات بأي ترتيب · يدعم اختلافات الألف والياء والتشكيل · F2 بحث · ↓ اختيار · Enter إضافة · Esc مسح',
                            child: TextField(
                              key: const Key('pos-catalog-search'),
                              controller: _catalogSearch,
                              focusNode: widget.catalogFocus,
                              onChanged: _onCatalogSearch,
                              style: _Web.text(12),
                              decoration: _Web.field(
                                hint:
                                    'اسم الصنف، أي كلمات منه، رقمه أو باركوده…',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'تحديث قائمة الأصناف',
                      child: _webButton(
                        '↻',
                        onTap: widget.actions['تحديث الأصناف'],
                        height: 34,
                        fontSize: 14,
                        background: Colors.white,
                        foreground: _Web.slate600,
                        border: _line,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 34,
                        child: Focus(
                          onKeyEvent: _priceFilterKey,
                          child: Semantics(
                            hint: 'يطابق سعر البيع في الفرع الحالي، ويمكن دمجه مع بحث الصنف.',
                            child: TextField(
                              key: const Key('pos-price-filter'),
                              controller: _priceFilter,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              textDirection: TextDirection.ltr,
                              onChanged: _onPriceFilter,
                              style: _Web.text(12),
                              decoration: _Web.field(
                                hint: 'سعر البيع — اختياري',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_priceFilter.text.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _webButton(
                        'مسح السعر',
                        onTap: _clearPriceFilter,
                        height: 34,
                        fontSize: 11,
                        background: Colors.white,
                        foreground: _Web.slate600,
                        border: _line,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          _referenceFilters(),
          Expanded(child: _referenceProductTable()),
        ],
      ),
    );
  }

  /// Web: «الكل», one chip per category, and «عروض» when a product has an offer.
  Widget _referenceFilters() {
    final hasOffers = widget.products.any(_PosWorkspaceState._hasOffer);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: _line, width: .8)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _webChip(
              'الكل',
              !_offersOnly && widget.selectedCategoryId == null,
              () {
                _showOffers(false);
                widget.onCategory(null);
              },
            ),
            for (final category in widget.categories)
              if (SaleData.id(category['id']) != null)
                _webChip(
                  '${category['name'] ?? ''}',
                  !_offersOnly &&
                      widget.selectedCategoryId == SaleData.id(category['id']),
                  () {
                    if (_offersOnly) _refreshDesktop(() => _offersOnly = false);
                    widget.onCategory(SaleData.id(category['id']));
                  },
                ),
            if (hasOffers || _offersOnly)
              _webChip('عروض', _offersOnly, () => _showOffers(true)),
          ],
        ),
      ),
    );
  }

  static const _rowExtent = 49.0;

  /// Web-style product table: one product per row, ↑/↓ move, Enter adds.
  Widget _referenceProductTable() {
    final products = _deskProducts;
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final extent = _rowExtent * scale;
    final headerStyle = _Web.text(11, color: Colors.white);
    return Container(
      color: _Web.slate100,
      padding: const EdgeInsetsDirectional.fromSTEB(9, 8, 9, 0),
      child: Column(
        children: [
          Container(
            key: const Key('pos-product-table-header'),
            height: 33,
            color: _Web.slate800,
            child: Row(
              children: [
                Expanded(
                  flex: 176,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: Text(
                      'الصنف / رقم الصنف / الباركود',
                      style: headerStyle,
                    ),
                  ),
                ),
                SizedBox(
                  width: 67,
                  child: Text(
                    'سعر البيع',
                    textAlign: TextAlign.center,
                    style: headerStyle,
                  ),
                ),
                SizedBox(
                  width: 80,
                  child: Text(
                    'المتوفر',
                    textAlign: TextAlign.center,
                    style: headerStyle,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ColoredBox(
              color: Colors.white,
              child: products.isEmpty
                  ? Center(
                      child: Text(
                        _offersOnly
                            ? 'لا توجد عروض'
                            : _catalogSearch.text.trim().isNotEmpty ||
                                  _priceFilter.text.trim().isNotEmpty
                            ? 'لم نجد صنفاً مطابقاً'
                            : 'لا توجد أصناف',
                        style: _Web.text(12, color: _Web.slate500),
                      ),
                    )
                  : PosProductKeyboard(
                      key: _productsKeyboard,
                      count: products.length,
                      columns: 1,
                      stride: extent,
                      leading: 0,
                      controller: _productsScroll,
                      onActivate: (index) {
                        if (!widget.busy && !widget.repricing) {
                          _selectProduct(
                            Map<String, dynamic>.from(products[index]),
                          );
                        }
                      },
                      builder: (node, selected, focused) => ListView.builder(
                        controller: _productsScroll,
                        itemExtent: extent,
                        itemCount: products.length,
                        itemBuilder: (context, index) => _referenceProductRow(
                          products[index],
                          index,
                          focused && selected == index,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _referenceProductRow(dynamic raw, int index, bool active) {
    final product = raw as Map;
    final price = widget.priceFor(product);
    final stock = StockPreview.quantities(product, widget.cart);
    final available = stock.total ?? stock.local;
    final soldOut = available != null && available <= 0;
    final barcode = '${product['barcode'] ?? ''}'.trim();
    final offerQuantity = SaleData.number(product['offer_quantity']) ?? 0;
    final offerPrice = SaleData.number(product['offer_price']);
    final muted = _Web.text(9, weight: FontWeight.w400, color: _Web.slate500);
    final mutedMono = _Web.text(
      9,
      weight: FontWeight.w400,
      color: _Web.slate500,
      mono: true,
    );
    return Material(
      key: ValueKey('pos-product-$index'),
      color: active
          ? _Web.indigo50
          : index.isOdd
          ? _Web.slate50.withValues(alpha: .7)
          : Colors.white,
      child: InkWell(
        canRequestFocus: false,
        hoverColor: _Web.indigo50,
        onTap: widget.busy || widget.repricing
            ? null
            : () => _selectProduct(Map<String, dynamic>.from(product)),
        child: Container(
          decoration: BoxDecoration(
            border: active
                ? Border.all(color: _Web.indigo500, width: 2)
                : const Border(bottom: BorderSide(color: _Web.slate100)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 176,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              product['name']?.toString() ?? 'منتج',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _Web.text(
                                11,
                                weight: FontWeight.w900,
                                color: soldOut ? _Web.slate500 : _Web.slate800,
                              ),
                            ),
                          ),
                          if (soldOut) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: _Web.rose100,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'نافد',
                                style: _Web.text(
                                  9,
                                  weight: FontWeight.w900,
                                  color: _Web.rose700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: 'رقم: ', style: muted),
                            TextSpan(
                              text:
                                  '${product['product_number'] ?? product['id'] ?? '—'}',
                              style: mutedMono,
                            ),
                            TextSpan(text: '    باركود: ', style: muted),
                            TextSpan(
                              text: barcode.isEmpty ? '—' : barcode,
                              style: mutedMono,
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (offerQuantity > 0 && offerPrice != null)
                        Text(
                          'عرض ${_quantity(offerQuantity)} بـ ${_money(offerPrice)}',
                          maxLines: 1,
                          style: _Web.text(
                            9,
                            weight: FontWeight.w900,
                            color: _Web.emerald700,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 67,
                child: Text(
                  price == null ? 'غير مسعّر' : _money(price),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: _Web.text(
                    11,
                    weight: FontWeight.w900,
                    color: price == null ? _Web.rose600 : _Web.blue700,
                    mono: price != null,
                  ),
                ),
              ),
              SizedBox(
                width: 80,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: soldOut ? _Web.rose100 : _Web.slate50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    // One number, as on the web; both only when the branch and the shared stock differ.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        stock.total == null ||
                                stock.local == null ||
                                (stock.local! - stock.total!).abs() < .005
                            ? _quantity(stock.local ?? stock.total)
                            : _stockLabel(product),
                        maxLines: 1,
                        textDirection: TextDirection.ltr,
                        style: _Web.text(
                          9,
                          color: soldOut ? _Web.rose700 : _Web.emerald700,
                          mono: true,
                        ),
                      ),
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

  /// Invoice columns of the web table: # · رقم المنتج · الصنف · الكمية · السعر · المتبقي · الإجمالي · actions.
  Widget _invoiceColumns(List<Widget> cells) => Row(
    children: [
      SizedBox(width: 48, child: cells[0]),
      Expanded(flex: 89, child: cells[1]),
      Expanded(flex: 483, child: cells[2]),
      Expanded(flex: 138, child: cells[3]),
      Expanded(flex: 162, child: cells[4]),
      Expanded(flex: 91, child: cells[5]),
      Expanded(flex: 226, child: cells[6]),
      SizedBox(width: 48, child: cells[7]),
    ],
  );

  PosCellLook _cellLook(Color fill, Color color) => PosCellLook(
    style: _Web.text(14, weight: FontWeight.w900, color: color),
    decoration: _Web.field(
      fill: fill,
      radius: 8,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
    ),
  );

  Widget _webBadge(
    String text, {
    required Color background,
    required Color border,
    required Color color,
    double minWidth = 28,
  }) => Container(
    constraints: BoxConstraints(minWidth: minWidth, minHeight: 28),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border, width: .8),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: _Web.text(11, weight: FontWeight.w900, color: color, mono: true),
    ),
  );

  Widget _webInvoice() {
    final quantity = widget.cart.fold<double>(
      0,
      (sum, item) => sum + (SaleData.number(item['quantity']) ?? 0),
    );
    final headerStyle = _Web.text(12, color: _Web.slate600);
    // Web: each product name gets its own hue, spread over the palette.
    final hues = <String, double>{};
    final names = <String>[];
    for (final item in widget.cart) {
      final key = ProductCatalog.normalizeSearch('${item['name'] ?? ''}');
      if (!names.contains(key)) names.add(key);
    }
    for (var i = 0; i < names.length; i++) {
      hues[names[i]] = 70 + (i * 210) / math.max(1, names.length);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line, width: .8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: _Web.slate50,
              border: Border(bottom: BorderSide(color: _Web.slate100)),
            ),
            child: Row(
              children: [
                SizedBox(
                  height: 44,
                  child: _webButton(
                    'إضافة',
                    onTap: () =>
                        widget.onSubmitBarcode(widget.barcodeController.text),
                    height: 44,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: TextField(
                      key: const Key('pos-barcode-input'),
                      controller: widget.barcodeController,
                      focusNode: widget.barcodeFocus,
                      onChanged: widget.onBarcode,
                      onSubmitted: widget.onSubmitBarcode,
                      style: _Web.text(
                        14,
                        weight: FontWeight.w900,
                        color: _slate,
                      ),
                      decoration: _Web.field(
                        hint: 'امسح الباركود · للكمية اكتب 3* ثم امسح',
                        border: _Web.blue200,
                        borderWidth: 1.6,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: _Web.blue200, width: .8),
                  ),
                  child: InkWell(
                    onTap: widget.onScan,
                    borderRadius: BorderRadius.circular(12),
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: 'مسح بالكاميرا',
                        child: Icon(
                          Icons.photo_camera_outlined,
                          size: 20,
                          color: _blue,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _Web.slate100)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'تجميع الأصناف المتشابهة',
                              style: _Web.text(12, weight: FontWeight.w900),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _Web.slate50,
                                border: Border.all(color: _line, width: .8),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'الكمية: ${_quantity(quantity)}',
                                style: _Web.text(
                                  10,
                                  weight: FontWeight.w900,
                                  color: _blue,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'كل إضافة تظهر كسطر مستقل',
                          style: _Web.text(10, color: _Web.slate400),
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.viewingInvoiceSummary != null) ...[
                  // Which saved invoice is open, beside the lines it shows.
                  Flexible(
                    flex: 2,
                    child: Container(
                      key: const Key('pos-viewed-invoice-note'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _Web.amber50,
                        border: Border.all(color: _Web.amber200, width: .8),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            size: 15,
                            color: _Web.amber700,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'فاتورة محفوظة ${widget.viewingInvoiceSummary} · «تعديل» (F3) للتعديل',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _Web.text(
                                11,
                                weight: FontWeight.w900,
                                color: _Web.amber700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                SizedBox(
                  height: 28,
                  child: FittedBox(
                    child: Switch(
                      value: widget.mergeSimilar,
                      onChanged: widget.onMergeSimilar,
                      activeThumbColor: Colors.white,
                      activeTrackColor: _blue,
                      inactiveThumbColor: Colors.white,
                      inactiveTrackColor: _Web.slate300,
                      trackOutlineColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 48,
            decoration: const BoxDecoration(
              color: _Web.slate100,
              border: Border(bottom: BorderSide(color: _line)),
            ),
            child: _invoiceColumns([
              Text('#', textAlign: TextAlign.center, style: headerStyle),
              Text(
                'رقم المنتج',
                textAlign: TextAlign.center,
                style: headerStyle,
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12),
                child: Text('الصنف', style: headerStyle),
              ),
              Text('الكمية', textAlign: TextAlign.center, style: headerStyle),
              Text('السعر', textAlign: TextAlign.center, style: headerStyle),
              Text('المتبقي', textAlign: TextAlign.center, style: headerStyle),
              Text('الإجمالي', textAlign: TextAlign.center, style: headerStyle),
              const SizedBox(),
            ]),
          ),
          Expanded(
            child: widget.cart.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.receipt_long_outlined,
                          size: 40,
                          color: _Web.slate400,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'الفاتورة فارغة',
                          style: _Web.text(
                            14,
                            weight: FontWeight.w900,
                            color: _Web.slate400,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'امسح الباركود أو افتح قائمة الأصناف F10',
                          style: _Web.text(11, color: _Web.slate300),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    key: const Key('pos-invoice-lines'),
                    controller: _invoiceScroll,
                    children: [
                      for (var index = 0; index < widget.cart.length; index++)
                        _webInvoiceLine(index, hues),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _webInvoiceLine(int index, Map<String, double> hues) {
    final item = widget.cart[index];
    final hue =
        hues[ProductCatalog.normalizeSearch('${item['name'] ?? ''}')] ?? 70;
    final tinted = !widget.mergeSimilar;
    final occurrence = widget.cart
        .take(index + 1)
        .where(
          (line) =>
              SaleData.id(line['product_id'] ?? line['id']) ==
              SaleData.id(item['product_id'] ?? item['id']),
        )
        .length;
    final unitPrice =
        (SaleData.number(item['price']) ?? 0) -
        (SaleData.number(item['discount']) ?? 0);
    final stock = StockPreview.quantities(
      item,
      widget.cart,
      project: widget.editingInvoiceId == null,
    );
    final left = stock.total ?? stock.local;
    final short = left != null && left < 0;
    final editable = widget.onLineValue != null;
    Widget box(double width, Widget child) => Center(
      child: SizedBox(width: width, height: 36, child: child),
    );
    return Container(
      key: _lineKey(index),
      height: 76,
      decoration: BoxDecoration(
        color: tinted ? _Web.hsl(hue, .72, .96) : Colors.white,
        border: const Border(
          bottom: BorderSide(color: _Web.slate300, width: .8),
        ),
      ),
      child: _invoiceColumns([
        Center(
          child: _webBadge(
            '${index + 1}',
            background: _Web.indigo50,
            border: _Web.indigo100,
            color: _Web.indigo700,
          ),
        ),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _webBadge(
              '${item['product_number'] ?? item['product_id'] ?? '—'}',
              background: _Web.slate50,
              border: _line,
              color: _Web.slate600,
            ),
          ),
        ),
        Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: tinted
              ? BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(color: _Web.hsl(hue, .62, .43), width: 3),
                  ),
                )
              : null,
          child: Row(
            children: [
              Flexible(
                child: Text(
                  "${item['name'] ?? 'منتج'}${item['gift'] == true ? ' — هدية' : ''}",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _Web.text(12, weight: FontWeight.w900),
                ),
              ),
              // «الأسعار» and the repeat badge shrink before they could push the row out.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onEditLine != null) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          key: ValueKey('pos-edit-line-$index'),
                          onTap: () => widget.onEditLine!(index),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 3,
                            ),
                            child: Text(
                              'الأسعار',
                              style: _Web.text(12, color: _Web.emerald700),
                            ),
                          ),
                        ),
                      ],
                      if (tinted) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: _Web.hsl(hue, .70, .89),
                            border: Border.all(color: _Web.hsl(hue, .60, .73)),
                            borderRadius: BorderRadius.circular(6.4),
                          ),
                          child: Text(
                            '$occurrence',
                            style: _Web.text(
                              12,
                              weight: FontWeight.w900,
                              color: _Web.hsl(hue, .70, .24),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        editable
            ? Center(
                child: SizedBox(
                  width: 66,
                  height: 38,
                  child: _numberCell(
                    index,
                    0,
                    SaleData.number(item['quantity']) ?? 1,
                    look: _cellLook(Colors.white, _slate),
                  ),
                ),
              )
            : Center(
                child: Text(
                  _quantity(item['quantity']),
                  style: _Web.text(14, weight: FontWeight.w900),
                ),
              ),
        editable
            ? box(
                80,
                _numberCell(
                  index,
                  1,
                  unitPrice,
                  look: _cellLook(_Web.slate50, _Web.slate800),
                ),
              )
            : Center(
                child: Text(
                  _money(unitPrice),
                  style: _Web.text(14, weight: FontWeight.w900),
                ),
              ),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: short ? _Web.rose100 : _Web.emerald50,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              _stockLabel(item, project: true),
              textDirection: TextDirection.ltr,
              style: _Web.text(
                11,
                color: short ? _Web.rose700 : _Web.emerald700,
                mono: true,
              ),
            ),
          ),
        ),
        editable
            ? box(
                96,
                _numberCell(
                  index,
                  2,
                  SaleData.lineTotal(item),
                  look: _cellLook(_Web.slate50, _Web.blue700),
                ),
              )
            : Center(
                child: Text(
                  _money(SaleData.lineTotal(item)),
                  style: _Web.text(
                    14,
                    weight: FontWeight.w900,
                    color: _Web.blue700,
                  ),
                ),
              ),
        // Web: a blue pen above the red × that opens «تعديل المنتج» (data and barcode);
        // the line's quantity and price stay in «الأسعار» beside the name.
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if ((widget.onEditProduct ?? widget.onEditLine) != null)
              InkWell(
                key: ValueKey('pos-edit-line-icon-$index'),
                onTap: () =>
                    (widget.onEditProduct ?? widget.onEditLine)!(index),
                borderRadius: BorderRadius.circular(8),
                child: const Tooltip(
                  message: 'تعديل الصنف أو إضافة باركود',
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.edit_square,
                      size: 18,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                ),
              ),
            InkWell(
              key: ValueKey('pos-remove-line-$index'),
              onTap: () => widget.onRemove(index),
              borderRadius: BorderRadius.circular(8),
              child: Tooltip(
                message: 'حذف الصنف',
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    '×',
                    style: _Web.text(
                      18,
                      weight: FontWeight.w900,
                      color: _Web.rose500,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ]),
    );
  }

  Widget _matchedDesktop() {
    final ready =
        widget.cart.isNotEmpty && _discountError == null && _tenderValid;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: _Web.font),
        primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: _Web.font),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: _Web.font),
        child: AbsorbPointer(
          absorbing: widget.busy || widget.repricing,
          child: ColoredBox(
            color: _Web.slate100,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  _matchedToolbar(ready),
                  const SizedBox(height: 8),
                  if (widget.busy || widget.repricing)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 609, child: _referenceCatalog()),
                        const SizedBox(width: 8),
                        Expanded(flex: 1287, child: _desktopInvoice()),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _referencePayment(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
