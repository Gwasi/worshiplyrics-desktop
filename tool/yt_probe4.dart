// Probe 4: every client, full exception text, for the failing videos.
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<void> main() async {
  final yt = YoutubeExplode();
  final clients = <String, YoutubeApiClient>{
    'ios': YoutubeApiClient.ios,
    'android': YoutubeApiClient.android,
    'androidVr': YoutubeApiClient.androidVr,
    'androidMusic': YoutubeApiClient.androidMusic,
    'safari': YoutubeApiClient.safari,
    'tv': YoutubeApiClient.tv,
    'tvSimplyEmbedded': YoutubeApiClient.tvSimplyEmbedded,
    'mediaConnect': YoutubeApiClient.mediaConnect,
    'mweb': YoutubeApiClient.mweb,
    'webCreator': YoutubeApiClient.webCreator,
  };
  for (final id in ['S3La-3bUjXk']) {
    for (final entry in clients.entries) {
      try {
        final manifest = await yt.videos.streamsClient.getManifest(id,
            ytClients: [entry.value], requireWatchPage: false);
        final m = manifest.muxed.isNotEmpty
            ? manifest.muxed.last
            : (manifest.videoOnly.isNotEmpty ? manifest.videoOnly.last : null);
        print('${entry.key}: OK ${m?.container} ${m?.qualityLabel}');
      } catch (e) {
        final msg = e.toString().replaceAll('\n', ' ');
        print('${entry.key}: ${msg.length > 110 ? msg.substring(0, 110) : msg}');
      }
    }
  }
  yt.close();
}
