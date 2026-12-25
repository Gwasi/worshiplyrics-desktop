import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_log.dart';

/// One progressive (HTTP/HTTPS) format from `yt-dlp --dump-single-json`.
class YtdlpFormat {
  const YtdlpFormat({
    required this.formatId,
    required this.url,
    required this.headers,
    required this.ext,
    required this.vcodec,
    required this.acodec,
    required this.height,
    required this.tbr,
    required this.abr,
  });

  final String formatId;
  final Uri url;

  /// Headers yt-dlp says googlevideo expects (User-Agent, Accept, …).
  /// Without them some stream URLs answer 403 even for a tiny range request.
  final Map<String, String> headers;

  final String ext;
  final String? vcodec;
  final String? acodec;
  final int? height;

  /// Video bitrate estimate (kbit/s) and audio bitrate (kbit/s).
  final double? tbr;
  final double? abr;

  bool get hasVideo => vcodec != null && vcodec != 'none';
  bool get hasAudio => acodec != null && acodec != 'none';
  bool get isMp4 => ext == 'mp4' || ext == 'm4a';
  bool get isAvc => (vcodec ?? '').startsWith('avc1');
  bool get isM4a => ext == 'm4a' || (acodec ?? '').startsWith('mp4a');

  double get bitrate => tbr ?? abr ?? 0;

  String describe() {
    final parts = <String>[formatId];
    if (height != null) parts.add('${height}p');
    final codec = hasVideo ? vcodec : acodec;
    if (codec != null) parts.add(codec);
    if (ext.isNotEmpty) parts.add(ext);
    if (bitrate > 0) parts.add('${bitrate.toStringAsFixed(0)}k');
    return parts.join(' ');
  }
}

/// Streams selected from one yt-dlp JSON dump.
class YtdlpStreams {
  const YtdlpStreams({
    this.muxed,
    this.videoOnly,
    this.audioOnly,
    this.audioAlternatives = const [],
    this.formatCount = 0,
  });

  final YtdlpFormat? muxed;
  final YtdlpFormat? videoOnly;
  final YtdlpFormat? audioOnly;
  final List<YtdlpFormat> audioAlternatives;
  final int formatCount;

  static const empty = YtdlpStreams();

  bool get isEmpty => muxed == null && videoOnly == null && audioOnly == null;
}

/// YouTube extraction through the bundled `yt-dlp.exe` (Windows).
///
/// This mirrors what VLC 4 does (`modules/demux/ytdl.c`): ask yt-dlp for the
/// video's JSON (`--flat-playlist --dump-single-json`), pick a format, then
/// hand the stream URL and yt-dlp's `http_headers` to the player. yt-dlp
/// maintains its own rotation of YouTube clients and JS-challenge handling,
/// so it is a fallback for when the in-app extractor is bot-checked.
class YtdlpExtractor {
  YtdlpExtractor._();

  /// yt-dlp.exe is installed next to WorshipLyrics.exe by the Windows
  /// installers (CI pins release 2026.12.12 with SHA-256 checks).
  /// WL_YTDLP_PATH overrides the binary for local diagnostics.
  static String? executablePath() {
    final override = Platform.environment['WL_YTDLP_PATH']?.trim();
    if (override != null && override.isNotEmpty) return override;
    if (!Platform.isWindows) return null;
    final sep = Platform.pathSeparator;
    return '${File(Platform.resolvedExecutable).parent.path}$sep'
        'yt-dlp.exe';
  }

  /// Runs yt-dlp for [videoId]. Returns null on any failure (missing binary,
  /// timeout, non-zero exit, unparseable output or no usable formats).
  static Future<YtdlpStreams?> extract(
    String videoId, {
    String? executable,
    Duration timeout = const Duration(seconds: 18),
  }) async {
    final path = executable ?? executablePath();
    if (path == null) return null;
    if (!await File(path).exists()) {
      appLog('$videoId ytdlp unavailable: $path not found');
      return null;
    }
    final sw = Stopwatch()..start();
    appLog('$videoId ytdlp start ($path)');
    Process? process;
    try {
      process = await Process.start(
        path,
        [
          '--ignore-config',
          '--no-cache-dir',
          '--no-playlist',
          '--skip-download',
          '--flat-playlist',
          '--dump-single-json',
          '--no-warnings',
          '--encoding',
          'utf-8',
          '--',
          'https://www.youtube.com/watch?v=$videoId',
        ],
        runInShell: false,
      );
      final outFuture = process.stdout.fold<List<int>>(
        <int>[],
        (buffer, chunk) => buffer..addAll(chunk),
      );
      final errFuture = process.stderr.transform(utf8.decoder).join();
      int code;
      try {
        code = await process.exitCode.timeout(timeout);
      } on TimeoutException {
        process.kill();
        unawaited(outFuture.then<void>((_) {}, onError: (Object _) {}));
        unawaited(errFuture.then<void>((_) {}, onError: (Object _) {}));
        appLog(
          '$videoId ytdlp timed out after ${timeout.inSeconds}s '
          '(${sw.elapsedMilliseconds} ms)',
        );
        return null;
      }
      final bytes = await outFuture;
      final errText = await errFuture;
      final text = utf8.decode(bytes, allowMalformed: true);
      if (code != 0) {
        appLog(
          '$videoId ytdlp failed (exit $code, ${sw.elapsedMilliseconds} ms): '
          '${_errorLine(errText)}',
        );
        return null;
      }
      final streams = parseJson(text);
      if (streams.isEmpty) {
        appLog(
          '$videoId ytdlp no usable streams '
          '(${sw.elapsedMilliseconds} ms, ${streams.formatCount} formats)',
        );
        return null;
      }
      appLog(
        '$videoId ytdlp ok (${sw.elapsedMilliseconds} ms, '
        '${streams.formatCount} formats): '
        'muxed=${streams.muxed?.describe() ?? 'none'} | '
        'video=${streams.videoOnly?.describe() ?? 'none'} | '
        'audio=${streams.audioOnly?.describe() ?? 'none'}',
      );
      return streams;
    } catch (e) {
      appLog(
        '$videoId ytdlp error (${sw.elapsedMilliseconds} ms) '
        '${e.runtimeType}: $e',
      );
      return null;
    }
  }

  static String _errorLine(String stderrText) {
    final lines = stderrText
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return 'no error output';
    final error = lines.lastWhere(
      (l) => l.contains('ERROR:'),
      orElse: () => lines.last,
    );
    return error.length > 400 ? '${error.substring(0, 400)}…' : error;
  }

  /// Selects muxed, video-only (H.264/MP4 preferred) and audio-only
  /// (M4A/AAC preferred) progressive HTTPS formats from a yt-dlp JSON dump.
  static YtdlpStreams parseJson(String jsonText) {
    final Object? root;
    try {
      root = jsonDecode(jsonText);
    } on FormatException {
      return YtdlpStreams.empty;
    }
    if (root is! Map<String, dynamic>) return YtdlpStreams.empty;
    final rawFormats = root['formats'];
    if (rawFormats is! List) return YtdlpStreams.empty;
    final formats = <YtdlpFormat>[];
    for (final raw in rawFormats) {
      if (raw is! Map) continue;
      final f = _format(raw);
      if (f != null) formats.add(f);
    }
    final muxed = _pickBest(
      formats.where((f) => f.hasVideo && f.hasAudio),
      _compareVideo,
    );
    final videoOnly = _pickBest(
      formats.where((f) => f.hasVideo && !f.hasAudio),
      _compareVideo,
    );
    final audio = formats.where((f) => !f.hasVideo && f.hasAudio).toList()
      ..sort(_compareAudio);
    return YtdlpStreams(
      muxed: muxed,
      videoOnly: videoOnly,
      audioOnly: audio.isEmpty ? null : audio.first,
      audioAlternatives: audio,
      formatCount: rawFormats.length,
    );
  }

  static YtdlpFormat? _pickBest(
    Iterable<YtdlpFormat> candidates,
    int Function(YtdlpFormat a, YtdlpFormat b) compare,
  ) {
    YtdlpFormat? best;
    for (final f in candidates) {
      if (best == null || compare(f, best) < 0) best = f;
    }
    return best;
  }

  static int _videoTier(YtdlpFormat f) {
    if (f.isMp4 && f.isAvc) return 0;
    if (f.isMp4) return 1;
    return 2;
  }

  /// Negative when [a] is the better video choice.
  static int _compareVideo(YtdlpFormat a, YtdlpFormat b) {
    final tier = _videoTier(a).compareTo(_videoTier(b));
    if (tier != 0) return tier;
    return b.bitrate.compareTo(a.bitrate);
  }

  static int _audioTier(YtdlpFormat f) => f.isM4a ? 0 : 1;

  /// Negative when [a] is the better audio choice (M4A/AAC first, then
  /// highest bitrate).
  static int _compareAudio(YtdlpFormat a, YtdlpFormat b) {
    final tier = _audioTier(a).compareTo(_audioTier(b));
    if (tier != 0) return tier;
    return b.bitrate.compareTo(a.bitrate);
  }

  static YtdlpFormat? _format(Map<dynamic, dynamic> raw) {
    // Only progressive HTTP(S) formats: the app's media path expects a
    // single file it can range-request (HLS/DASH manifests are skipped).
    final protocol = raw['protocol'];
    if (protocol != 'https' && protocol != 'http') return null;
    final urlText = raw['url'];
    if (urlText is! String || urlText.isEmpty) return null;
    final Uri url;
    try {
      url = Uri.parse(urlText);
    } catch (_) {
      return null;
    }
    if (url.scheme != 'https' && url.scheme != 'http') return null;
    final headers = <String, String>{};
    final rawHeaders = raw['http_headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) {
        if (key is String && value != null) headers[key] = '$value';
      });
    }
    String? asString(Object? v) => v is String ? v : null;
    int? asInt(Object? v) =>
        v is num ? v.round() : (v is String ? int.tryParse(v) : null);
    double? asDouble(Object? v) =>
        v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
    return YtdlpFormat(
      formatId: '${raw['format_id'] ?? ''}',
      url: url,
      headers: headers,
      ext: asString(raw['ext']) ?? '',
      vcodec: asString(raw['vcodec']),
      acodec: asString(raw['acodec']),
      height: asInt(raw['height']),
      tbr: asDouble(raw['tbr']),
      abr: asDouble(raw['abr']),
    );
  }
}
