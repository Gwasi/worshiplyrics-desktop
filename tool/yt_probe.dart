// Probe: can we extract YouTube stream URLs natively (no webview)?
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<void> main() async {
  final yt = YoutubeExplode();
  try {
    final video = await yt.videos.get('dQw4w9WgXcQ');
    print('title: ${video.title}');
    final manifest = await yt.videos.streamsClient.getManifest(video.id);
    print('video streams: ${manifest.video.length}');
    print('muxed streams: ${manifest.muxed.length}');
    if (manifest.muxed.isNotEmpty) {
      final pick = manifest.muxed.last;
      print('muxed pick: ${pick.container}');
      print('url: ${pick.url.toString().substring(0, 60)}...');
    } else if (manifest.video.isNotEmpty) {
      final pick = manifest.video.last;
      print('video pick: ${pick.container}');
      print('url: ${pick.url.toString().substring(0, 60)}...');
    }
  } catch (e) {
    print('EXTRACTION_FAILED: $e');
  } finally {
    yt.close();
  }
}
