import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../services/app_log.dart';
import '../services/mpv_setup.dart';
import '../services/mpv_stream_proxy.dart';
import '../services/youtube_stream.dart';
import '../services/image_cache.dart';

/// Native background media for slides:
///  - **YouTube URLs** play through a dedicated webview layer (the browser
///    player YouTube requires for restricted/age-gated videos). This webview
///    is used ONLY for the background video layer — the rest of the app is
///    fully native and offline-first.
///  - **Video-file URLs** (mp4/webm/mov/m4v) play via [video_player].
///  - Anything else (or a load failure, e.g. offline) shows [fallback]; for
///    YouTube the fallback is tappable and opens the video in the system
///    browser.
class VideoBackground extends StatefulWidget {
  const VideoBackground({
    super.key,
    required this.url,
    this.fallback,
    this.muted = true,
    this.loop = true,
  });

  final String url;
  final Widget? fallback;
  final bool muted;
  final bool loop;

  // Accepts watch?v= (with any leading params), youtu.be, /embed/, /shorts/,
  // /live/, /v/ and music.youtube.com — the canvas editor's parser accepts
  // Shorts links too, so this must not be stricter than it.
  static final RegExp _youtube = RegExp(
      r'(?:youtube(?:-nocookie)?\.com\/(?:watch\?(?:.*&)?v=|embed\/|shorts\/|live\/|v\/)|youtu\.be\/)([A-Za-z0-9_-]{11})');
  static final RegExp _videoFile =
      RegExp(r'\.(mp4|webm|mov|m4v)(\?.*)?$', caseSensitive: false);

  @override
  State<VideoBackground> createState() => _VideoBackgroundState();
}

class _VideoBackgroundState extends State<VideoBackground> {
  VideoPlayerController? _controller;
  // Windows/Linux: video_player has no implementation — media_kit (mpv).
  Player? _mp;
  VideoController? _mpVideo;
  String? _resolved;
  bool _failed = false;

  /// Incremented when the URL changes or the widget is disposed so a slow
  /// async resolve/open from a previous URL cannot clobber the current one.
  int _generation = 0;

  String? get _youtubeId =>
      VideoBackground._youtube.firstMatch(widget.url)?.group(1);

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant VideoBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _generation++;
      _mp?.dispose();
      _mp = null;
      _mpVideo = null;
      _controller?.dispose();
      _controller = null;
      _resolved = null;
      _failed = false;
      _resolve();
    }
  }

  /// Video-file backgrounds play natively; YouTube is handled by the webview
  /// layer in [build] and needs no resolution here.
  Future<void> _resolve() async {
    final gen = _generation;
    final ytId = _youtubeId;
    debugLog('resolve "${widget.url}" ytId=$ytId os=${Platform.operatingSystem} '
        '${Platform.operatingSystemVersion}');
    if (ytId != null) {
      if (Platform.isMacOS) {
        debugLog('macOS: YouTube handled by the webview layer');
        return;
      }
      // Windows/Linux: mpv. One extraction yields every stream: video-only
      // first (muted background, higher resolution, no audio device), muxed
      // as the fallback.
      final streams = await YoutubeStream.resolve(ytId);
      if (!mounted || gen != _generation) return;
      final url = streams.videoOnly ?? streams.muxed;
      debugLog('background stream: ${_describe(url)} '
          '(muxed=${streams.muxed != null} '
          'videoOnly=${streams.videoOnly != null})');
      if (url == null) {
        debugLog('no playable stream — showing fallback');
        if (mounted) setState(() => _failed = true);
        return;
      }
      final localUrl = await MpvStreamProxy.instance.localUrl(url);
      if (!mounted || gen != _generation) return;
      await _playWithMediaKit(localUrl, generation: gen);
      return;
    }
    final url = widget.url.trim();
    if (VideoBackground._videoFile.hasMatch(url)) {
      if (Platform.isWindows || Platform.isLinux) {
        await _playWithMediaKit(Uri.parse(url), generation: gen);
        return;
      }
      if (!mounted || gen != _generation) return;
      setState(() => _resolved = url);
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      _controller = controller;
      try {
        await controller.initialize();
        if (!mounted || gen != _generation) {
          if (_controller == controller) {
            _controller = null;
            await controller.dispose();
          }
          return;
        }
        await controller.setLooping(widget.loop);
        if (widget.muted) await controller.setVolume(0);
        await controller.play();
        debugLog('file video playing ${controller.value.size}');
        if (mounted) setState(() {});
      } catch (e) {
        if (gen == _generation) {
          debugLog('file video playback failed: $e');
          if (mounted) setState(() => _failed = true);
        }
      }
      return;
    }
    if (!mounted) return;
    setState(() => _failed = true);
  }

  static String _describe(Uri? url) => url == null
      ? 'none'
      : '${url.host} (${url.toString().length} chars)';

  Future<void> _playWithMediaKit(Uri url,
      {bool hardwareAcceleration = true, int? generation}) async {
    final gen = generation ?? _generation;
    Player? p;
    try {
      p = Player();
      _mp = p;
      _mpVideo = VideoController(
        p,
        configuration: VideoControllerConfiguration(
            enableHardwareAcceleration: hardwareAcceleration),
      );
      await configureMpvTls(p);
      p.stream.error.listen((e) => debugLog('mpv error: $e'));
      var openFailed = false;
      p.stream.log.listen((e) {
        if (e.level == 'error' || e.level == 'warn' || e.level == 'fatal') {
          debugLog('mpv ${e.level}: ${e.prefix}: ${e.text}');
          if (e.text.contains('Failed to open')) openFailed = true;
        }
      });
      if (widget.muted) await p.setVolume(0);
      if (widget.loop) await p.setPlaylistMode(PlaylistMode.loop);
      debugLog('mpv opening (hw=$hardwareAcceleration) url=$url');
      // Bound the open: a stalled stream would otherwise leave the
      // background on a blank layer forever instead of the fallback.
      await p
          .open(Media(url.toString()), play: true)
          .timeout(_openTimeout);
      debugLog('mpv open returned: playing=${p.state.playing} '
          'buffering=${p.state.buffering}');
      if (!mounted || gen != _generation || _mp != p) {
        if (_mp == p) {
          _mp = null;
          _mpVideo = null;
          await p.dispose();
        }
        return;
      }
      setState(() {});
      // Hardware decoding can fail on some Windows GPUs/VMs: the clock runs
      // but video params stay empty, so the layer renders black. Poll for
      // the first decoded frame (a slow VM/network may legitimately take a
      // while) and retry in software before falling back to the thumbnail.
      var w = p.state.videoParams.w ?? 0;
      var h = p.state.videoParams.h ?? 0;
      final sw = Stopwatch()..start();
      const maxWait = Duration(seconds: 10);
      while ((w == 0 || h == 0) && sw.elapsed < maxWait && !openFailed) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!mounted || gen != _generation || _mp != p) return;
        w = p.state.videoParams.w ?? 0;
        h = p.state.videoParams.h ?? 0;
      }
      debugLog('mpv videoParams=${w}x$h '
          'pixfmt=${p.state.videoParams.pixelformat} '
          'after ${sw.elapsedMilliseconds} ms');
      if (w == 0) {
        if (openFailed) {
          debugLog('mpv failed to open stream — showing fallback');
          if (_mp == p) {
            _mp = null;
            _mpVideo = null;
          }
          await p.dispose();
          if (mounted && gen == _generation) setState(() => _failed = true);
          return;
        }
        if (hardwareAcceleration) {
          debugLog('no video decoded with hardware acceleration — retrying software');
          if (_mp == p) {
            _mp = null;
            _mpVideo = null;
          }
          await p.dispose();
          if (!mounted || gen != _generation) return;
          await _playWithMediaKit(url,
              hardwareAcceleration: false, generation: gen);
          return;
        }
        debugLog('no video decoded in software either — showing fallback');
        if (_mp == p) {
          _mp = null;
          _mpVideo = null;
        }
        await p.dispose();
        if (mounted && gen == _generation) setState(() => _failed = true);
      }
    } catch (e, st) {
      if (gen != _generation) return; // stale attempt after slide switch
      debugLog('media_kit background failed: $e\n$st');
      await p?.dispose();
      if (_mp == p) {
        _mp = null;
        _mpVideo = null;
      }
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Hard cap for one mpv open (network streams can stall mid-connect).
  static const Duration _openTimeout = Duration(seconds: 20);

  @override
  void dispose() {
    _generation++;
    _mp?.dispose();
    _mp = null;
    _mpVideo = null;
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  Widget _fallbackLayer() {
    final base = widget.fallback ?? const SizedBox.shrink();
    if (widget.url.trim().isNotEmpty) {
      return GestureDetector(
        onTap: () => launchExternal(widget.url),
        child: Stack(
          fit: StackFit.expand,
          children: [
            base,
            const Center(
              child:
                  Icon(Icons.play_circle_outline, color: Colors.white70, size: 64),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: Material(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text('Tap to open in YouTube',
                      style: TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return base;
  }

  /// Dims video backgrounds by 30% (CSS `brightness(0.7)` equivalent:
  /// a 30% black overlay multiplies every pixel by 0.7 — and, unlike a
  /// shader filter, it also applies over the WKWebView platform view).
  static const double _dimAlpha = 0.4;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildContent(),
        IgnorePointer(
          child: ColoredBox(
              color: Colors.black.withValues(alpha: _dimAlpha)),
        ),
      ],
    );
  }

  Widget _buildContent() {
    // YouTube → dedicated webview layer (plays restricted videos too).
    final ytId = _youtubeId;
    if (ytId != null && Platform.isMacOS) {
      return _YoutubeWebviewLayer(
        key: ValueKey<String>(ytId),
        videoId: ytId,
        fallback: _fallbackLayer(),
      );
    }

    // Windows/Linux playback surface (mpv).
    if (_mp != null && _mpVideo != null) {
      return IgnorePointer(child: Video(controller: _mpVideo!, fit: BoxFit.cover));
    }
    final controller = _controller;
    if (_failed || controller == null || !controller.value.isInitialized) {
      return _fallbackLayer();
    }
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}

/// Webview layer that plays a YouTube embed muted + looping, like the web
/// app's iframe background. On load failure (e.g. offline) it shows the
/// fallback instead — the rest of the app never depends on it.
class _YoutubeWebviewLayer extends StatefulWidget {
  const _YoutubeWebviewLayer({
    super.key,
    required this.videoId,
    required this.fallback,
  });

  final String videoId;
  final Widget fallback;

  @override
  State<_YoutubeWebviewLayer> createState() => _YoutubeWebviewLayerState();
}

class _YoutubeWebviewLayerState extends State<_YoutubeWebviewLayer> {
  bool _loadFailed = false;
  String? _servedUrl;
  bool _serverChecked = false;
  HttpServer? _server;

  /// The YouTube IFrame API refuses pages whose origin is `null` (file://),
  /// so the player page is served from a tiny loopback HTTP server — the
  /// web app runs the same API from its real https origin.
  Future<void> _startServer() async {
    try {
      // Cross-platform asset access (works on macOS/Windows/Linux).
      final html = await rootBundle.loadString('assets/web/youtube_bg.html');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen((req) async {
        req.response.headers.contentType = ContentType.html;
        req.response.headers
            .set('Access-Control-Allow-Origin', '*');
        req.response.write(html);
        await req.response.close();
      });
      if (mounted) {
        setState(() =>
            _servedUrl = 'http://127.0.0.1:${server.port}/youtube_bg');
      }
    } catch (e) {
      debugLog('local player server failed: $e');
    } finally {
      if (mounted) setState(() => _serverChecked = true);
    }
  }

  @override
  void initState() {
    super.initState();
    _startServer();
  }

  @override
  void dispose() {
    _server?.close(force: true);
    _server = null;
    super.dispose();
  }

  /// Bundled IFrame-API page (same player mechanism as the web app's
  /// YouTubeBackground.tsx): served over loopback http for a valid origin,
  /// with file:// and raw-embed fallbacks.
  String get _playerUrl {
    final served = _servedUrl;
    if (served != null) return '$served?v=${widget.videoId}';
    return _embedUrl;
  }

  String get _embedUrl {
    final id = widget.videoId;
    return 'https://www.youtube.com/embed/$id'
        '?autoplay=1&mute=1&controls=0&loop=1&playlist=$id'
        '&playsinline=1&modestbranding=1&rel=0&iv_load_policy=3'
        '&disablekb=1&fs=0&cc_load_policy=0';
  }

  void _fail(String reason) {
    debugLog('webview background failed: $reason');
    if (mounted) setState(() => _loadFailed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadFailed) return widget.fallback;
    // Wait for the loopback server decision (ms) before mounting the
    // webview, so it never starts on the file:// fallback by accident.
    if (!_serverChecked) return const ColoredBox(color: Colors.black);
    return Stack(
      fit: StackFit.expand,
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(_playerUrl)),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            cacheEnabled: true,
          ),
          onLoadStop: (controller, url) {
            debugLog('webview background loaded $url');
            // Diagnostic: is YouTube showing the embed-blocked player?
            Future.delayed(const Duration(seconds: 4), () async {
              try {
                final result = await controller
                    .evaluateJavascript(source: '''
                      (function(){
                        return JSON.stringify({
                          hasYT: !!(window.YT && window.YT.Player),
                          state: window.__wlPlayerState ? window.__wlPlayerState() : 'noplayer',
                          error: window.__wlError || null,
                          iframe: !!document.querySelector('#player iframe')
                        });
                      })()
                    ''');
                debugLog('player state: $result');
              } catch (e) {
                debugLog('player probe failed: $e');
              }
            });
          },
          onLoadError: (controller, url, code, message) {
            _fail('load error $code $message');
          },
          onReceivedHttpError: (controller, request, errorResponse) {
            _fail('http ${errorResponse.statusCode}');
          },
          onReceivedServerTrustAuthRequest:
              (controller, challenge) async {
            // Normal TLS challenge during page load — always proceed;
            // real failures surface via onLoadError / onReceivedHttpError.
            return ServerTrustAuthResponse(
                action: ServerTrustAuthResponseAction.PROCEED);
          },
        ),
      ],
    );
  }
}

/// Diagnostics: console + shared file log so playback failures can be
/// inspected even when the app was launched via Finder (no terminal).
void debugLog(String message) => appLog(message);

Future<void> launchExternal(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Dimmed thumbnail used as the fallback for video layers.
class DimmedVideoThumbnail extends StatelessWidget {
  const DimmedVideoThumbnail({super.key, required this.youtubeUrl});
  final String youtubeUrl;

  static String? idOf(String url) {
    final m = VideoBackground._youtube.firstMatch(url);
    return m?.group(1);
  }

  @override
  Widget build(BuildContext context) {
    final id = idOf(youtubeUrl);
    if (id == null) return const SizedBox.shrink();
    return Opacity(
      opacity: 0.55,
      child: CachedNetworkImage(
                cacheManager: AppImageCache.instance,
                imageUrl: 'https://img.youtube.com/vi/$id/hqdefault.jpg',
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}
