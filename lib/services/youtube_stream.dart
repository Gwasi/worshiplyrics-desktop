import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Shared YouTube stream extraction for the native (non-webview) players.
///
/// YouTube serves some videos as adaptive streams only (separate video-only
/// + audio-only): those cannot be played by a single-source player, so
/// callers fall back to another mechanism. Clients are tried in order
/// because muxed availability varies per client.
class YoutubeStream {
  YoutubeStream._();

  static Future<StreamManifest?> _manifestWithMuxed(
      YoutubeExplode yt, String videoId) async {
    const attempts = <List<YoutubeApiClient>>[
      [],
      [YoutubeApiClient.android],
      [YoutubeApiClient.mweb],
      [YoutubeApiClient.tv],
    ];
    for (final clients in attempts) {
      try {
        final m = clients.isEmpty
            ? await yt.videos.streams.getManifest(videoId)
            : await yt.videos.streams
                .getManifest(videoId, ytClients: clients);
        if (m.muxed.isNotEmpty) return m;
      } catch (_) {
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
  /// device involvement. MP4/H.264 is preferred because every Windows
  /// hardware decoder handles it.
  static Future<Uri?> videoStream(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await yt.videos.streams.getManifest(videoId);
      final video = manifest.videoOnly;
      if (video.isEmpty) return null;
      final mp4 =
          video.where((s) => s.container == StreamContainer.mp4).toList();
      return _best(mp4.isNotEmpty ? mp4 : video)?.url;
    } catch (_) {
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
      return _best(muxed)?.url;
    } catch (_) {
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
      return _best(mp4.isNotEmpty ? mp4 : audio)?.url;
    } catch (_) {
      return null;
    } finally {
      yt.close();
    }
  }
}
