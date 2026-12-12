import 'package:flutter/services.dart';

/// Small bridge to MainActivity.kt: time zone, and saving/opening files
/// through Android's system file picker (Downloads, Drive, ...).
class PlatformBridge {
  static const _ch = MethodChannel('daily_tracker/platform');

  static Future<String> timeZone() async {
    try {
      return await _ch.invokeMethod<String>('timeZone') ?? 'UTC';
    } catch (_) {
      return 'UTC';
    }
  }

  /// Shows "Save to…" and writes [bytes]. Returns false if the user cancelled.
  static Future<bool> saveFile(String name, String mimeType, Uint8List bytes) async =>
      await _ch.invokeMethod<bool>('saveFile', {'name': name, 'mime': mimeType, 'bytes': bytes}) ?? false;

  /// Shows the file picker. Returns null if the user cancelled.
  static Future<Uint8List?> openFile() => _ch.invokeMethod<Uint8List>('openFile');
}
