import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/product_catalog.dart';
import '../models/sale_data.dart';
import '../screens/barcode_scan_screen.dart';

/// A quantity without needless decimals.
String stockQuantity(Object? value) {
  final number = SaleData.number(value) ?? 0;
  return number == number.roundToDouble()
      ? '${number.toInt()}'
      : number.toStringAsFixed(3);
}

/// Whether this device scans barcodes with its camera; a computer's scanner types them.
bool get scansWithCamera =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Finds a product by name, or by its barcode: typed by a scanner or read by the camera.
class ProductPicker extends StatefulWidget {
  const ProductPicker({
    super.key,
    required this.products,
    required this.onPicked,
    this.enabled = true,
  });

  /// Null until the products are read.
  final ProductCatalog? products;
  final bool enabled;
  final void Function(Map product, {required bool scanned}) onPicked;

  @override
  State<ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<ProductPicker> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  @override
  void didUpdateWidget(ProductPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The box could not take the focus while the products were still being read.
    if (oldWidget.products == null &&
        widget.products != null &&
        !scansWithCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _pick(Map product, {required bool scanned}) {
    setState(() {
      _search.clear();
      _error = null;
    });
    widget.onPicked(product, scanned: scanned);
  }

  void _code(String value) {
    final code = value.trim();
    if (code.isEmpty) return;
    final product = widget.products?.findBarcode(code.toLowerCase());
    if (product != null) {
      _pick(product, scanned: true);
    } else {
      setState(() => _error = 'لا يوجد صنف بالباركود $code');
    }
    _focus.requestFocus();
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScanScreen()),
    );
    if (value != null && mounted) _code(value);
  }

  @override
  Widget build(BuildContext context) {
    final matches = _search.text.trim().isEmpty
        ? const <Map>[]
        : (widget.products?.search(_search.text, null) ?? const [])
              .whereType<Map>()
              .take(20);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('product-search'),
          controller: _search,
          focusNode: _focus,
          autofocus: !scansWithCamera,
          enabled: widget.enabled && widget.products != null,
          decoration: InputDecoration(
            labelText: 'امسح الباركود أو ابحث بالاسم',
            errorText: _error,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: scansWithCamera
                ? IconButton(
                    tooltip: 'مسح الباركود',
                    onPressed: _scan,
                    icon: const Icon(Icons.qr_code_scanner),
                  )
                : null,
          ),
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: _code,
        ),
        for (final product in matches)
          ListTile(
            key: ValueKey('pick-product-${SaleData.id(product['id'])}'),
            dense: true,
            title: Text('${product['name']}'),
            trailing: Text(
              'المخزون ${stockQuantity(product['stock_quantity'])}',
            ),
            onTap: () => _pick(product, scanned: false),
          ),
      ],
    );
  }
}
