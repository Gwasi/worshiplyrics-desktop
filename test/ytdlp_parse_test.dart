import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:worship_lyrics/services/ytdlp_extractor.dart';

Map<String, dynamic> _fmt({
  required String id,
  required String ext,
  String? vcodec,
  String? acodec,
  int? height,
  double? tbr,
  double? abr,
  String protocol = 'https',
  String host = 'https://rr1---sn-test.googlevideo.com/videoplayback',
  Map<String, String> headers = const {
    'User-Agent': 'Mozilla/5.0 test',
    'Accept-Language': 'en-us,en;q=0.5',
  },
}) =>
    {
      'format_id': id,
      'url': '$host?itag=$id&clen=1234',
      'protocol': protocol,
      'ext': ext,
      'vcodec': vcodec,
      'acodec': acodec,
      'height': height,
      'tbr': tbr,
      'abr': abr,
      'http_headers': headers,
    };

void main() {
  test('parseJson picks progressive AVC1/MP4 video, M4A audio and muxed', () {
    final json = jsonEncode({
      'formats': [
        _fmt(
          id: '270',
          ext: 'mp4',
          vcodec: 'avc1.640028',
          height: 1080,
          tbr: 3401,
          protocol: 'm3u8_native',
          host: 'https://manifest.googlevideo.com/api/manifest/hls_variant',
        ),
        _fmt(
          id: '401',
          ext: 'mp4',
          vcodec: 'av01.0.12M.08',
          acodec: 'none',
          height: 2160,
          tbr: 8028,
        ),
        _fmt(
          id: '137',
          ext: 'mp4',
          vcodec: 'avc1.640028',
          acodec: 'none',
          height: 1080,
          tbr: 2528.9,
        ),
        _fmt(
          id: '136',
          ext: 'mp4',
          vcodec: 'avc1.4D401F',
          acodec: 'none',
          height: 720,
          tbr: 729.3,
        ),
        _fmt(
          id: '18',
          ext: 'mp4',
          vcodec: 'avc1.42001E',
          acodec: 'mp4a.40.2',
          height: 360,
          tbr: 578.4,
        ),
        _fmt(
          id: '139-drc',
          ext: 'm4a',
          vcodec: 'none',
          acodec: 'mp4a.40.5',
          abr: 48.8,
        ),
        _fmt(
          id: '140',
          ext: 'm4a',
          vcodec: 'none',
          acodec: 'mp4a.40.2',
          abr: 129.5,
        ),
        _fmt(
          id: '251',
          ext: 'webm',
          vcodec: 'none',
          acodec: 'opus',
          abr: 118.0,
        ),
        {
          'format_id': 'sb0',
          'url': 'https://storyboard.example/sb0',
          'protocol': 'mhtml',
          'ext': 'mhtml',
          'vcodec': 'none',
          'acodec': 'none',
        },
      ],
    });

    final streams = YtdlpExtractor.parseJson(json);
    expect(streams.isEmpty, isFalse);
    expect(streams.formatCount, 9);
    expect(streams.muxed?.formatId, '18');
    expect(streams.videoOnly?.formatId, '137');
    expect(streams.videoOnly?.height, 1080);
    expect(streams.audioOnly?.formatId, '140');
    expect(streams.audioOnly?.isM4a, isTrue);
    expect(
      streams.audioAlternatives.map((f) => f.formatId).toList(),
      ['140', '139-drc', '251'],
    );
    expect(
      streams.videoOnly?.headers['User-Agent'],
      'Mozilla/5.0 test',
    );
  });

  test('parseJson returns empty for invalid or format-less output', () {
    expect(YtdlpExtractor.parseJson('not json').isEmpty, isTrue);
    expect(YtdlpExtractor.parseJson('{}').isEmpty, isTrue);
    expect(YtdlpExtractor.parseJson('[]').isEmpty, isTrue);
  });
}
