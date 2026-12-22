import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/accounts_service.dart';
import '../widgets/saved_copy_notice.dart';

/// «أسعار الصرف»: the store's reference rates to the shekel and a converter. The converter
/// works without internet with the last saved rates; saving them needs the server.
class ExchangeRatesScreen extends StatefulWidget {
  const ExchangeRatesScreen({
    super.key,
    this.service = const AccountsService(),
  });
  final AccountsService service;

  @override
  State<ExchangeRatesScreen> createState() => _ExchangeRatesScreenState();
}

class _ExchangeRatesScreenState extends State<ExchangeRatesScreen> {
  final _jod = TextEditingController();
  final _usd = TextEditingController();
  final _amount = TextEditingController(text: '100');
  String _currency = 'JOD';
  Map<String, dynamic>? _page;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_run(widget.service.rates));
  }

  @override
  void dispose() {
    _jod.dispose();
    _usd.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<Map<String, dynamic>> Function() action, [
    String? done,
  ]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await action();
      if (!mounted) return;
      final rates = page['rates'] as Map;
      setState(() {
        _page = page;
        _jod.text = '${rates['jod_to_ils'] ?? ''}';
        _usd.text = '${rates['usd_to_ils'] ?? ''}';
      });
      if (done != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    final jod = SaleData.number(_jod.text) ?? 0;
    final usd = SaleData.number(_usd.text) ?? 0;
    if (jod <= 0 || usd <= 0) {
      setState(() => _error = 'أدخل سعراً أكبر من صفر لكل عملة.');
      return;
    }
    unawaited(
      _run(() => widget.service.saveRates(jod, usd), 'حُفظت أسعار الصرف.'),
    );
  }

  String get _converted {
    final rate = SaleData.number((_currency == 'JOD' ? _jod : _usd).text) ?? 0;
    final amount = SaleData.number(_amount.text);
    return rate <= 0
        ? 'أدخل سعر هذه العملة أولاً.'
        : amount == null || amount < 0
        ? 'أدخل المبلغ.'
        : '₪ ${(amount * rate).toStringAsFixed(2)}';
  }

  Widget _number(String key, String label, TextEditingController controller) =>
      TextField(
        key: Key(key),
        controller: controller,
        enabled: !_busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {}),
      );

  @override
  Widget build(BuildContext context) {
    final updated = DateTime.tryParse(
      '${(_page?['rates'] as Map?)?['updated_at'] ?? ''}',
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('أسعار الصرف'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _busy ? null : () => _run(widget.service.rates),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            SavedCopyNotice(_page),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _number('rate-jod', '1 دينار أردني = كم شيكل', _jod),
                    const SizedBox(height: 8),
                    _number('rate-usd', '1 دولار أمريكي = كم شيكل', _usd),
                    const SizedBox(height: 8),
                    Text(
                      '${updated == null ? 'لم تُحدّث الأسعار من الإنترنت بعد.' : 'آخر تحديث من الإنترنت ${SavedCopyNotice.time(updated.toLocal())}.'}'
                      ' حفظها لا يغيّر أسعار المنتجات أو الفواتير السابقة.',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          key: const Key('rates-save'),
                          onPressed: _busy || _page == null ? null : _save,
                          child: const Text('حفظ الأسعار'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy || _page == null
                              ? null
                              : () => _run(
                                  widget.service.refreshRates,
                                  'حُدّثت الأسعار من الإنترنت.',
                                ),
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: const Text('تحديث من الإنترنت'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('محوّل سريع'),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _number('rate-amount', 'المبلغ', _amount),
                        ),
                        const SizedBox(width: 8),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'JOD', label: Text('دينار')),
                            ButtonSegment(value: 'USD', label: Text('دولار')),
                          ],
                          selected: {_currency},
                          onSelectionChanged: (picked) =>
                              setState(() => _currency = picked.single),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _converted,
                      key: const Key('rate-converted'),
                      textDirection: TextDirection.ltr,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
