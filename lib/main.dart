import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app.dart';
import 'core/supabase_config.dart';
import 'core/tls_roots.dart';
import 'data/local_db.dart';
import 'data/sync_service.dart';
import 'services/app_log.dart';
import 'services/media_player_registry.dart';
import 'services/pending_uploads.dart';
import 'features/slideshow/audience_main.dart';

/// Desktop platform init: sqflite has no native implementation on
/// Windows/Linux (use the FFI one), and media_kit (libmpv) backs slide video
/// backgrounds on macOS, Windows and Linux.
void initDesktopPlatformMedia() {
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    MediaKit.ensureInitialized();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initDesktopPlatformMedia();
  // macOS asks each live engine to release media_kit players before shutdown.
  if (Platform.isMacOS) MediaPlayerRegistry.installQuitHandler();
  await installBundledRootCertificates();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.publishableKey,
  );
  // Offline-first: open the local cache and start the sync engine before the
  // UI loads, so the app is usable (and complete) without a network.
  try {
    await LocalDb.instance.init();
  } catch (e) {
    // Log before dying: on Windows a missing/mis-arch sqlite3.dll shows up
    // here, and a silent crash leaves the user with a blank window.
    appLog('LocalDb init failed: $e');
    rethrow;
  }
  SyncService.instance.start();
  // Reconnect hook: swap parked offline uploads for real URLs after every
  // successful sync, plus one sweep in case we launched online.
  SyncService.instance.onSynced.add(PendingUploadsService.processOnce);
  PendingUploadsService.processOnce();
  runApp(const WorshipLyricsApp());
}

/// Secondary entry point for the audience (external display) window —
/// PowerPoint-style presentations. AppDelegate.swift creates a second
/// FlutterEngine and runs this entry point in it. Each engine has its own
/// isolate, so the backend + local cache are re-initialised here (no sync
/// engine: the audience window is read-only).
@pragma('vm:entry-point')
Future<void> audienceMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  appLog('audience: entry start (os=${Platform.operatingSystem})');
  initDesktopPlatformMedia();
  if (Platform.isMacOS) MediaPlayerRegistry.installQuitHandler();
  await installBundledRootCertificates();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.publishableKey,
  );
  await LocalDb.instance.init();
  appLog('audience: init complete');
  runApp(const AudienceApp());
}
