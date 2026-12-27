import 'dart:async';

import 'package:flutter/material.dart';

import '../models/sale_data.dart';
import '../services/api_client.dart';
import '../services/invoice_pin.dart';
import '../services/management_service.dart';
import '../services/pos_service.dart';
import '../services/sync_service.dart';

/// The «أونلاين / أوفلاين» switch above every screen. On: the app works with the server.
/// Off: it works from this device and keeps what is saved until it is switched on again.
class WorkOfflineToggle extends StatelessWidget {
  const WorkOfflineToggle({super.key, this.compact = false});

  /// Phones: the label goes under the switch, leaving the bar's width to the tabs.
  final bool compact;

  /// While the device copies are refreshed before going offline, or the server is being
  /// reached after coming back: the switch waits, so a second tap cannot cross the first.
  static final switching = ValueNotifier<bool>(false);

  static const onlineColor = Color(0xFF16A34A);
  static const offlineColor = Color(0xFFB45309);
  static const unreachableColor = Color(0xFFDC2626);

  /// Turns working offline on or off. Turned off, the app checks the server and sends
  /// the invoices saved meanwhile; [whenSent] runs once that finished.
  static Future<void> set(bool enabled, {VoidCallback? whenSent}) async {
    if (switching.value) return;
    switching.value = true;
    try {
      if (enabled && !ApiClient.workOffline.value && !ApiClient.offline.value) {
        await _refreshDeviceCopies();
      }
      await ApiClient.setWorkOffline(enabled);
    } catch (_) {
      switching.value = false;
      rethrow;
    }
    if (enabled) {
      switching.value = false;
      return;
    }
    unawaited(
      ApiClient.reachServer().whenComplete(() => switching.value = false).then((
        reached,
      ) async {
        if (reached) await SyncService.synchronizeAutomatically();
        whenSent?.call();
      }),
    );
  }

  /// Last chance to reach the server: the products, the latest invoices, the manager's code for opening
  /// them, and the management pages. Working offline starts even if some of it fails.
  static Future<void> _refreshDeviceCopies() async {
    final branch = SaleData.id(ApiClient.user?['branch_id']);
    final user = ApiClient.user;
    Future<void> attempt(Future<Object?> Function() read) async {
      try {
        await read().timeout(const Duration(seconds: 15));
      } catch (_) {
        /* What was opened before stays kept. */
      }
    }

    // The catalog is large and may take longer, but only when the server answers at all.
    Future<void> keepCatalog(int branch) async {
      if (await ApiClient.reachServer(branch)) {
        await PosService.keepCatalogForOffline(branch);
      }
    }

    await Future.wait([
      if (branch != null) keepCatalog(branch),
      if (user != null) attempt(() => InvoicePin.refresh(user)),
      if (branch != null)
        attempt(() => PosService().downloadRecentInvoices(branch)),
      attempt(const ManagementService().keepForOffline),
    ]);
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ApiClient.workOffline,
      ApiClient.offline,
      switching,
    ]),
    builder: (context, _) {
      final working = ApiClient.workOffline.value;
      final busy = switching.value;
      final unreachable = !working && ApiClient.offline.value;
      final (label, color) = busy
          ? ('لحظة…', offlineColor)
          : working
          ? ('أوفلاين', offlineColor)
          : unreachable
          ? ('لا اتصال', unreachableColor)
          : ('أونلاين', onlineColor);
      final toggleSwitch = SizedBox(
        width: compact ? 42 : 50,
        height: compact ? 26 : 32,
        child: FittedBox(
          child: Switch(
            key: const Key('work-offline-toggle'),
            value: !working,
            onChanged: busy ? null : (_) => toggle(context),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            activeTrackColor: color,
            inactiveTrackColor: offlineColor.withValues(alpha: .18),
            inactiveThumbColor: offlineColor,
            thumbIcon: WidgetStatePropertyAll(
              Icon(
                working || unreachable ? Icons.wifi_off : Icons.wifi,
                color: working ? Colors.white : color,
              ),
            ),
          ),
        ),
      );
      final text = Text(
        label,
        key: const Key('work-offline-label'),
        maxLines: 1,
        style: TextStyle(
          color: color,
          fontSize: compact ? 9 : 12,
          height: compact ? 1.2 : null,
          fontWeight: FontWeight.w700,
        ),
      );
      return Tooltip(
        message: busy
            ? 'جارٍ التحويل…'
            : working
            ? 'أوفلاين: يُحفظ العمل على هذا الجهاز — اضغط للعودة إلى أونلاين'
            : unreachable
            ? 'لا يوجد اتصال بالخادم الآن؛ يُحفظ العمل على هذا الجهاز ويُرسل عند عودته'
            : 'أونلاين — اضغط للعمل بدون إنترنت',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: compact
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [toggleSwitch, text],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [text, const SizedBox(width: 4), toggleSwitch],
                ),
        ),
      );
    },
  );
}
