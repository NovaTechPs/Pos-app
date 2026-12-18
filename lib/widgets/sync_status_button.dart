import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/sync_service.dart';

/// Shown above every screen: green when every operation reached the server, red while any
/// is still on this device (waiting, unconfirmed or refused) or the ledger cannot be read.
class SyncStatusButton extends StatefulWidget {
  const SyncStatusButton({
    super.key,
    required this.onPressed,
    this.loadRecords = SyncService.pendingRecords,
  });
  final VoidCallback onPressed;
  final Future<List<Map<String, dynamic>>> Function() loadRecords;

  static const syncedColor = Color(0xFF16A34A);
  static const unsyncedColor = Color(0xFFDC2626);

  @override
  State<SyncStatusButton> createState() => _SyncStatusButtonState();
}

class _SyncStatusButtonState extends State<SyncStatusButton> {
  Future<List<Map<String, dynamic>>>? _records;
  int? _revision;
  String? _token, _scope;
  Future<List<Map<String, dynamic>>> Function()? _loader;

  Future<List<Map<String, dynamic>>> _recordsFor(int revision) {
    final scope = ApiClient.offlineStore?.scope;
    if (_records == null ||
        _revision != revision ||
        _token != ApiClient.token ||
        _scope != scope ||
        _loader != widget.loadRecords) {
      _revision = revision;
      _token = ApiClient.token;
      _scope = scope;
      _loader = widget.loadRecords;
      _records = widget.loadRecords();
    }
    return _records!;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ApiClient.workOffline,
    builder: (_, _, _) => ValueListenableBuilder<String?>(
      valueListenable: SyncService.lastError,
      builder: (_, _, _) => ValueListenableBuilder<int>(
        valueListenable: SyncService.revision,
        builder: (_, revision, _) => FutureBuilder<List<Map<String, dynamic>>>(
          future: _recordsFor(revision),
          builder: (_, snapshot) {
            final pending =
                snapshot.data
                    ?.where(
                      (record) => !const {
                        'confirmed',
                        'verified_saved',
                      }.contains(record['status']),
                    )
                    .length ??
                0;
            final error = SyncService.currentError;
            // Unknown until the ledger is read: neither colour, so green never shows by mistake.
            final known = snapshot.hasData || snapshot.hasError;
            final unsynced = pending > 0 || snapshot.hasError || error != null;
            final color = !known
                ? null
                : unsynced
                ? SyncStatusButton.unsyncedColor
                : SyncStatusButton.syncedColor;
            return ValueListenableBuilder<bool>(
              valueListenable: ApiClient.offline,
              builder: (_, offline, _) {
                final connection = ApiClient.workOffline.value
                    ? ' · العمل بدون إنترنت'
                    : offline
                    ? ' · دون اتصال'
                    : '';
                final status = snapshot.hasError
                    ? 'تعذر قراءة العمليات المحلية — افتح المزامنة'
                    : !known
                    ? 'جارٍ فحص الحركات…'
                    : pending > 0
                    ? 'يوجد $pending حركة غير مرحّلة'
                    : error != null
                    ? 'تعذرت المزامنة: $error'
                    : 'كل الحركات مرحّلة';
                return IconButton(
                  tooltip: '$status$connection',
                  onPressed: widget.onPressed,
                  icon: Badge(
                    isLabelVisible: pending > 0 || snapshot.hasError,
                    backgroundColor: SyncStatusButton.unsyncedColor,
                    label: Text(snapshot.hasError ? '!' : '$pending'),
                    child: Icon(
                      error != null || snapshot.hasError
                          ? Icons.sync_problem
                          : ApiClient.workOffline.value
                          ? Icons.wifi_off
                          : offline
                          ? Icons.cloud_off_outlined
                          : unsynced
                          ? Icons.cloud_upload_outlined
                          : Icons.cloud_done_outlined,
                      color: color,
                      size: 22,
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    ),
  );
}
