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

  static StreamInfo? _best(List<StreamInfo> streams) {
    if (streams.isEmpty) return null;
    return streams.reduce((a, b) =>
        a.bitrate.bitsPerSecond >= b.bitrate.bitsPerSecond ? a : b);
  }

  /// Highest-quality muxed (audio+video) stream, or null when YouTube
  /// only offers adaptive streams for this video.
  static Future<Uri?> muxedStream(String videoId) async {
    final yt = YoutubeExplode();
    try {
      final manifest = await _manifestWithMuxed(yt, videoId);
      return _best(manifest?.muxed ?? const [])?.url;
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
