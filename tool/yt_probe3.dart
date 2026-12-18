// Probe 3: multi-client manifest extraction without the watch page.
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<void> main() async {
  final yt = YoutubeExplode();
  for (final id in ['S3La-3bUjXk', '5wcR86B3tkk', 'dQw4w9WgXcQ']) {
    StreamInfo? pick;
    for (final clients in <List<YoutubeApiClient>>[
      [YoutubeApiClient.android, YoutubeApiClient.ios],
      [YoutubeApiClient.tv],
      [YoutubeApiClient.mweb, YoutubeApiClient.safari],
    ]) {
      try {
        final manifest = await yt.videos.streamsClient
            .getManifest(id, ytClients: clients, requireWatchPage: false);
        final m = manifest.muxed.isNotEmpty
            ? manifest.muxed.last
            : (manifest.videoOnly.isNotEmpty ? manifest.videoOnly.last : null);
        if (m != null) {
          pick = m;
          print('$id OK via $clients: ${m.container}');
          break;
        }
      } catch (e) {
        print('$id client $clients failed: ${e.toString().substring(0, 40)}');
      }
    }
    if (pick == null) print('$id: NO STREAMS');
  }
  yt.close();
}
