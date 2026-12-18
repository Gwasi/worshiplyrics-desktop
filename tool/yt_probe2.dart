// Probe 2: reproduce the Null-Uri crash for specific videos, with stack trace.
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<void> main() async {
  final yt = YoutubeExplode();
  for (final id in ['S3La-3bUjXk', '5wcR86B3tkk', 'dQw4w9WgXcQ']) {
    try {
      final video = await yt.videos.get(id);
      final manifest = await yt.videos.streamsClient.getManifest(video.id);
      print('$id OK: muxed=${manifest.muxed.length} video=${manifest.video.length} hls=${manifest.hls.length}');
    } catch (e, st) {
      print('$id FAILED: $e');
      print(st.toString().split('\n').take(6).join('\n'));
    }
  }
  yt.close();
}
