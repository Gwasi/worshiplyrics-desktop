import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_log.dart';
import '../services/media_player_registry.dart';
import '../services/mpv_setup.dart';
import '../services/mpv_stream_proxy.dart';
import '../services/youtube_stream.dart';

/// Live state reported by the embedded YouTube IFrame player.
@immutable
class YouTubeEmbedStatus {
  const YouTubeEmbedStatus({
    this.ready = false,
    this.playing = false,
    this.muted = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  final bool ready;
  final bool playing;
  final bool muted;
  final Duration position;
  final Duration duration;

  @override
  bool operator ==(Object other) =>
      other is YouTubeEmbedStatus &&
      other.ready == ready &&
      other.playing == playing &&
      other.muted == muted &&
      other.position == position &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(ready, playing, muted, position, duration);
}

/// Transport handle for a [YouTubeEmbedPlayer]: lets the presenter view and
/// keyboard shortcuts play/pause, seek, mute and read the position of the
/// IFrame player — the fallback used when a YouTube element has no muxed
/// stream for the native player.
class YouTubeEmbedController {
  _YouTubeEmbedPlayerState? _attached;
  final ValueNotifier<YouTubeEmbedStatus> status = ValueNotifier(
    const YouTubeEmbedStatus(),
  );

  Future<void> _run(String js) async {
    final state = _attached;
    if (state == null) return;
    await state._exec('if (window.wlYt) { $js; }');
  }

  Future<void> play() => _run('wlYt.play()');
  Future<void> pause() => _run('wlYt.pause()');
  Future<void> togglePlay() => _run('wlYt.toggle()');

  Future<void> seekTo(Duration position) =>
      _run('wlYt.seekTo(${position.inMilliseconds / 1000})');

  Future<void> seekBy(Duration delta) =>
      _run('wlYt.seekBy(${delta.inMilliseconds / 1000})');

  Future<void> setMuted(bool muted) => _run('wlYt.setMuted($muted)');
}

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
    this.controller,
  });

  final String videoId;

  /// Fill the parent instead of forcing a 16:9 box (used when the player is
  /// a slide element whose box is already sized).
  final bool expand;

  /// Optional external transport (presenter view / element controls). When
  /// set, the player's state is polled from the page and the controller can
  /// drive it from outside the webview.
  final YouTubeEmbedController? controller;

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
          onPressed:
              () => launchUrl(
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

  InAppWebViewController? _web;
  Timer? _pollTimer;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    widget.controller?._attached = this;
    if (Platform.isWindows || Platform.isLinux) {
      _tryNative();
    } else {
      _startServer();
    }
    if (widget.controller != null) {
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 350),
        (_) => _poll(),
      );
    }
  }

  @override
  void didUpdateWidget(covariant YouTubeEmbedPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._attached == this) {
        oldWidget.controller?._attached = null;
      }
      widget.controller?._attached = this;
    }
  }

  /// Hard cap for one mpv open (network streams can stall mid-connect).
  static const Duration _openTimeout = Duration(seconds: 20);

  Future<void> _tryNative() async {
    final url = await YoutubeStream.muxedStream(widget.videoId);
    if (url == null || !mounted) return;
    final localUrl = await MpvStreamProxy.instance.localUrl(url);
    if (!mounted) return;
    try {
      final p = MediaPlayerRegistry.create();
      _mp = p;
      _mpVideo = VideoController(p);
      await configureMpvTls(p);
      await p
          .open(Media(localUrl.toString()), play: true)
          .timeout(_openTimeout);
      if (mounted) setState(() {});
    } catch (_) {
      MediaPlayerRegistry.dispose(_mp);
      _mp = null;
    }
  }

  @override
  void dispose() {
    if (widget.controller?._attached == this) {
      widget.controller?._attached = null;
    }
    _pollTimer?.cancel();
    MediaPlayerRegistry.dispose(_mp);
    _mp = null;
    _server?.close(force: true);
    super.dispose();
  }

  Future<void> _exec(String js) async {
    final web = _web;
    if (web == null) return;
    try {
      await web.evaluateJavascript(source: js);
    } catch (_) {
      // Page still loading / webview gone — next action or poll retries.
    }
  }

  Future<void> _poll() async {
    final ctrl = widget.controller;
    final web = _web;
    if (ctrl == null || web == null || _polling) return;
    _polling = true;
    try {
      final raw = await web.evaluateJavascript(
        source: 'window.wlYt ? wlYt.status() : null',
      );
      if (!mounted) return;
      dynamic data = raw;
      if (raw is String) {
        try {
          data = jsonDecode(raw);
        } catch (_) {
          data = null;
        }
      }
      if (data is Map) {
        final ok = data['ok'] == true;
        final next = YouTubeEmbedStatus(
          ready: ok,
          playing: data['playing'] == true,
          muted: data['muted'] == true,
          position: Duration(
            milliseconds: (data['position'] as num?)?.round() ?? 0,
          ),
          duration: Duration(
            milliseconds: (data['duration'] as num?)?.round() ?? 0,
          ),
        );
        if (next != ctrl.status.value) {
          if (next.ready != ctrl.status.value.ready) {
            appLog(
              'embed ${widget.videoId}: controls '
              '${next.ready ? "ready" : "not ready"} '
              '(duration=${next.duration.inMilliseconds} ms)',
            );
          }
          ctrl.status.value = next;
        }
      }
    } catch (_) {
      // Bridge not ready yet.
    } finally {
      _polling = false;
    }
  }

  Future<void> _startServer() async {
    try {
      // Cross-platform asset access (works on macOS/Windows/Linux).
      final html = await rootBundle.loadString(
        'assets/web/youtube_player.html',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen((req) async {
        req.response.headers.contentType = ContentType.html;
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        req.response.write(html);
        await req.response.close();
      });
      if (mounted) {
        setState(
          () =>
              _url =
                  'http://127.0.0.1:${server.port}/player?v=${widget.videoId}',
        );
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
            initialSettings: InAppWebViewSettings(
              // The presenter view / element transport drives playback from
              // Dart, which is not a DOM gesture — let the player start.
              mediaPlaybackRequiresUserGesture: false,
            ),
            onWebViewCreated: (controller) => _web = controller,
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
              icon: const Icon(
                Icons.open_in_new,
                color: Colors.white,
                size: 16,
              ),
              tooltip: 'Open in YouTube',
              onPressed:
                  () => launchUrl(
                    Uri.parse(
                      'https://www.youtube.com/watch?v=${widget.videoId}',
                    ),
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
