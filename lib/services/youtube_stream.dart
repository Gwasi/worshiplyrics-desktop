import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'app_log.dart';
import 'mpv_stream_proxy.dart';
import 'ytdlp_extractor.dart';

/// youtube_explode checks a fresh manifest by sending `HEAD` to the first
/// googlevideo URL. googlevideo answers `HEAD` with 403 even for a perfectly
/// playable stream, so the stock check rejects a good manifest and the
/// library retries for 10+ seconds before giving up. A 1-byte ranged GET
/// proves the same thing in one request (googlevideo answers it with 206).
class _RangeHeadHttpClient extends YoutubeHttpClient {
  @override
  Future<http.Response> head(Uri url, {Map<String, String>? headers}) =>
      get(url, headers: {...?headers, 'Range': 'bytes=0-0'});
}

/// Every playable URL extracted for one YouTube video, from a single manifest
/// fetch. Null fields mean YouTube did not offer that kind of stream.
class YouTubeStreams {
  const YouTubeStreams({
    this.muxed,
    this.videoOnly,
    this.audioOnly,
    this.audioAlternatives = const [],
  });

  /// Audio+video in one MP4: plays in every single-source player, with sound.
  final Uri? muxed;

  /// Adaptive video only (higher resolution than muxed, no audio) — used for
  /// muted slideshow backgrounds. H.264/MP4 is preferred so every native
  /// decoder (AVFoundation, mpv) handles it.
  final Uri? videoOnly;

  /// Adaptive audio only (muxed MP4 preferred), for lyric/feed audio.
  final Uri? audioOnly;

  /// All audio-only URLs, best/MP4 first: callers that can try each codec in
  /// turn (lyric audio) walk this list until one initializes.
  final List<Uri> audioAlternatives;

  static const empty = YouTubeStreams();

  bool get isEmpty => muxed == null && videoOnly == null && audioOnly == null;
}

/// Shared YouTube stream extraction for the native (non-webview) players.
///
/// Extraction is slow (player API + manifest validation), so:
///  - one manifest fetch per video yields muxed + video-only, instead of every
///    caller asking separately (element muxed, then element video, then …);
///  - each attempt uses a fresh HTTP client, because YouTube intermittently
///    bot-checks a keep-alive connection (`LOGIN_REQUIRED: Sign in to confirm
///    you're not a bot`) and then every retry on that same connection fails;
///  - if the in-app extractor is still bot-checked, Windows falls back to the
///    bundled yt-dlp (the extractor VLC 4 uses) and registers its stream URLs
///    with [MpvStreamProxy] so yt-dlp's required headers are sent upstream;
///  - results are memoized for [_ttl] and concurrent callers share one
///    in-flight future, so two players for the same video (presenter preview
///    + slide, editor + deck player) do a single extraction;
///  - a failed extraction is remembered briefly to avoid hammering YouTube.
class YoutubeStream {
  YoutubeStream._();

  /// Clients tried in turn. Android sdk-less is fast and needs no JS
  /// deciphering; iOS is an independent client that fetches its own visitor
  /// data. Explicit client lists are used so youtube_explode does not fall
  /// back to the TV/watch-page path, which is usually bot-checked too.
  static final List<YoutubeApiClient> _attemptClients = [
    YoutubeApiClient.androidSdkless,
    YoutubeApiClient.ios,
  ];

  static const int _maxAttempts = 5;
  static const Duration _retryDelay = Duration(milliseconds: 300);
  static const Duration _attemptTimeout = Duration(seconds: 7);
  static const Duration _attemptBudget = Duration(seconds: 30);
  static const Duration _ytdlpTimeout = Duration(seconds: 18);

  static final Map<String, YouTubeStreams> _cache = {};
  static final Map<String, DateTime> _cachedAt = {};
  static final Map<String, DateTime> _failedAt = {};
  static final Map<String, Future<YouTubeStreams>> _inflight = {};

  /// googlevideo URLs last ~6 h; stay well under that.
  static const _ttl = Duration(minutes: 110);
  static const _failTtl = Duration(seconds: 15);

  /// Flattened error text so the useful `Reason:` line of a YouTube
  /// playability error is kept in the one-line log entry.
  static String _errorSummary(Object e) {
    final flat = e.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length > 500 ? '${flat.substring(0, 500)}…' : flat;
  }

  static String _describe(StreamInfo? s) =>
      s == null
          ? 'none'
          : 'itag=${s.tag} ${s.container.name} '
              '${s is VideoStreamInfo ? "${s.videoQualityLabel} ${s.videoCodec}" : ""}';

  /// Generic over the stream subtype: `manifest.muxed` is a
  /// `List<MuxedStreamInfo>` and `audioOnly` a `List<AudioOnlyStreamInfo>`.
  /// A `List<StreamInfo>`-typed reducer throws a runtime [_TypeError] when
  /// `reduce` checks the closure against the reified element type
  /// (Dart generics are covariant), so the type parameter must follow
  /// through to `reduce`.
  static T? _best<T extends StreamInfo>(List<T> streams) {
    if (streams.isEmpty) return null;
    return streams.reduce(
      (a, b) => a.bitrate.bitsPerSecond >= b.bitrate.bitsPerSecond ? a : b,
    );
  }

  /// Resolves all playable streams for [videoId] (cached).
  static Future<YouTubeStreams> resolve(String videoId) {
    final now = DateTime.now();
    final at = _cachedAt[videoId];
    if (at != null && now.difference(at) < _ttl) {
      return Future.value(_cache[videoId]);
    }
    final failed = _failedAt[videoId];
    if (failed != null && now.difference(failed) < _failTtl) {
      return Future.value(YouTubeStreams.empty);
    }
    final pending = _inflight[videoId];
    if (pending != null) return pending;
    // Block body: `Map.remove` returns the removed future, and `whenComplete`
    // would wait on it — a self-deadlock that never resolved.
    // A stalled network must not leave players spinning forever: bound the
    // extraction and report it as a failure (players then show their
    // fallback instead of an endless loading state).
    final future = _extract(videoId)
        .timeout(_extractTimeout)
        .onError((Object? e, StackTrace? st) {
          appLog('$videoId extraction timeout/failed: $e');
          _failedAt[videoId] = DateTime.now();
          return YouTubeStreams.empty;
        })
        .whenComplete(() {
      _inflight.remove(videoId);
    });
    _inflight[videoId] = future;
    return future;
  }

  /// Hard cap for one extraction (fresh-client attempts + yt-dlp fallback).
  static const Duration _extractTimeout = Duration(seconds: 35);

  static Future<YouTubeStreams> _extract(String videoId) async {
    final sw = Stopwatch()..start();
    final deadline = DateTime.now().add(_attemptBudget);
    StreamManifest? manifest;
    YtdlpStreams? ytdlpStreams;
    Object? lastError;
    var attempt = 0;
    var ytdlpTried = false;
    var usedClient = '';
    while (manifest == null &&
        ytdlpStreams == null &&
        attempt < _maxAttempts &&
        DateTime.now().isBefore(deadline)) {
      final client = _attemptClients[attempt % _attemptClients.length];
      final label = attempt.isEven ? 'androidSdkless' : 'ios';
      final yt = YoutubeExplode(httpClient: _RangeHeadHttpClient());
      final now = DateTime.now();
      final remaining = deadline.difference(now);
      final timeout =
          remaining < _attemptTimeout ? remaining : _attemptTimeout;
      try {
        final found = await yt.videos.streams
            .getManifest(
              videoId,
              ytClients: [client],
              requireWatchPage: false,
            )
            .timeout(timeout);
        if (found.muxed.isNotEmpty ||
            found.videoOnly.isNotEmpty ||
            found.audioOnly.isNotEmpty) {
          manifest = found;
          usedClient = label;
          appLog(
            '$videoId attempt ${attempt + 1} ($label) ok '
            '(${sw.elapsedMilliseconds} ms)',
          );
        } else {
          appLog(
            '$videoId attempt ${attempt + 1} ($label) returned no streams '
            '(${sw.elapsedMilliseconds} ms)',
          );
        }
      } catch (e) {
        lastError = e;
        appLog(
          '$videoId attempt ${attempt + 1} ($label) failed '
          '(${sw.elapsedMilliseconds} ms) '
          '${e.runtimeType}: ${_errorSummary(e)}',
        );
      } finally {
        // Close the attempt's client so the next attempt opens a fresh
        // connection (YouTube bot-checks stick to a keep-alive connection).
        yt.close();
      }
      attempt++;
      if (manifest != null) break;

      // After two quick fresh-connection failures, hand extraction to the
      // bundled yt-dlp (Windows): it rotates YouTube clients on its own and
      // is the extractor VLC 4 uses.
      if (!ytdlpTried && attempt >= 2) {
        ytdlpTried = true;
        final left = deadline.difference(DateTime.now());
        if (left > const Duration(seconds: 2)) {
          final timeout = left < _ytdlpTimeout ? left : _ytdlpTimeout;
          ytdlpStreams = await YtdlpExtractor.extract(
            videoId,
            timeout: timeout,
          );
          if (ytdlpStreams != null) break;
        }
      }
      if (attempt >= _maxAttempts || !DateTime.now().isBefore(deadline)) {
        break;
      }
      await Future<void>.delayed(_retryDelay);
    }
    if (manifest == null && ytdlpStreams == null) {
      _failedAt[videoId] = DateTime.now();
      final last = lastError;
      final lastText = last == null
          ? ''
          : ' — last error: ${last.runtimeType}: ${_errorSummary(last)}';
      appLog(
        '$videoId no playable streams '
        '(${sw.elapsedMilliseconds} ms)$lastText',
      );
      return YouTubeStreams.empty;
    }

    final YouTubeStreams out;
    String summary;
    if (manifest != null) {
      final muxed = _best(manifest.muxed);
      // H.264/MP4 first (decodes everywhere); otherwise any MP4; otherwise
      // whatever adaptive video exists (webm/VP9/AV1), highest bitrate.
      final vo = manifest.videoOnly;
      final mp4 = vo.where((s) => s.container == StreamContainer.mp4).toList();
      final h264 = mp4.where((s) => s.videoCodec.startsWith('avc1')).toList();
      final videoOnly = _best(
        h264.isNotEmpty ? h264 : (mp4.isNotEmpty ? mp4 : vo),
      );
      final audio = manifest.audioOnly;
      final amp4 =
          audio.where((s) => s.container == StreamContainer.mp4).toList();
      final audioOnly = _best(amp4.isNotEmpty ? amp4 : audio);
      final rankedAudio = [
        ...amp4.toList()..sort(
          (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
        ),
        ...audio.where((s) => s.container != StreamContainer.mp4).toList()..sort(
          (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
        ),
      ];

      out = YouTubeStreams(
        muxed: muxed?.url,
        videoOnly: videoOnly?.url,
        audioOnly: audioOnly?.url,
        audioAlternatives: rankedAudio.map((s) => s.url).toList(),
      );
      summary =
          'muxed=${_describe(muxed)} | video=${_describe(videoOnly)} | '
          'audio=${_describe(audioOnly)}';
    } else {
      // yt-dlp's stream URLs need its headers and ranged requests, so
      // register them with the proxy now; callers' localUrl() then passes
      // the returned loopback URLs through unchanged.
      final y = ytdlpStreams!;
      final proxy = MpvStreamProxy.instance;
      Future<Uri?> local(YtdlpFormat? f) async {
        if (f == null) return null;
        return proxy.localUrl(f.url, headers: f.headers);
      }

      final audioAlternatives = <Uri>[];
      for (final f in y.audioAlternatives) {
        audioAlternatives.add(
          await proxy.localUrl(f.url, headers: f.headers),
        );
      }
      out = YouTubeStreams(
        muxed: await local(y.muxed),
        videoOnly: await local(y.videoOnly),
        audioOnly: await local(y.audioOnly),
        audioAlternatives: audioAlternatives,
      );
      usedClient = 'ytdlp';
      summary =
          'muxed=${y.muxed?.describe() ?? 'none'} | '
          'video=${y.videoOnly?.describe() ?? 'none'} | '
          'audio=${y.audioOnly?.describe() ?? 'none'}';
    }

    _cache[videoId] = out;
    _cachedAt[videoId] = DateTime.now();
    _failedAt.remove(videoId);
    appLog(
      '$videoId streams in ${sw.elapsedMilliseconds} ms ($usedClient): '
      '$summary',
    );
    return out;
  }

  /// Highest-quality muxed (audio+video) stream, or null when YouTube
  /// only offers adaptive streams for this video.
  static Future<Uri?> muxedStream(String videoId) async =>
      (await resolve(videoId)).muxed;

  /// Best video-only stream (no audio) — muted slideshow backgrounds.
  static Future<Uri?> videoStream(String videoId) async =>
      (await resolve(videoId)).videoOnly;

  /// Best audio-only stream (mp4/AAC preferred so native players can
  /// decode it), or null.
  static Future<Uri?> audioStream(String videoId) async =>
      (await resolve(videoId)).audioOnly;
}
