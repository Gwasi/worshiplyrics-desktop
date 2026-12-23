import 'dart:io' show Platform;

import 'package:media_kit/media_kit.dart';

import '../core/tls_roots.dart';
import 'app_log.dart';

/// Points libmpv's HTTPS stack at the bundled CA bundle on Windows.
///
/// media_kit never sets mpv's `--tls-ca-file`, and FFmpeg's TLS backends on
/// Windows (mbedtls in the x64 libmpv, OpenSSL in the arm64 libmpv) do not
/// load any system CA store by default. Without this option every HTTPS
/// stream fails at once with `stream: Failed to open https://...` and
/// `videoParams` stays empty, so players fall back to thumbnails/silence.
///
/// mpv exposes options as properties, so `setProperty('tls-ca-file', ...)`
/// updates the runtime option before the stream is opened.
Future<void> configureMpvTls(Player player) async {
  if (!Platform.isWindows) return;
  final caPath = bundledCaFilePath?.replaceAll('\\', '/');
  if (caPath == null) return;
  try {
    final dynamic platform = player.platform;
    await platform.setProperty('tls-ca-file', caPath);
  } catch (e) {
    appLog('mpv tls-ca-file failed: $e');
  }
}
