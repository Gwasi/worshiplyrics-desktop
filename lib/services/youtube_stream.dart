import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'app_log.dart';

/// Shared YouTube stream extraction for the native (non-webview) players.
///
/// YouTube serves some videos as adaptive streams only (separate video-only
/// + audio-only): those cannot be played by a single-source player, so
/// callers fall back to another mechanism. Clients are tried in order
/// because availability varies per video.
class YoutubeStream {
  YoutubeStream._();

  static String _describe(StreamInfo? s) => s == null
      ? 'none'
      : 'itag=${s.tag} ${s.container.name} ${s.size} '
          '${s is VideoStreamInfo ? "${s.videoResolution.height}p" : ""}';

  static Future<StreamManifest?> _manifestWithMuxed(
      YoutubeExplode yt, String videoId) async {
    const attempts = <List<YoutubeApiClient>>[
      [],
      [YoutubeApiClient.android],
      [YoutubeApiClient.mweb],
      [YoutubeApiClient.tv],
    ];
    for (final clients in attempts) {
      final label = clients.isEmpty
          ? 'default'
          : clients.first.toString().split('.').last;
      try {
        final m = clients.isEmpty
            ? await yt.videos.streams.getManifest(videoId)
            : await yt.videos.streams
                .getManifest(videoId, ytClients: clients);
        appLog('$videoId $label: muxed=${m.muxed.length} '
            'video=${m.videoOnly.length} audio=${m.audioOnly.length}');
        if (m.muxed.isNotEmpty) return m;
      } catch (e) {
        appLog('$videoId $label: manifest failed '
            '${e.runtimeType}: ${e.toString().split("\n").first}');
        continue;
      }
    }
    return null;
  }

  /// Generic over the stream subtype: `manifest.muxed` is a
  /// `List<MuxedStreamInfo>` and `audioOnly` a `List<AudioOnlyStreamInfo>`.
  /// A `List<StreamInfo>`-typed reducer throws a runtime [_TypeError] when
  /// `reduce` checks the closure against the reified element type
  /// (Dart generics are covariant), so the type parameter must follow
  /// through to `reduce`.
  static T? _best<T extends StreamInfo>(List<T> streams) {
    if (streams.isEmpty) return null;
    return streams.reduce((a, b) =>
        a.bitrate.bitsPerSecond >= b.bitrate.bitsPerSecond ? a : b);
  }

  /// Best video-only stream (no audio) — used for muted slideshow
  /// backgrounds: higher resolution than the muxed formats and no audio
  /// device involvement. MP4/H.264 is preferred because every native
  /// decoder (AVFoundation, mpv) handles it.
  static Future<Uri?> videoStream(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await yt.videos.streams.getManifest(videoId);
      final video = manifest.videoOnly;
      if (video.isEmpty) {
        appLog('$videoId video-only: no adaptive video streams');
        return null;
      }
      final mp4 =
          video.where((s) => s.container == StreamContainer.mp4).toList();
      final chosen = _best(mp4.isNotEmpty ? mp4 : video);
      appLog('$videoId video-only: picked ${_describe(chosen)}');
      return chosen?.url;
    } catch (e) {
      appLog('$videoId video-only: failed '
          '${e.runtimeType}: ${e.toString().split("\n").first}');
      return null;
    } finally {
      yt.close();
    }
  }

  /// Highest-quality muxed (audio+video) stream, or null when YouTube
  /// only offers adaptive streams for this video.
  static Future<Uri?> muxedStream(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await _manifestWithMuxed(yt, videoId);
      final muxed = manifest?.muxed;
      if (muxed == null || muxed.isEmpty) return null;
      final chosen = _best(muxed);
      appLog('$videoId muxed: picked ${_describe(chosen)}');
      return chosen?.url;
    } catch (e) {
      appLog('$videoId muxed: failed '
          '${e.runtimeType}: ${e.toString().split("\n").first}');
      return null;
    } finally {
      yt.close();
    }
  }

  /// Best audio-only stream (mp4/AAC preferred so native players can
  /// decode it), or null.
  static Future<Uri?> audioStream(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await yt.videos.streams.getManifest(videoId);
      final audio = manifest.audioOnly;
      final mp4 = audio
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      final chosen = _best(mp4.isNotEmpty ? mp4 : audio);
      appLog('$videoId audio-only: picked ${_describe(chosen)}');
      return chosen?.url;
    } catch (e) {
      appLog('$videoId audio-only: failed '
          '${e.runtimeType}: ${e.toString().split("\n").first}');
      return null;
    } finally {
      yt.close();
    }
  }
}
