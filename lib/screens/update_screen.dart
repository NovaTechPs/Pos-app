import 'dart:async';

import 'package:flutter/material.dart';

import '../services/update_service.dart';
import '../widgets/update_dialog.dart';

/// The «التحديثات» page: asks the shop's server only when opened (or on «تحقق مرة أخرى»)
/// and says whether a newer version is there.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  bool _checking = true;
  AppUpdate? _update;
  String? _error;
  String? _current;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    String? current;
    try {
      current = await UpdateService.currentVersion();
    } catch (_) {
      /* Shown without the number. */
    }
    try {
      final update = await UpdateService.check(quiet: false);
      if (!mounted) return;
      setState(() {
        _current = current;
        _update = update;
      });
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          _current = current;
          _error = error.message;
        });
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = _update;
    final (IconData icon, Color color, String title) = _checking
        ? (Icons.sync, const Color(0xFF64748B), 'جارٍ التحقق من التحديثات...')
        : _error != null
        ? (Icons.cloud_off, const Color(0xFFB91C1C), 'تعذر التحقق من التحديثات')
        : update != null
        ? (
            Icons.system_update_alt,
            const Color(0xFF1D4ED8),
            'يوجد تحديث: الإصدار ${update.version}',
          )
        : (Icons.check_circle, const Color(0xFF15803D), 'لا توجد تحديثات');
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Card(
          margin: const EdgeInsets.all(16),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _checking
                    ? const SizedBox(
                        width: 48,
                        height: 48,
                        child: CircularProgressIndicator(),
                      )
                    : Icon(icon, size: 56, color: color),
                const SizedBox(height: 14),
                Text(
                  title,
                  key: const ValueKey('update-status'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 8),
                if (_current != null)
                  Text(
                    'الإصدار الحالي: $_current',
                    style: const TextStyle(color: Color(0xFF64748B)),
                  ),
                if (!_checking && _error == null && update == null)
                  const Text(
                    'لديك أحدث إصدار من البرنامج.',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 6),
                  Text(_error!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 20),
                if (!_checking && update != null)
                  FilledButton.icon(
                    key: const ValueKey('update-now'),
                    onPressed: () => UpdateDialog.show(context, update),
                    icon: const Icon(Icons.download),
                    label: const Text('تحديث الآن'),
                  ),
                if (!_checking) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    key: const ValueKey('update-check-again'),
                    onPressed: _check,
                    icon: const Icon(Icons.refresh),
                    label: const Text('تحقق مرة أخرى'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
