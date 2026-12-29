import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_log.dart';
import '../services/media_player_registry.dart';
import '../services/mpv_setup.dart';
import '../services/mpv_stream_proxy.dart';
import '../services/youtube_stream.dart';
import '../services/image_cache.dart';

/// Native background media for slides (libmpv via media_kit on macOS, Windows
/// and Linux — no webview):
///  - **YouTube URLs** are extracted natively ([YoutubeStream]: in-app
///    extractor, plus the bundled yt-dlp fallback on Windows) and played
///    muted + looping by mpv.
///  - **Video-file URLs** (mp4/webm/mov/m4v) play via mpv as well.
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
  // media_kit (libmpv) plays both YouTube streams and video files.
  Player? _mp;
  VideoController? _mpVideo;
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
      MediaPlayerRegistry.dispose(_mp);
      _mp = null;
      _mpVideo = null;
      _failed = false;
      _resolve();
    }
  }

  /// Resolves the slide URL and hands it to the native mpv player:
  /// YouTube streams through [YoutubeStream] (video-only first for muted
  /// backgrounds, muxed as fallback), video files directly.
  Future<void> _resolve() async {
    final gen = _generation;
    final ytId = _youtubeId;
    debugLog('resolve "${widget.url}" ytId=$ytId os=${Platform.operatingSystem} '
        '${Platform.operatingSystemVersion}');
    if (ytId != null) {
      // One extraction yields every stream: video-only first (muted
      // background, higher resolution, no audio device), muxed as fallback.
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
      await _playWithMediaKit(Uri.parse(url), generation: gen);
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
      p = MediaPlayerRegistry.create();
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
          await MediaPlayerRegistry.dispose(p);
        }
        return;
      }
      setState(() {});
      // Hardware decoding can fail on some GPUs/VMs: the clock runs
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
          await MediaPlayerRegistry.dispose(p);
          if (mounted && gen == _generation) setState(() => _failed = true);
          return;
        }
        if (hardwareAcceleration) {
          debugLog('no video decoded with hardware acceleration — retrying software');
          if (_mp == p) {
            _mp = null;
            _mpVideo = null;
          }
          await MediaPlayerRegistry.dispose(p);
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
        await MediaPlayerRegistry.dispose(p);
        if (mounted && gen == _generation) setState(() => _failed = true);
      }
    } catch (e, st) {
      if (gen != _generation) return; // stale attempt after slide switch
      debugLog('media_kit background failed: $e\n$st');
      await MediaPlayerRegistry.dispose(p);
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
    MediaPlayerRegistry.dispose(_mp);
    _mp = null;
    _mpVideo = null;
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

  /// Dims video backgrounds (CSS `brightness(0.7)` equivalent: a black
  /// overlay multiplies every pixel by `1 - _dimAlpha`).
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
    // Native playback surface (mpv).
    if (!_failed && _mp != null && _mpVideo != null) {
      return IgnorePointer(child: Video(controller: _mpVideo!, fit: BoxFit.cover));
    }
    return _fallbackLayer();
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
