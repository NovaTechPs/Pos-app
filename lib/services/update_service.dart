import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'api_client.dart';
import 'api_config.dart';
import 'sync_service.dart';

/// A newer build uploaded to the server for this platform.
class AppUpdate {
  const AppUpdate({
    required this.platform,
    required this.version,
    required this.build,
    required this.file,
    required this.size,
    required this.sha256,
  });

  final String platform;
  final String version;
  final int build;
  final String file;
  final int size;
  final String sha256;

  static AppUpdate? fromJson(Object? json) {
    if (json is! Map) return null;
    final build = int.tryParse('${json['build']}');
    final file = json['file'];
    final hash = json['sha256'];
    if (build == null || file is! String || hash is! String) return null;
    return AppUpdate(
      platform: '${json['platform']}',
      version: '${json['version']}',
      build: build,
      file: file,
      size: int.tryParse('${json['size']}') ?? 0,
      sha256: hash.toLowerCase(),
    );
  }
}

/// Installs new versions over the running app. Its data (invoices waiting to be sent, the saved
/// catalog, the sign-in) lives outside the program folder, so an update keeps all of it.
class UpdateService {
  static final available = ValueNotifier<AppUpdate?>(null);

  /// Downloaded share of the update, 0..1, while it is being fetched.
  static final progress = ValueNotifier<double?>(null);

  @visibleForTesting
  static int? currentBuildOverride;
  @visibleForTesting
  static String? platformOverride;
  @visibleForTesting
  static Directory? downloadDirectoryOverride;

  static const _channel = MethodChannel('waslapos/update');

  static String? get platform {
    if (platformOverride != null) return platformOverride;
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'windows',
      TargetPlatform.android => 'android',
      _ => null,
    };
  }

  static Future<int> currentBuild() async {
    if (currentBuildOverride != null) return currentBuildOverride!;
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  static Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  static const workingOfflineMessage =
      'العمل بدون إنترنت مفعّل. أوقفه للتحقق من التحديثات.';

  /// Asks the server for a newer build. Never throws when [quiet]: no internet just means no update.
  static Future<AppUpdate?> check({bool quiet = true}) async {
    final name = platform;
    if (name == null || ApiClient.token == null) return null;
    // Working offline refuses every request; say so instead of «تعذر الوصول إلى الخادم».
    if (ApiClient.workOffline.value) {
      if (quiet) return null;
      throw StateError(workingOfflineMessage);
    }
    try {
      final response = await ApiClient.get(
        Uri.parse('${ApiConfig.baseUrl}/app-update?platform=$name'),
        // A sleeping server (Render) can take ~20 s to wake after a deploy or idle time.
        timeout: const Duration(seconds: 45),
      );
      if (response.statusCode != 200) {
        throw StateError('تعذر التحقق من التحديثات (${response.statusCode}).');
      }
      final update = AppUpdate.fromJson(jsonDecode(response.body)['latest']);
      final current = await currentBuild();
      // An unreadable own build would offer the same update forever.
      final newer = update != null && current > 0 && update.build > current
          ? update
          : null;
      available.value = newer;
      return newer;
    } catch (error) {
      if (quiet) return null;
      if (error is StateError) rethrow;
      throw StateError('تعذر الوصول إلى الخادم للتحقق من التحديثات.');
    }
  }

  /// Fetches the update and checks it is exactly the file the server announced.
  static Future<File> download(AppUpdate update) async {
    final base =
        downloadDirectoryOverride ??
        Directory(
          '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}updates',
        );
    await base.create(recursive: true);
    final target = File('${base.path}${Platform.pathSeparator}${update.file}');
    final partial = File('${target.path}.part');
    progress.value = 0;
    IOSink? sink;
    try {
      final response = await ApiClient.download(
        Uri.parse(
          '${ApiConfig.baseUrl}/app-update/download?platform=${update.platform}',
        ),
      );
      if (response.statusCode != 200) {
        throw StateError('تعذر تنزيل التحديث (${response.statusCode}).');
      }
      final total = response.contentLength ?? update.size;
      final digest = _DigestSink();
      final hasher = sha256.startChunkedConversion(digest);
      sink = partial.openWrite();
      var received = 0;
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 60),
      )) {
        sink.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (total > 0) progress.value = (received / total).clamp(0, 1);
      }
      await sink.close();
      sink = null;
      hasher.close();
      if ('${digest.value}' != update.sha256) {
        throw StateError('الملف الذي وصل غير مكتمل أو تالف؛ أعد المحاولة.');
      }
      if (await target.exists()) await target.delete();
      return await partial.rename(target.path);
    } on TimeoutException {
      throw StateError('انقطع التنزيل؛ تحقق من الإنترنت وأعد المحاولة.');
    } on SocketException {
      throw StateError('انقطع التنزيل؛ تحقق من الإنترنت وأعد المحاولة.');
    } finally {
      await sink?.close();
      if (await partial.exists()) await partial.delete();
      progress.value = null;
    }
  }

  /// Replaces this app with the downloaded one. On Windows the app closes and opens again updated.
  static Future<void> install(File file) async {
    switch (platform) {
      case 'windows':
        await _installWindows(file);
      case 'android':
        await _installAndroid(file);
      default:
        throw StateError('التحديث غير متاح على هذا الجهاز.');
    }
  }

  static Future<void> _installAndroid(File file) async {
    if (await _channel.invokeMethod<bool>('canInstall') != true) {
      await _channel.invokeMethod('openInstallSettings');
      throw StateError(
        'اسمح لـ WaslaPOS بتثبيت التطبيقات من الشاشة التي فُتحت، ثم ارجع واضغط «تحديث الآن» مرة أخرى.',
      );
    }
    await _channel.invokeMethod('install', {'path': file.path});
  }

  static Future<void> _installWindows(File zip) async {
    final exe = File(Platform.resolvedExecutable);
    final folder = exe.parent;
    try {
      final probe = File(
        '${folder.path}${Platform.pathSeparator}.update-check',
      );
      await probe.writeAsString('ok');
      await probe.delete();
    } catch (_) {
      throw StateError(
        'لا يمكن تحديث البرنامج في مجلده الحالي (${folder.path}). ثبّته بملف Install-WaslaPOS.cmd ثم أعد المحاولة.',
      );
    }
    // Unpacked while the app still runs, so a broken file never closes it.
    final staging = Directory(
      '${zip.parent.path}${Platform.pathSeparator}WaslaPOS-${DateTime.now().millisecondsSinceEpoch}',
    );
    // Paths go through the environment: -Command does not pass extra arguments as $args.
    final expand = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        r'Expand-Archive -LiteralPath $env:WASLA_UPDATE_ZIP -DestinationPath $env:WASLA_UPDATE_DIR -Force',
      ],
      environment: {
        'WASLA_UPDATE_ZIP': zip.path,
        'WASLA_UPDATE_DIR': staging.path,
      },
    );
    final name = exe.uri.pathSegments.last;
    if (expand.exitCode != 0 ||
        !await File('${staging.path}${Platform.pathSeparator}$name').exists()) {
      throw StateError('تعذر فك ملف التحديث؛ أعد المحاولة.');
    }
    final script = File(
      '${zip.parent.path}${Platform.pathSeparator}apply-update.ps1',
    );
    await script.writeAsString(_windowsScript);
    // Nothing may be saving while the app closes.
    if (!SyncService.beginCheckout()) {
      throw StateError(
        'انتظر انتهاء حفظ الفاتورة أو المزامنة ثم أعد المحاولة.',
      );
    }
    // PowerShell started directly as a detached process has no console and quits before running
    // the script, so the app closed without updating. Start-Process gives it its own hidden
    // window and lets it outlive the app.
    final ProcessResult launch;
    try {
      launch = await startWindowsUpdater(
        script: script.path,
        source: staging.path,
        target: folder.path,
        appPid: pid,
        exe: exe.path,
      );
    } catch (_) {
      SyncService.endCheckout();
      throw StateError('تعذر بدء التحديث؛ أعد المحاولة.');
    }
    if (launch.exitCode != 0) {
      SyncService.endCheckout();
      throw StateError('تعذر بدء التحديث؛ أعد المحاولة.');
    }
    exit(0);
  }

  /// Runs [script] with -Source, -Target, -AppPid and -Exe in a hidden PowerShell window that
  /// keeps running after the app exits.
  @visibleForTesting
  static Future<ProcessResult> startWindowsUpdater({
    required String script,
    required String source,
    required String target,
    required int appPid,
    required String exe,
  }) => Process.run(
    'powershell.exe',
    ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', _launchScript],
    environment: {
      'WASLA_UPDATE_SCRIPT': script,
      'WASLA_UPDATE_DIR': source,
      'WASLA_UPDATE_TARGET': target,
      'WASLA_UPDATE_PID': '$appPid',
      'WASLA_UPDATE_EXE': exe,
    },
  );

  /// Starts [_windowsScript] in its own hidden PowerShell window; every path is quoted because
  /// Start-Process joins the arguments into one command line. One line only: -Command runs
  /// nothing after the first line break.
  static const _launchScript =
      r"$ErrorActionPreference = 'Stop'; $q = [char]34; "
      r'Start-Process -FilePath powershell.exe -WindowStyle Hidden -ArgumentList @('
      r"'-NoProfile', '-ExecutionPolicy', 'Bypass', "
      r"'-File', ($q + $env:WASLA_UPDATE_SCRIPT + $q), "
      r"'-Source', ($q + $env:WASLA_UPDATE_DIR + $q), "
      r"'-Target', ($q + $env:WASLA_UPDATE_TARGET + $q), "
      r"'-AppPid', $env:WASLA_UPDATE_PID, "
      r"'-Exe', ($q + $env:WASLA_UPDATE_EXE + $q))";

  /// Waits for the app to close, copies the new files over it and opens it again. Only program
  /// files are replaced; the app's data folder is elsewhere and stays as it is.
  static const _windowsScript = r'''
param([string]$Source, [string]$Target, [int]$AppPid, [string]$Exe)
$log = Join-Path $env:TEMP 'WaslaPOS-update.log'
try {
  Wait-Process -Id $AppPid -Timeout 60 -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  robocopy $Source $Target /E /R:10 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy failed with $LASTEXITCODE" }
  Remove-Item -LiteralPath $Source -Recurse -Force -ErrorAction SilentlyContinue
} catch {
  "$(Get-Date -Format s) $_" | Out-File -FilePath $log -Append
}
Start-Process -FilePath $Exe -WorkingDirectory $Target
''';
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
