import 'package:flutter/services.dart';

/// Main-window sizing control (macOS native channel).
///
/// Used by the auth gate: when signed out the app shows a small window with
/// just the sign-in card; after sign-in the window returns to the default
/// desktop size. On platforms without the channel the calls are no-ops and
/// the window simply stays at its default size.
class AppWindow {
  AppWindow._();

  static const MethodChannel _channel =
      MethodChannel('com.worshiplyrics/window');

  /// Default desktop window size (matches MainFlutterWindow).
  static const double defaultWidth = 1440;
  static const double defaultHeight = 900;

  /// Small auth-gate window size (fits the sign-in card).
  static const double authWidth = 460;
  static const double authHeight = 640;

  static Future<void> resize(double width, double height) async {
    try {
      await _channel.invokeMethod<bool>('resize', {
        'width': width,
        'height': height,
      });
    } catch (_) {
      // No channel on this platform — keep the default window size.
    }
  }

  static Future<void> showAuthSize() => resize(authWidth, authHeight);

  static Future<void> showDefaultSize() => resize(defaultWidth, defaultHeight);
}
