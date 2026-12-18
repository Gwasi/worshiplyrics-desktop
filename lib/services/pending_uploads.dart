import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/local_db.dart';
import '../data/sync_service.dart';
import 'content_services.dart';

/// Offline image-upload queue.
///
/// When an upload fails (no network), [UploadService.pickOrQueue] parks the
/// bytes in the app documents dir and the image element keeps the LOCAL
/// FILE PATH as its url; elements render local files from disk in the
/// meantime. The "queue" is therefore the element JSON itself. This service
/// walks every synced canvases row on reconnect (registered on
/// [SyncService.onSynced] and once at startup), uploads each parked file,
/// swaps the url for the real ImgBB URL and re-syncs the row — so offline
/// images land on the server (and on every other device) once the user is
/// back online.
class PendingUploadsService {
  PendingUploadsService._();

  static bool _busy = false;

  /// True when [url] is a parked offline upload (local file, not http).
  static bool isLocalImage(String? url) {
    if (url == null || url.isEmpty || url.startsWith('http')) return false;
    try {
      return File(url).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Uploads every parked offline image found in local decks; replaces the
  /// local path with the public URL and schedules a push. Re-entrancy safe.
  static Future<void> processOnce() async {
    if (_busy) return;
    _busy = true;
    try {
      final db = LocalDb.instance;
      final upload = UploadService();
      for (final row in await db.allRows('canvases')) {
        final slidesRaw = row['slides'];
        if (slidesRaw is! List) continue;
        var changed = false;
        final slides = <Map<String, dynamic>>[];
        for (final s in slidesRaw) {
          if (s is! Map) continue;
          final smap = Map<String, dynamic>.from(s);
          final elementsRaw = smap['elements'];
          if (elementsRaw is List) {
            final elements = <dynamic>[];
            for (final e in elementsRaw) {
              if (e is! Map) {
                elements.add(e);
                continue;
              }
              final emap = Map<String, dynamic>.from(e);
              final url = emap['url'] as String?;
              if (emap['type'] == 'image' && isLocalImage(url)) {
                try {
                  final bytes = File(url!).readAsBytesSync();
                  final newUrl = await upload.uploadBytes(
                    bytes,
                    _mimeForPath(url),
                    p.basename(url),
                  );
                  emap['url'] = newUrl;
                  changed = true;
                  debugPrint('[uploads] offline image now live: $newUrl');
                } catch (e) {
                  // Still offline (or the upload failed again): keep it
                  // parked — the next sync cycle retries.
                  debugPrint('[uploads] keep parked (retry later): $e');
                }
              }
              elements.add(emap);
            }
            smap['elements'] = elements;
          }
          slides.add(smap);
        }
        if (!changed) continue;
        final id = row['id']?.toString();
        if (id == null) continue;
        await db.putMerge('canvases', id, {
          'slides': slides,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
        SyncService.instance.schedulePush();
      }
    } finally {
      _busy = false;
    }
  }

  static String _mimeForPath(String path) {
    switch (p.extension(path).toLowerCase()) {
      case '.png':
        return 'image/png';
      case '.gif':
        return 'image/gif';
      case '.webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }
}
