
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide Video; // media_kit_video's Video widget owns this name here

import '../services/youtube_stream.dart';
import 'youtube_embed_player.dart';

/// Inline YouTube player for news-feed posts — the native counterpart of
/// the web PostCard's `<iframe src="youtube.com/embed/...">`.
///
/// No webview: the video is extracted natively with youtube_explode
/// (muxed audio+video stream, highest quality available) and played with
/// video_player. Poster thumbnail + play button until started; compact
/// custom controls while playing (play/pause, seek, time, stop). If a
/// video refuses to stream, an "Open in YouTube" fallback is offered.
class YouTubeInlinePlayer extends StatefulWidget {
  const YouTubeInlinePlayer({super.key, required this.videoId});

  final String videoId;

  @override
  State<YouTubeInlinePlayer> createState() => _YouTubeInlinePlayerState();
}

class _YouTubeInlinePlayerState extends State<YouTubeInlinePlayer> {
  VideoPlayerController? _vc;
  YoutubeExplode? _yt;
  bool _loading = false;
  bool _embed = false;
  // Windows/Linux: video_player has no implementation there — media_kit
  // (mpv) plays the extracted muxed stream instead.
  Player? _mp;
  VideoController? _mpVideo;
  bool _mpPlaying = false;
  Duration _mpPosition = Duration.zero;
  Duration _mpDuration = Duration.zero;

  @override
  void dispose() {
    _teardown();
    super.dispose();
  }

  void _teardown() {
    _vc?.dispose();
    _vc = null;
    _yt?.close();
    _yt = null;
    _mp?.dispose();
    _mp = null;
    _mpVideo = null;
  }

  void _togglePlay() {
    final mp = _mp;
    if (mp != null) {
      mp.playOrPause();
      return;
    }
    final c = _vc;
    if (c != null) {
      if (c.value.isPlaying) {
        c.pause();
      } else {
        c.play();
      }
    }
  }

  void _seekTo(Duration d) {
    final mp = _mp;
    if (mp != null) {
      mp.seek(d);
      setState(() => _mpPosition = d);
      return;
    }
    _vc?.seekTo(d);
  }

  Future<void> _start() async {
    setState(() => _loading = true);
    if (Platform.isWindows || Platform.isLinux) {
      await _startMediaKit();
      return;
    }
    try {
      final yt = YoutubeExplode();
      _yt = yt;
      final manifest = await _manifestWithMuxed(yt);
      if (manifest == null) {
        // YouTube exposes this video as adaptive streams only — no single
        // muxed stream for video_player. Fall back to the dedicated
        // YouTube player layer (sound + controls).
        debugPrint('[news yt] no muxed stream; using embed fallback');
        _teardown();
        if (mounted) setState(() { _loading = false; _embed = true; });
        return;
      }
      final muxed = manifest.muxed;
      final chosen = muxed.reduce((a, b) =>
          a.bitrate.bitsPerSecond >= b.bitrate.bitsPerSecond ? a : b);
      final vc = VideoPlayerController.networkUrl(chosen.url);
      await vc.initialize();
      await vc.setVolume(1.0);
      // The controller is a ValueNotifier: addListener drives the UI
      // (positionStream does not exist in this video_player version).
      vc.addListener(() {
        if (mounted) setState(() {});
      });
      await vc.play();
      if (!mounted) {
        vc.dispose();
        return;
      }
      setState(() {
        _vc = vc;
        _loading = false;
      });
    } catch (e) {
      debugPrint('[news yt] playback failed: $e');
      _teardown();
      if (mounted) {
        // Any native failure (no stream, AVPlayer rejection, offline)
        // falls through to the dedicated player layer.
        setState(() {
          _loading = false;
          _embed = true;
        });
      }
    }
  }

  /// Windows/Linux playback via media_kit (mpv).
  Future<void> _startMediaKit() async {
    try {
      final url = await YoutubeStream.muxedStream(widget.videoId);
      if (url == null) {
        debugPrint('[news yt] no muxed stream (media_kit path)');
        if (mounted) {
          setState(() {
            _loading = false;
            _embed = true;
          });
        }
        return;
      }
      final p = Player();
      _mp = p;
      _mpVideo = VideoController(p);
      p.stream.playing.listen((v) {
        if (mounted) setState(() => _mpPlaying = v);
      });
      p.stream.position.listen((d) {
        if (mounted) setState(() => _mpPosition = d);
      });
      p.stream.duration.listen((d) {
        if (mounted) setState(() => _mpDuration = d);
      });
      await p.open(Media(url.toString()), play: true);
      if (!mounted) {
        p.dispose();
        _mp = null;
        return;
      }
      setState(() => _loading = false);
    } catch (e) {
      debugPrint('[news yt] media_kit playback failed: $e');
      _teardown();
      if (mounted) {
        setState(() {
          _loading = false;
          _embed = true;
        });
      }
    }
  }

  void _stop() {
    _teardown();
    if (mounted) setState(() {});
  }

  /// Try several YouTube API clients until one reports a muxed
  /// (audio+video) stream; adaptive-only videos yield null.
  Future<StreamManifest?> _manifestWithMuxed(YoutubeExplode yt) async {
    const attempts = <List<YoutubeApiClient>>[
      [],
      [YoutubeApiClient.android],
      [YoutubeApiClient.mweb],
      [YoutubeApiClient.tv],
    ];
    for (final clients in attempts) {
      try {
        final m = clients.isEmpty
            ? await yt.videos.streams.getManifest(widget.videoId)
            : await yt.videos.streams
                .getManifest(widget.videoId, ytClients: clients);
        if (m.muxed.isNotEmpty) return m;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_embed) return YouTubeEmbedPlayer(videoId: widget.videoId);
    final vc = _vc;
    // Engine mirrors: media_kit on Windows/Linux, video_player elsewhere.
    final bool playing =
        _mp != null ? _mpPlaying : (vc?.value.isPlaying ?? false);
    final Duration pos =
        _mp != null ? _mpPosition : (vc?.value.position ?? Duration.zero);
    final Duration dur =
        _mp != null ? _mpDuration : (vc?.value.duration ?? Duration.zero);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (vc == null && _mp == null) ...[
              // Poster / loading / error states.
              Image.network(
                'https://img.youtube.com/vi/${widget.videoId}/hqdefault.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
              ),
              if (_loading)
                const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              else
                GestureDetector(
                  onTap: _start,
                  child: ColoredBox(
                    color: Colors.black.withOpacity(0.25),
                    child: const Center(
                      child: Icon(Icons.play_circle_outline,
                          color: Colors.white, size: 64),
                    ),
                  ),
                ),
            ] else ...[
              // The video surface (was missing before: audio played with
              // no picture).
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black,
                  child: _mp != null && _mpVideo != null
                      ? Video(controller: _mpVideo!, fit: BoxFit.contain)
                      : (vc != null
                          ? VideoPlayer(vc!)
                          : const SizedBox.shrink()),
                ),
              ),
              GestureDetector(
                onTap: _togglePlay,
                child: Center(
                  child: playing
                      ? const SizedBox.shrink()
                      : const Icon(Icons.play_circle_outline,
                          color: Colors.white, size: 56),
                ),
              ),
              // Controls bar.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(
                  color: Colors.black.withOpacity(0.45),
                  child: Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          playing
                              ? Icons.pause
                              : Icons.play_arrow,
                          color: Colors.white,
                          size: 20,
                        ),
                        onPressed: _togglePlay,
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: Colors.white38,
                            thumbColor: Colors.white,
                            thumbShape:
                                const RoundSliderThumbShape(
                                    enabledThumbRadius: 5),
                            overlayShape:
                                const RoundSliderOverlayShape(
                                    overlayRadius: 0),
                          ),
                          child: Slider(
                            value: pos.inMilliseconds
                                .clamp(
                                    0,
                                    dur.inMilliseconds < 1
                                        ? 1
                                        : dur.inMilliseconds)
                                .toDouble(),
                            max: dur.inMilliseconds
                                .clamp(1, 1 << 30)
                                .toDouble(),
                            onChanged: (ms) => _seekTo(
                                Duration(milliseconds: ms.round())),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          '${_fmt(pos)} / '
                          '${_fmt(dur)}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close,
                            color: Colors.white, size: 18),
                        tooltip: 'Stop and show poster',
                        onPressed: _stop,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
