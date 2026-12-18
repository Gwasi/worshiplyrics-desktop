import 'dart:async';

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../services/youtube_stream.dart';

/// Inline YouTube AUDIO player for the lyric view — native port of the web
/// app's `VideoPlayer` (src/components/VideoPlayer.tsx) as mounted in
/// LyricView.tsx. The web hides the iframe and drives audio through custom
/// controls; natively we extract the audio-only stream with
/// youtube_explode and play it through video_player (no webview).
///
/// Parity with the web player:
///  - gradient seek bar (#C84B31 progress over #374151 rest), 0.1s steps;
///  - mm:ss current/duration labels in #C84B31;
///  - round −10s / play-pause / +10s buttons (#2D4260 sides, #C84B31 centre);
///  - spinning disc icon while playing (web: GiCompactDisc + spin-slow);
///  - 128px light-grey card with a 2px dark border (web: h-32, #C9CDCF).
class LyricAudioPlayer extends StatefulWidget {
  const LyricAudioPlayer({super.key, required this.youtubeUrl});

  final String youtubeUrl;

  @override
  State<LyricAudioPlayer> createState() => _LyricAudioPlayerState();
}

class _LyricAudioPlayerState extends State<LyricAudioPlayer>
    with SingleTickerProviderStateMixin {
  static const Color _accent = Color(0xFFC84B31);
  static const Color _trackRest = Color(0xFF374151);
  static const Color _side = Color(0xFF2D4260);

  VideoPlayerController? _controller;
  YoutubeExplode? _yt;
  // Windows/Linux: video_player has no implementation there — media_kit
  // (mpv) plays the extracted audio stream instead.
  Player? _mp;
  late final AnimationController _spin;
  bool _playing = false;
  bool _loading = true;
  String? _error;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  // Same shape as the web's extractYouTubeVideoId regex.
  static final RegExp _idPattern = RegExp(
    r'(?:youtube\.com/(?:[^/]+/.+/(?:v|e(?:mbed)?)/|.*[?&]v=)|youtu\.be/)'
    r'([^"&?/\s]{11})',
  );

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _init();
  }

  @override
  void didUpdateWidget(covariant LyricAudioPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.youtubeUrl != widget.youtubeUrl) {
      _teardown();
      setState(() {
        _loading = true;
        _error = null;
        _playing = false;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
      _init();
    }
  }

  @override
  void dispose() {
    _teardown();
    _spin.dispose();
    super.dispose();
  }

  void _teardown() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    _controller = null;
    _mp?.dispose();
    _mp = null;
    _yt?.close();
    _yt = null;
    _spin.stop();
  }

  /// Controller tick: syncs playing state + position/duration. When the
  /// track ends the controller reports isPlaying=false (web: ENDED state).
  void _onTick() {
    final c = _controller;
    if (c == null || !mounted) return;
    final playing = c.value.isPlaying;
    if (playing != _playing) {
      _playing = playing;
      if (playing) {
        _spin.repeat();
      } else {
        _spin.stop();
      }
    }
    setState(() {
      _position = c.value.position;
      _duration = c.value.duration;
    });
  }

  Future<void> _init() async {
    final match = _idPattern.firstMatch(widget.youtubeUrl.trim());
    if (match == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Not a YouTube link.';
        });
      }
      return;
    }
    final id = match.group(1)!;
    if (Platform.isWindows || Platform.isLinux) {
      await _initWithMediaKit(id);
      return;
    }
    try {
      final yt = YoutubeExplode();
      _yt = yt;
      final manifest = await _getManifest(yt, id);
      // m4a (AAC) first — AVPlayer plays it natively; other containers
      // (webm/opus) as fallbacks.
      final candidates = [
        ...manifest.audioOnly
            .where((s) => s.container == StreamContainer.mp4),
        ...manifest.audioOnly
            .where((s) => s.container != StreamContainer.mp4),
      ];
      if (candidates.isEmpty) throw Exception('no audio stream');
      for (final stream in candidates) {
        final controller =
            VideoPlayerController.networkUrl(stream.url);
        try {
          await controller.initialize();
          await controller.setVolume(1.0);
          if (!mounted) {
            controller.dispose();
            return;
          }
          controller.addListener(_onTick);
          _controller = controller;
          setState(() {
            _loading = false;
            _duration = controller.value.duration;
          });
          return;
        } catch (_) {
          // This format won't play here — try the next candidate.
          controller.dispose();
        }
      }
      throw Exception('no playable stream');
    } catch (_) {
      _teardown();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Audio unavailable for this video.';
        });
      }
    }
  }

  /// Manifest fetch with client fallback: the default (library-managed
  /// android+ios) client sometimes trips a parse bug on certain videos;
  /// the explicit android client usually recovers.
  Future<StreamManifest> _getManifest(YoutubeExplode yt, String id) async {
    try {
      return await yt.videos.streams.getManifest(id);
    } catch (_) {
      return await yt.videos.streams
          .getManifest(id, ytClients: [YoutubeApiClient.android]);
    }
  }

  /// Windows/Linux playback via media_kit (mpv): same controls, different
  /// engine — video_player simply has no Windows implementation.
  Future<void> _initWithMediaKit(String id) async {
    try {
      final url = await YoutubeStream.audioStream(id);
      if (url == null) throw Exception('no audio stream');
      final p = Player();
      _mp = p;
      p.stream.position.listen((d) {
        if (mounted) setState(() => _position = d);
      });
      p.stream.duration.listen((d) {
        if (mounted) setState(() => _duration = d);
      });
      p.stream.playing.listen((v) {
        if (!mounted) return;
        setState(() => _playing = v);
        if (v) {
          _spin.repeat();
        } else {
          _spin.stop();
        }
      });
      await p.open(Media(url.toString()), play: true);
      if (!mounted) {
        p.dispose();
        _mp = null;
        return;
      }
      setState(() => _loading = false);
    } catch (_) {
      _teardown();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Audio unavailable for this video.';
        });
      }
    }
  }

  void _toggle() {
    final mp = _mp;
    if (mp != null) {
      mp.playOrPause();
      return;
    }
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      c.play();
    }
  }

  void _skip(int seconds) {
    final mp = _mp;
    if (mp != null) {
      var next = _position + Duration(seconds: seconds);
      if (next < Duration.zero) next = Duration.zero;
      if (_duration > Duration.zero && next > _duration) next = _duration;
      mp.seek(next);
      setState(() => _position = next);
      return;
    }
    final c = _controller;
    if (c == null) return;
    var next = c.value.position + Duration(seconds: seconds);
    if (next < Duration.zero) next = Duration.zero;
    if (next > c.value.duration) next = c.value.duration;
    c.seekTo(next);
    setState(() => _position = next);
  }

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 128,
      decoration: BoxDecoration(
        color: const Color(0xFFC9CDCF),
        border: Border.all(color: const Color(0xFF222222), width: 2),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Text(
          'Loading the audio player...',
          style: TextStyle(color: _trackRest, fontSize: 14),
        ),
      );
    }
    if (_error != null || _controller == null) {
      return Center(
        child: Text(
          _error ?? 'Audio unavailable.',
          style: const TextStyle(color: _trackRest),
        ),
      );
    }

    final maxMs = _duration.inMilliseconds < 1 ? 1 : _duration.inMilliseconds;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 8,
            activeTrackColor: _accent,
            inactiveTrackColor: _trackRest,
            thumbColor: _accent,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 0),
          ),
          child: Slider(
            value: _position.inMilliseconds.clamp(0, maxMs).toDouble(),
            max: maxMs.toDouble(),
            onChanged: (ms) {
              final c = _controller;
              if (c == null) return;
              final pos = Duration(milliseconds: ms.round());
              c.seekTo(pos);
              setState(() => _position = pos);
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_fmt(_position),
                style: const TextStyle(color: _accent, fontSize: 12)),
            Text(_fmt(_duration),
                style: const TextStyle(color: _accent, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _roundButton(
              size: 40,
              color: _side,
              tooltip: 'Back 10 seconds',
              icon: const Icon(Icons.skip_previous,
                  color: Colors.white, size: 24),
              onTap: () => _skip(-10),
            ),
            const SizedBox(width: 12),
            _roundButton(
              size: 48,
              color: _accent,
              tooltip: _playing ? 'Pause' : 'Play',
              icon: _playing
                  ? RotationTransition(
                      turns: _spin,
                      child: const Icon(Icons.album,
                          color: Colors.white, size: 28),
                    )
                  : const Icon(Icons.play_arrow,
                      color: Colors.white, size: 24),
              onTap: _toggle,
            ),
            const SizedBox(width: 12),
            _roundButton(
              size: 40,
              color: _side,
              tooltip: 'Forward 10 seconds',
              icon: const Icon(Icons.skip_next,
                  color: Colors.white, size: 24),
              onTap: () => _skip(10),
            ),
          ],
        ),
      ],
    );
  }

  Widget _roundButton({
    required double size,
    required Color color,
    required Widget icon,
    required VoidCallback onTap,
    String? tooltip,
  }) {
    final button = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Center(child: icon),
    );
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: button),
      ),
    );
  }
}
