import 'package:flutter/services.dart';

/// Moves the app window between displays so presentations can run on an
/// external monitor/TV (the web app opened a second window; this native
/// build moves the single window instead).
///
/// macOS: native Swift channel (NSScreen/NSWindow). Windows/Linux: no
/// channel yet — calls are no-ops there.
class DisplayService {
  DisplayService._();

  static const MethodChannel _channel =
      MethodChannel('com.worshiplyrics/display');

  /// Center the window on a non-primary (external) display. No-op when
  /// only one display is attached or the platform lacks the channel.
  static Future<void> moveToExternalDisplay() async {
    try {
      await _channel.invokeMethod<bool>('moveToExternal');
    } catch (_) {
      // Missing plugin (Windows/Linux) or single display — stay put.
    }
  }

  /// Return the window to the primary display (used when leaving
  /// presentation mode).
  static Future<void> moveToPrimaryDisplay() async {
    try {
      await _channel.invokeMethod<bool>('moveToPrimary');
    } catch (_) {}
  }

  /// Move to the external display AND enter native fullscreen there, so a
  /// presentation fills the monitor.
  static Future<void> presentOnExternalDisplay() async {
    try {
      await _channel.invokeMethod<bool>('presentOnExternal');
    } catch (_) {}
  }

  /// Leave native fullscreen and return to the primary display.
  static Future<void> exitPresentation() async {
    try {
      await _channel.invokeMethod<bool>('exitPresentation');
    } catch (_) {}
  }
}
