import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart';

/// Short cart feedback tones. On Windows they are generated WAVs played from memory,
/// so they need no asset, package or network; elsewhere the system click is used.
class PosSounds {
  PosSounds._();

  /// Off under `flutter test`, so tests never touch the sound device.
  static bool enabled = !Platform.environment.containsKey('FLUTTER_TEST');

  /// Rising bright beep when a product is added.
  static void added() =>
      _play(_added ??= _tone(const [(1320, 45), (1760, 55)]));

  /// Falling low beep when a product is removed.
  static void removed() =>
      _play(_removed ??= _tone(const [(660, 60), (440, 80)]));

  /// Long alarm when a line is sold below its cost (the web «بيع أقل من التكلفة» alarm).
  static void belowCost() {
    if (!enabled) return;
    if (Platform.isAndroid) {
      // Android has no sound in Flutter itself; MainActivity plays a system alarm tone.
      HapticFeedback.vibrate();
      _android.invokeMethod<void>('alarm').catchError((_) {});
      return;
    }
    _play(
      _belowCost ??= _tone(const [
        (988, 160),
        (740, 160),
        (988, 160),
        (740, 160),
        (988, 160),
        (740, 260),
      ]),
    );
  }

  static const _android = MethodChannel('waslapos/sound');

  // Kept for the app's lifetime: PlaySound reads them asynchronously.
  static Pointer<Uint8>? _added, _removed, _belowCost;

  static void _play(Pointer<Uint8>? wav) {
    if (!enabled) return;
    try {
      if (wav != null) {
        PlaySound(
          PCWSTR(wav.cast<Utf16>()),
          null,
          SND_MEMORY | SND_ASYNC | SND_NODEFAULT,
        );
      } else {
        SystemSound.play(SystemSoundType.click);
      }
    } catch (_) {
      // A missing sound device must never stop a sale.
    }
  }

  /// 16-bit mono PCM WAV of consecutive (frequency Hz, milliseconds) notes.
  static Pointer<Uint8>? _tone(List<(int, int)> notes) {
    if (!enabled || !Platform.isWindows) return null;
    const rate = 22050;
    final samples = <int>[];
    for (final (frequency, ms) in notes) {
      final count = rate * ms ~/ 1000;
      final fade = math.min(count ~/ 4, rate * 6 ~/ 1000);
      for (var i = 0; i < count; i++) {
        final edge = math.min(
          1.0,
          math.min(i, count - 1 - i) / math.max(1, fade),
        );
        samples.add(
          (math.sin(2 * math.pi * frequency * i / rate) * 9000 * edge).round(),
        );
      }
    }
    final data = samples.length * 2;
    final bytes = ByteData(44 + data);
    void text(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        bytes.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    bytes.setUint32(4, 36 + data, Endian.little);
    text(8, 'WAVE');
    text(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little); // PCM
    bytes.setUint16(22, 1, Endian.little); // mono
    bytes.setUint32(24, rate, Endian.little);
    bytes.setUint32(28, rate * 2, Endian.little);
    bytes.setUint16(32, 2, Endian.little);
    bytes.setUint16(34, 16, Endian.little);
    text(36, 'data');
    bytes.setUint32(40, data, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      bytes.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    final native = calloc<Uint8>(bytes.lengthInBytes);
    native
        .asTypedList(bytes.lengthInBytes)
        .setAll(0, bytes.buffer.asUint8List());
    return native;
  }
}
