import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/invoice_pin.dart';

/// Asks for the employee's code, set by the manager on the website, before a
/// previous invoice opens. True when it may open: the right code, or no code set
/// for this employee.
Future<bool> unlockPreviousInvoices(BuildContext context, Map user) async {
  if (InvoicePin.skipForTests) return true;
  await InvoicePin.refresh(user);
  if (!await InvoicePin.isSet(user)) return true;
  if (!context.mounted) return false;
  final unlocked = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _InvoicePinDialog(user: user),
  );
  return unlocked == true;
}

class _InvoicePinDialog extends StatefulWidget {
  const _InvoicePinDialog({required this.user});
  final Map user;
  @override
  State<_InvoicePinDialog> createState() => _InvoicePinDialogState();
}

class _InvoicePinDialogState extends State<_InvoicePinDialog> {
  final _pin = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _showLockout();
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  bool _showLockout() {
    final left = InvoicePin.lockedFor(widget.user);
    if (left == null) return false;
    _error = 'محاولات خاطئة كثيرة. حاول بعد ${left.inSeconds + 1} ثانية.';
    return true;
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!InvoicePin.valid(_pin.text)) {
      setState(() => _error = 'الرمز ${InvoicePin.length} أرقام.');
      return;
    }
    if (_showLockout()) {
      setState(_pin.clear);
      return;
    }
    setState(() => _busy = true);
    final ok = await InvoicePin.check(widget.user, _pin.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _pin.clear();
      if (!_showLockout()) {
        _error =
            'الرمز غير صحيح. باقي ${InvoicePin.attemptsLeft(widget.user)} محاولات.';
      }
    });
  }

  Future<void> _forgot() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('نسيت الرمز؟'),
      content: const Text(
        'اطلب من المدير أن يضع لك رمزاً جديداً من الموقع: الموظفون ← تعديل ← «رمز الفواتير السابقة». يصل الرمز الجديد عند اتصال الجهاز بالإنترنت.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('حسناً'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.lock_outline, size: 36, color: Color(0xFF10883D)),
    title: const Text('الفواتير السابقة'),
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'أدخل رمزك السري لفتح الفواتير السابقة.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('invoice-pin'),
            controller: _pin,
            autofocus: true,
            obscureText: true,
            obscuringCharacter: '●',
            maxLength: InvoicePin.length,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 28, letterSpacing: 18),
            decoration: const InputDecoration(
              labelText: 'الرمز',
              counterText: '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
            ),
            onChanged: (value) {
              if (_error != null) setState(() => _error = null);
              if (value.length == InvoicePin.length) _submit();
            },
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _forgot, child: const Text('نسيت الرمز؟')),
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('إلغاء'),
      ),
      FilledButton(onPressed: _busy ? null : _submit, child: const Text('فتح')),
    ],
  );
}
