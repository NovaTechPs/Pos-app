import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/invoice_pin.dart';
import '../services/pos_service.dart';
import '../services/sync_service.dart';

/// «العمل بدون إنترنت» outside the sync screen: a top-bar button on phones and narrow
/// windows, and an entry in the user menu on wide Windows screens.
class WorkOfflineToggle extends StatelessWidget {
  const WorkOfflineToggle({super.key});

  /// Turns working offline on or off. Turned off, the app checks the server and sends
  /// the invoices saved meanwhile; [whenSent] runs once that finished.
  static Future<void> set(bool enabled, {VoidCallback? whenSent}) async {
    if (enabled && !ApiClient.workOffline.value && !ApiClient.offline.value) {
      // Last chance to reach the server: keep the latest invoices for browsing offline.
      final branch = SaleData.id(ApiClient.user?['branch_id']);
      // And the manager's latest code for opening them.
      final user = ApiClient.user;
      if (user != null) await InvoicePin.refresh(user);
      if (branch != null) {
        try {
          await PosService()
              .downloadRecentInvoices(branch)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          /* Working offline still starts; invoices opened before stay kept. */
        }
      }
    }
    await ApiClient.setWorkOffline(enabled);
    if (enabled) return;
    unawaited(
      ApiClient.reachServer().then((reached) async {
        if (reached) await SyncService.synchronizeAutomatically();
        whenSent?.call();
      }),
    );
  }

  static String message(bool enabled) => enabled
      ? 'العمل بدون إنترنت مفعّل: تُحفظ الفواتير على هذا الجهاز.'
      : 'تم إيقاف العمل بدون إنترنت: تُرسل الفواتير المحفوظة عند الاتصال.';

  static Future<void> toggle(BuildContext context) async {
    final enabled = !ApiClient.workOffline.value;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await set(enabled);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message(enabled))));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ApiClient.workOffline,
    builder: (context, working, _) => IconButton(
      key: const Key('work-offline-toggle'),
      tooltip: working
          ? 'العمل بدون إنترنت مفعّل — اضغط للعودة للاتصال'
          : 'العمل بدون إنترنت',
      isSelected: working,
      onPressed: () => toggle(context),
      icon: Icon(
        working ? Icons.wifi_off : Icons.wifi,
        color: working ? const Color(0xFFB45309) : null,
      ),
    ),
  );
}
