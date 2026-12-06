import 'dart:async';

import 'package:flutter/material.dart';

import '../services/sync_service.dart';
import '../services/update_service.dart';

/// Downloads and installs an update, explaining that the device's data stays.
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.update});

  final AppUpdate update;

  static Future<void> show(BuildContext context, AppUpdate update) =>
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => UpdateDialog(update: update),
      );

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _working = false;
  String? _error;
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_countWaiting());
  }

  Future<void> _countWaiting() async {
    final records = await SyncService.pendingRecords();
    if (!mounted) return;
    setState(
      () => _waiting = records
          .where(
            (record) => const {
              'queued',
              'sending',
              'uncertain',
              'rejected',
            }.contains(record['status']),
          )
          .length,
    );
  }

  Future<void> _start() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final file = await UpdateService.download(widget.update);
      await UpdateService.install(file);
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر التحديث؛ أعد المحاولة.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('تحديث البرنامج إلى ${widget.update.version}'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'كل بيانات الجهاز تبقى كما هي بعد التحديث: الفواتير، والأصناف، وتسجيل الدخول.',
          ),
          if (_waiting > 0) ...[
            const SizedBox(height: 8),
            Text(
              'توجد $_waiting عملية لم تُرسل بعد إلى الخادم؛ ستبقى على الجهاز وتُرسل بعد التحديث.',
              style: const TextStyle(color: Color(0xFF92400E)),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            Theme.of(context).platform == TargetPlatform.android
                ? 'بعد التنزيل ستظهر شاشة التثبيت؛ اضغط «تحديث» أو «تثبيت».'
                : 'بعد التنزيل يُغلق البرنامج ويفتح من جديد بالإصدار الجديد.',
          ),
          if (_working) ...[
            const SizedBox(height: 16),
            ValueListenableBuilder<double?>(
              valueListenable: UpdateService.progress,
              builder: (context, value, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(value: value),
                  const SizedBox(height: 4),
                  Text(
                    value == null
                        ? 'جارٍ التثبيت...'
                        : 'جارٍ التنزيل ${(value * 100).round()}%',
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _working ? null : () => Navigator.pop(context),
        child: const Text('لاحقاً'),
      ),
      FilledButton(
        key: const ValueKey('update-start'),
        onPressed: _working ? null : _start,
        child: Text(_error == null ? 'تحديث الآن' : 'إعادة المحاولة'),
      ),
    ],
  );
}
