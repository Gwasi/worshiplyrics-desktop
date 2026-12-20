import 'dart:io' show Platform;

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Shared persistent disk cache for every network image in the app.
///
/// flutter_cache_manager's default index uses sqflite, which has no
/// Windows/Linux implementation: there the default cache cannot open its
/// database, so nothing persisted and every launch re-downloaded every
/// image. A JSON-backed index is pure Dart and works on all desktop targets;
/// a 90-day stale period and 1000-object cap keep a deck's images on disk
/// for repeat shows.
class AppImageCache {
  AppImageCache._();

  static const _key = 'worshiplyrics_images';

  static final Set<String> _warming = {};

  static final CacheManager instance = CacheManager(
    Platform.isWindows || Platform.isLinux
        ? Config(
            _key,
            stalePeriod: const Duration(days: 90),
            maxNrOfCacheObjects: 1000,
            repo: JsonCacheInfoRepository(databaseName: _key),
          )
        : Config(
            _key,
            stalePeriod: const Duration(days: 90),
            maxNrOfCacheObjects: 1000,
          ),
  );

  /// Fire-and-forget warm-up of the disk cache for images that are about to
  /// be shown (e.g. the next slide). Deduplicated per URL and silent on
  /// failure — prefetching must never interfere with what is on screen.
  static void prefetch(Iterable<String> urls) {
    for (final url in urls) {
      if (!(url.startsWith('http://') || url.startsWith('https://'))) {
        continue;
      }
      if (!_warming.add(url)) continue;
      _warm(url);
    }
  }

  static Future<void> _warm(String url) async {
    try {
      final info = await instance.getFileFromCache(url);
      if (info != null) return; // already on disk
      await instance.downloadFile(url);
    } catch (_) {
      // Allow a later retry; prefetch must never interfere with on-screen
      // loading.
      _warming.remove(url);
    }
  }
}
