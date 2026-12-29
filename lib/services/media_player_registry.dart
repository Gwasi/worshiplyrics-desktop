import 'dart:async';
import 'dart:ffi' show nullptr;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'app_log.dart';

/// Tracks every live media_kit [Player] in this isolate so the app can tear
/// them down before the Flutter engine shuts down.
///
/// media_kit registers a `NativeCallable.listener` wakeup callback with
/// libmpv. If libmpv logs/notifies from one of its worker threads while the
/// Dart isolate is already shutting down, Flutter aborts the process inside
/// `DLRT_GetFfiCallbackMetadata`. Disposing players clears that callback
/// first, so quit must wait for cleanup before letting the engine go away.
class MediaPlayerRegistry {
  MediaPlayerRegistry._();

  /// Native (macOS AppDelegate) → Dart request to release media before exit.
  static const MethodChannel _channel = MethodChannel(
    'com.worshiplyrics/app_lifecycle',
  );

  static final Set<Player> _live = <Player>{};
  static final Map<Player, Future<void>> _closing = <Player, Future<void>>{};
  static final Expando<bool> _disposed = Expando<bool>('mediaPlayerDisposed');

  static bool _shuttingDown = false;
  static Future<void>? _shutdown;

  /// How long quit waits for graceful [Player.dispose] calls before detaching
  /// the remaining libmpv wakeup callbacks directly.
  static const Duration _disposeTimeout = Duration(milliseconds: 1500);

  static bool get isShuttingDown => _shuttingDown;

  /// Installs the native exit-cleanup handler for this isolate. Called once
  /// from both `main` and `audienceMain` (each engine has its own isolate).
  static void installQuitHandler() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'disposeMedia') {
        await disposeAll();
        return true;
      }
      return null;
    });
  }

  /// Creates a tracked [Player]. Throws once shutdown cleanup has started so
  /// late async work cannot register a fresh libmpv instance mid-teardown.
  static Player create() {
    if (_shuttingDown) {
      throw StateError('Media playback is shutting down');
    }
    final player = Player();
    _live.add(player);
    return player;
  }

  /// Disposes [player] once, even if widget `dispose()` and app shutdown race.
  /// Errors are swallowed: a player that is already gone must not break
  /// teardown of the widget tree or the app.
  static Future<void> dispose(Player? player) {
    if (player == null) return Future<void>.value();
    final inFlight = _closing[player];
    if (inFlight != null) return inFlight;
    _live.remove(player);
    if (_disposed[player] == true) return Future<void>.value();
    final future = _disposeOne(player).whenComplete(() {
      _disposed[player] = true;
      _closing.remove(player);
    });
    _closing[player] = future;
    return future;
  }

  static Future<void> _disposeOne(Player player) async {
    try {
      await player.dispose();
    } catch (e) {
      debugPrint('[media] player dispose failed: $e');
    }
  }

  /// Disposes every live (and still-closing) player in this isolate. Idempotent;
  /// later calls share the first cleanup future.
  static Future<void> disposeAll() {
    _shuttingDown = true;
    return _shutdown ??= _disposeAll();
  }

  static Future<void> _disposeAll() async {
    final players = <Player>{
      ..._live,
      ..._closing.keys,
    }.toList(growable: false);
    appLog(
      'shutdown: media dispose requested (${players.length} live player(s))',
    );
    if (players.isEmpty) return;
    try {
      await Future.wait([
        for (final p in players) dispose(p),
      ]).timeout(_disposeTimeout);
      appLog('shutdown: media cleanup complete (${players.length} player(s))');
    } on TimeoutException {
      // Last-resort safety: if a player's async dispose is stuck (for
      // example waiting for a video output that will never finish), clear
      // libmpv's wakeup callback synchronously so its worker threads can no
      // longer call into this isolate while the engine tears down.
      var detached = 0;
      for (final p in players) {
        if (_disposed[p] == true) continue;
        if (_clearWakeupCallback(p)) detached++;
      }
      appLog(
        'shutdown: media dispose timed out after '
        '${_disposeTimeout.inMilliseconds}ms; detached wakeup callback '
        'for $detached/${players.length} player(s)',
      );
    }
  }

  /// Detaches libmpv's native wakeup callback without waiting for media_kit's
  /// full asynchronous dispose. The callback trampoline is owned by media_kit;
  /// removing the native reference prevents any new invocation after the Dart
  /// isolate starts shutting down.
  static bool _clearWakeupCallback(Player player) {
    final platform = player.platform;
    if (platform is! NativePlayer) return false;
    final ctx = platform.ctx;
    if (ctx == nullptr) return false;
    try {
      platform.mpv.mpv_set_wakeup_callback(ctx, nullptr, nullptr);
      return true;
    } catch (e) {
      debugPrint('[media] failed to clear mpv wakeup callback: $e');
      return false;
    }
  }
}
