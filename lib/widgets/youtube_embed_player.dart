import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/youtube_stream.dart';

/// Fallback YouTube player for videos YouTube only exposes as adaptive
/// streams (video-only + audio-only, no muxed stream) — those cannot be
/// played by video_player, which accepts a single source.
///
/// Uses the same dedicated YouTube player layer as the slide-background
/// layer (loopback-served YouTube IFrame API page inside InAppWebView —
/// the app's one approved webview mechanism), but the sound ON / controls
/// ON variant ([youtube_player.html]) so a video can be watched in-feed.
class YouTubeEmbedPlayer extends StatefulWidget {
  const YouTubeEmbedPlayer({
    super.key,
    required this.videoId,
    this.expand = false,
  });

  final String videoId;

  /// Fill the parent instead of forcing a 16:9 box (used when the player is
  /// a slide element whose box is already sized).
  final bool expand;

  @override
  State<YouTubeEmbedPlayer> createState() => _YouTubeEmbedPlayerState();
}

class _YouTubeEmbedPlayerState extends State<YouTubeEmbedPlayer> {
  // Windows/Linux: play the extracted muxed stream natively (mpv) instead
  // of the macOS-only webview layer.
  Player? _mp;
  VideoController? _mpVideo;

  Widget _externalCard() {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: OutlinedButton(
          onPressed: () => launchUrl(
            Uri.parse('https://www.youtube.com/watch?v=${widget.videoId}'),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('Open in YouTube'),
        ),
      ),
    );
  }

  HttpServer? _server;
  String? _url;
  bool _serverChecked = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows || Platform.isLinux) {
      _tryNative();
    } else {
      _startServer();
    }
  }

  Future<void> _tryNative() async {
    final url = await YoutubeStream.muxedStream(widget.videoId);
    if (url == null || !mounted) return;
    try {
      final p = Player();
      _mp = p;
      _mpVideo = VideoController(p);
      await p.open(Media(url.toString()), play: true);
      if (mounted) setState(() {});
    } catch (_) {
      _mp?.dispose();
      _mp = null;
    }
  }

  @override
  void dispose() {
    _mp?.dispose();
    _server?.close(force: true);
    super.dispose();
  }

  Future<void> _startServer() async {
    try {
      // Cross-platform asset access (works on macOS/Windows/Linux).
      final html = await rootBundle.loadString('assets/web/youtube_player.html');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen((req) async {
        req.response.headers.contentType = ContentType.html;
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        req.response.write(html);
        await req.response.close();
      });
      if (mounted) {
        setState(() => _url =
            'http://127.0.0.1:${server.port}/player?v=${widget.videoId}');
      }
    } catch (e) {
      debugPrint('[news yt embed] server failed: $e');
    } finally {
      if (mounted) setState(() => _serverChecked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isMacOS) {
      // flutter_inappwebview has no Windows/Linux implementation: play
      // natively (mpv) when a muxed stream exists, else the escape hatch.
      if (_mp != null && _mpVideo != null) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Video(controller: _mpVideo!, fit: BoxFit.contain),
          ),
        );
      }
      return _externalCard();
    }
    final url = _url;
    final stack = Stack(
          fit: StackFit.expand,
          children: [
            if (url != null)
              InAppWebView(
                initialUrlRequest: URLRequest(url: WebUri(url)),
              )
            else if (_serverChecked)
              // Server could not start: offer the external escape hatch.
              _externalCard()
            else
              const ColoredBox(
                color: Colors.black,
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            // Always-available escape hatch.
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.open_in_new,
                      color: Colors.white, size: 16),
                  tooltip: 'Open in YouTube',
                  onPressed: () => launchUrl(
                    Uri.parse(
                        'https://www.youtube.com/watch?v=${widget.videoId}'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ),
          ],
        );
    if (widget.expand) return stack;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(aspectRatio: 16 / 9, child: stack),
    );
  }
}
