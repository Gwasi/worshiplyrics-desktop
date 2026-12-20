import 'dart:io';

import 'package:flutter/foundation.dart';

/// Shared file logger for the native media paths.
///
/// Writes to `<temp>/worshiplyrics_videobg.log` so playback problems can be
/// inspected after the app was launched from Finder / the Start menu (no
/// attached terminal). Errors are also mirrored to the console in debug.
void appLog(String message) {
  debugPrint('[media] $message');
  try {
    final f = File('${Directory.systemTemp.path}/worshiplyrics_videobg.log');
    f.writeAsStringSync(
        '[${DateTime.now().toIso8601String()}] $message\n',
        mode: FileMode.append);
  } catch (_) {
    // Logging must never break playback.
  }
}
