import 'package:flutter/services.dart';

import '../state/slideshow_controller.dart';
import 'app_log.dart';

/// Drives the audience (external display) window — the second half of the
/// PowerPoint-style presentation setup:
///
///  - the main window stays put and shows [PresenterView] (mini slide +
///    controls) on the primary display;
///  - the audience window (a second FlutterEngine, created natively by
///    AppDelegate.swift on macOS and audience_window.cpp on Windows) goes
///    fullscreen on the external display and renders the actual slides.
///
/// Every SlideshowController change is pushed to the audience engine as a
/// small state message; the audience resolves content from the same local
/// cache and renders it with the shared PresentationStage.
class AudienceSession {
  AudienceSession._();

  static const MethodChannel _channel = MethodChannel(
    'com.worshiplyrics/audience',
  );

  static SlideshowController? _bound;
  static String Function()? _themeModeOf;
  static bool _active = false;

  static bool get isActive => _active;

  /// Open the audience window and start mirroring [controller] to it.
  /// [themeModeOf] is consulted on every push so the audience theme follows
  /// the operator's current light/dark setting. Re-entrant safe: calling
  /// start while a session is active just re-syncs (no double windows).
  /// Returns false when the platform cannot open an audience window (channel
  /// missing, Linux) — callers should fall back to in-app fullscreen.
  static Future<bool> start(
    SlideshowController controller, {
    required String Function() themeModeOf,
  }) async {
    if (_active && _bound == controller) {
      _themeModeOf = themeModeOf;
      _push();
      return true;
    }
    await stop();
    _themeModeOf = themeModeOf;
    _bound = controller;
    controller.addListener(_onChanged);
    _active = true;
    var opened = false;
    try {
      opened = await _channel.invokeMethod<bool>('open') ?? false;
    } catch (e) {
      // Channel missing (unsupported platform) — stay a single-window app.
      appLog('audience: open unsupported ($e)');
      opened = false;
    }
    if (!opened) {
      _active = false;
      _bound = null;
      _themeModeOf = null;
      controller.removeListener(_onChanged);
      return false;
    }
    appLog('audience: open ok');
    _push();
    return true;
  }

  static void _onChanged() => _push();

  static void _push() {
    final controller = _bound;
    if (controller == null || !_active) return;
    final entry = controller.current;
    if (entry == null) return;
    _channel
        .invokeMethod<bool>('sync', {
          'kind': entry.isDeck ? 'canvas' : 'lyric',
          'id': entry.isDeck ? entry.canvas!.id : entry.lyric.id,
          'customText': entry.customText,
          'backgroundImage': entry.backgroundImage,
          'slideIndex': controller.slideIndex,
          'themeMode': _themeModeOf?.call() ?? 'dark',
          'blackScreen': controller.blackScreen,
        })
        .catchError((_) => false);
  }

  /// Forward a transport action (`play`, `pause`, `seekTo` with
  /// [positionMs]) to the audience window's player, so the external display
  /// mirrors the presenter preview's video. No-op when no audience window is
  /// open (in-app fullscreen) or on platforms without the channel.
  static void sendVideoCommand(String action, {int? positionMs}) {
    if (!_active) return;
    _channel
        .invokeMethod<bool>('video', {
          'action': action,
          if (positionMs != null) 'positionMs': positionMs,
        })
        .catchError((_) => false);
  }

  /// Close the audience window and stop mirroring. Safe to call when no
  /// session is active.
  static Future<void> stop() async {
    _bound?.removeListener(_onChanged);
    _bound = null;
    _themeModeOf = null;
    if (!_active) return;
    _active = false;
    appLog('audience: close');
    try {
      await _channel.invokeMethod<bool>('close');
    } catch (_) {}
  }
}
