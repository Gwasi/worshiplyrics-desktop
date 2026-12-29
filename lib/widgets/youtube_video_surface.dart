import 'dart:async';
import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart' as vp;

import '../services/app_log.dart';
import '../services/audience_session.dart';
import '../services/media_player_registry.dart';
import '../services/mpv_setup.dart';
import '../services/mpv_stream_proxy.dart';
import '../services/youtube_stream.dart';
import 'youtube_embed_player.dart';
import '../services/image_cache.dart';

/// Snapshot of the active YouTube element, shared with surfaces that drive
/// it from outside the stage (the presenter view's control panel, keyboard
/// shortcuts). Mirrors the last state of the most recently used
/// [YouTubeVideoSurface] on this window.
class YouTubeVideoStatus {
  const YouTubeVideoStatus({
    this.hasVideo = false,
    this.controllable = false,
    this.playing = false,
    this.muted = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  /// A YouTube element is mounted on the current slide/editor.
  final bool hasVideo;

  /// It is attached to a native engine (not loading, not errored, not on
  /// the IFrame fallback which provides YouTube's own controls).
  final bool controllable;
  final bool playing;
  final bool muted;
  final Duration position;
  final Duration duration;
}

/// Native YouTube player for a canvas/deck element — the element's own video,
/// not a slide background.
///
/// No webview: the stream is extracted natively and played by video_player
/// (macOS) or media_kit/mpv (Windows/Linux), with custom controls
/// (play/pause, ±10 s, seek, mute) so the video is usable inside a deck.
///
/// Used by the editor stage, the slideshow and the deck player. Small
/// thumbnails keep using the static poster image.
class YouTubeVideoSurface extends StatefulWidget {
  const YouTubeVideoSurface({
    super.key,
    required this.videoId,
    this.thumbnailUrl,
    this.tapToToggle = true,
    this.autoplay = false,
  });

  final String videoId;
  final String? thumbnailUrl;

  /// Tapping the video toggles playback. The editor disables this so a tap
  /// selects/drags the element instead; the on-screen buttons still work.
  final bool tapToToggle;
  final bool autoplay;

  /// State of the active player instance (last mounted or last used).
  static final ValueNotifier<YouTubeVideoStatus> status = ValueNotifier(
    const YouTubeVideoStatus(),
  );

  static _YouTubeVideoSurfaceState? get _active =>
      _YouTubeVideoSurfaceState._active;

  /// Audience engine only (set by audience_main.dart): players start muted
  /// because the presenter preview on the same Mac already plays the sound.
  static bool mutePlayback = false;

  // Pending presenter → audience transport state (audience engine only).
  static bool _remoteHasPlay = false;
  static bool _remotePlaying = false;
  static Duration? _remoteSeek;

  /// Audience engine only: apply a play/pause/seek command mirrored from
  /// the presenter preview. Buffered until the slide's player is ready.
  static Future<void> applyRemoteControl(Map<String, dynamic> args) async {
    final action = args['action'] as String?;
    appLog(
      'audience video command: $action'
      '${args['positionMs'] != null ? " ${args['positionMs']}ms" : ""}',
    );
    switch (action) {
      case 'play':
        _remotePlaying = true;
        _remoteHasPlay = true;
      case 'pause':
        _remotePlaying = false;
        _remoteHasPlay = true;
      case 'seekTo':
        _remoteSeek = Duration(
          milliseconds: (args['positionMs'] as num?)?.round() ?? 0,
        );
      default:
        return;
    }
    final a = _active;
    if (a == null || !a._controllable) return;
    await a._applyRemoteState();
  }

  /// Drive the active element from outside the stage (presenter panel /
  /// keyboard shortcuts). Each returns false when no native engine is
  /// attached, so callers can let the key fall through to navigation.
  static Future<bool> toggleActivePlay() async {
    final a = _active;
    if (a == null || !a._controllable) return false;
    await a._togglePlay();
    return true;
  }

  static Future<bool> activeSeekBy(Duration delta) async {
    final a = _active;
    if (a == null || !a._controllable) return false;
    await a._seekBy(delta);
    return true;
  }

  static Future<bool> activeSeekTo(Duration target) async {
    final a = _active;
    if (a == null || !a._controllable) return false;
    await a._seekTo(target);
    return true;
  }

  static Future<bool> toggleActiveMute() async {
    final a = _active;
    if (a == null || !a._controllable) return false;
    await a._toggleMute();
    return true;
  }

  @override
  State<YouTubeVideoSurface> createState() => _YouTubeVideoSurfaceState();
}

class _YouTubeVideoSurfaceState extends State<YouTubeVideoSurface> {
  // Most-recently-used instance on this window; presenter panel + keys use it.
  static final List<_YouTubeVideoSurfaceState> _live = [];
  static _YouTubeVideoSurfaceState? _active;

  vp.VideoPlayerController? _vc;
  Player? _mp;
  VideoController? _mpVideo;

  /// Incremented whenever the mpv player is torn down or replaced so a slow
  /// open / software-decode retry from a previous attempt cannot clobber the
  /// current one.
  int _mpGeneration = 0;

  bool _loading = true;
  bool _error = false;
  // macOS only: the native extraction/decoder failed, so the video plays in
  // the app's approved YouTube IFrame layer (same one used for slide
  // backgrounds) which always works — it just cannot be used on Windows,
  // where WebView2 is a separate native window.
  bool _useEmbed = false;
  YouTubeEmbedController? _embedCtrl;
  bool _embedReady = false;
  bool _playing = false;
  bool _muted = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  bool _controlsVisible = true;
  Timer? _hideTimer;
  double? _dragFraction;

  bool get _usesMpv => Platform.isWindows || Platform.isLinux;

  bool get _controllable =>
      (_useEmbed && _embedReady) ||
      (!_loading && !_error && !_useEmbed && (_vc != null || _mp != null));

  /// Presenter → audience mirroring (main engine only): forward transport
  /// state changes so the external display's player follows this preview.
  void _forwardVideo(String action, {int? positionMs}) {
    if (!AudienceSession.isActive) return;
    appLog(
      'mirror -> audience: $action'
      '${positionMs != null ? " ${positionMs}ms" : ""}',
    );
    AudienceSession.sendVideoCommand(action, positionMs: positionMs);
  }

  Future<void> _applyPlayState(bool play) async {
    if (_useEmbed) {
      if (play) {
        await _embedCtrl?.play();
      } else {
        await _embedCtrl?.pause();
      }
      return;
    }
    if (_vc != null) {
      if (play) {
        await _vc!.play();
      } else {
        await _vc!.pause();
      }
      return;
    }
    final mp = _mp;
    if (mp == null) return;
    if (play) {
      await mp.play();
    } else {
      await mp.pause();
    }
  }

  Future<void> _onEmbedReady() async {
    // Audience copy: picture only, presenter preview carries the audio.
    if (YouTubeVideoSurface.mutePlayback) {
      await _embedCtrl?.setMuted(true);
    }
    await _applyRemoteState();
  }

  /// Audience engine only: consume commands buffered by
  /// [YouTubeVideoSurface.applyRemoteControl] once the player is ready.
  Future<void> _applyRemoteState() async {
    if (!_controllable) return;
    final hasPlay = YouTubeVideoSurface._remoteHasPlay;
    final playing = YouTubeVideoSurface._remotePlaying;
    final seek = YouTubeVideoSurface._remoteSeek;
    YouTubeVideoSurface._remoteHasPlay = false;
    YouTubeVideoSurface._remoteSeek = null;
    if (hasPlay) await _applyPlayState(playing);
    if (seek != null) await _seekTo(seek);
  }

  void _makeActive() {
    if (_active == this) return;
    _active = this;
    _publishStatus();
  }

  void _publishStatus() {
    final a = _active;
    if (a == null || !a.mounted) {
      if (YouTubeVideoSurface.status.value.hasVideo) {
        YouTubeVideoSurface.status.value = const YouTubeVideoStatus();
      }
      return;
    }
    YouTubeVideoSurface.status.value = YouTubeVideoStatus(
      // A failed native player (Windows/Linux) has nothing to control —
      // hide the presenter panel instead of showing a stuck loading hint.
      hasVideo: !a._error,
      controllable: a._controllable,
      playing: a._playing,
      muted: a._muted,
      position: a._position,
      duration: a._duration,
    );
  }

  void _schedulePublish() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_active == this && mounted) _publishStatus();
    });
  }

  @override
  void initState() {
    super.initState();
    _live.add(this);
    _active = this;
    _schedulePublish();
    _load();
  }

  @override
  void didUpdateWidget(covariant YouTubeVideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId) {
      _teardown();
      _detachEmbed();
      _load();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _teardown();
    _detachEmbed();
    _live.remove(this);
    if (_active == this) {
      _active = _live.isEmpty ? null : _live.last;
      // Clear after this frame so listeners are not rebuilt during dispose.
      WidgetsBinding.instance.addPostFrameCallback((_) => _publishStatus());
    }
    super.dispose();
  }

  void _teardown() {
    _mpGeneration++;
    _vc?.removeListener(_onVideoPlayerChanged);
    _vc?.dispose();
    _vc = null;
    MediaPlayerRegistry.dispose(_mp);
    _mp = null;
    _mpVideo = null;
    _playing = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _loading = true;
    _error = false;
  }

  /// Drop an IFrame-fallback transport (video changed / surface disposed).
  void _detachEmbed() {
    _embedCtrl?.status.removeListener(_onEmbedStatus);
    _embedCtrl = null;
    _embedReady = false;
    _useEmbed = false;
    _playing = false;
    _muted = false;
    _position = Duration.zero;
    _duration = Duration.zero;
  }

  void _onEmbedStatus() {
    final ctrl = _embedCtrl;
    if (ctrl == null || !mounted) return;
    final s = ctrl.status.value;
    if (s.ready == _embedReady &&
        s.playing == _playing &&
        s.muted == _muted &&
        s.position == _position &&
        s.duration == _duration) {
      return;
    }
    final readyChanged = s.ready != _embedReady;
    final wasPlaying = _playing;
    _embedReady = s.ready;
    _playing = s.playing;
    _muted = s.muted;
    _position = s.position;
    _duration = s.duration;
    // The embed's widget tree does not depend on transport values — only
    // rebuild when readiness toggles; publishing updates the presenter panel.
    if (readyChanged) {
      setState(() {});
      if (_embedReady) {
        unawaited(_onEmbedReady());
      }
    }
    // Play/pause changed (transport panel, on-preview button, or YouTube's
    // own controls inside the IFrame) — mirror it to the external display.
    if (s.playing != wasPlaying) {
      _forwardVideo(s.playing ? 'play' : 'pause');
    }
    _schedulePublish();
    if (s.playing) _scheduleHide();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = false;
      });
    }
    // One extraction yields muxed + adaptive streams. An element needs
    // sound, so natively only a muxed (audio+video) stream is used: on
    // macOS anything adaptive-only goes to the YouTube IFrame layer (sound,
    // YouTube controls); on Windows/Linux mpv silently plays video-only
    // rather than showing nothing.
    final streams = await YoutubeStream.resolve(widget.videoId);
    final url =
        Platform.isMacOS ? streams.muxed : (streams.muxed ?? streams.videoOnly);
    appLog(
      'element ${widget.videoId}: native url '
      '${url == null ? "none" : url.host} '
      '(muxed=${streams.muxed != null} videoOnly=${streams.videoOnly != null})',
    );
    if (!mounted) return;
    if (url == null) {
      _failNative('no playable stream');
      return;
    }
    if (_usesMpv) {
      await _initMpv(url);
    } else {
      await _initVideoPlayer(url);
    }
  }

  Future<void> _initVideoPlayer(Uri url) async {
    final controller = vp.VideoPlayerController.networkUrl(url);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(YouTubeVideoSurface.mutePlayback ? 0 : 1);
      controller.addListener(_onVideoPlayerChanged);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _vc = controller;
        _duration = controller.value.duration;
        _loading = false;
      });
      _schedulePublish();
      unawaited(_applyRemoteState());
      if (widget.autoplay) await controller.play();
    } catch (e) {
      appLog(
        'element ${widget.videoId}: video_player init failed '
        '${e.runtimeType}: $e',
      );
      await controller.dispose();
      if (!mounted) return;
      _failNative('video_player init failed');
    }
  }

  void _onVideoPlayerChanged() {
    final controller = _vc;
    if (controller == null || !mounted) return;
    final value = controller.value;
    // Repaint on play/pause transitions and ~4×/s while playing.
    final bucket = value.position.inMilliseconds ~/ 250;
    if (value.isPlaying == _playing &&
        bucket == _position.inMilliseconds ~/ 250 &&
        value.duration == _duration) {
      return;
    }
    final wasPlaying = _playing;
    setState(() {
      _playing = value.isPlaying;
      _position = value.position;
      _duration = value.duration;
    });
    if (value.isPlaying != wasPlaying) {
      _forwardVideo(value.isPlaying ? 'play' : 'pause');
    }
    _schedulePublish();
    if (value.isPlaying) _scheduleHide();
  }

  Future<void> _initMpv(Uri url) async {
    final localUrl = await MpvStreamProxy.instance.localUrl(url);
    if (!mounted) return;
    final gen = ++_mpGeneration;
    await _openMpv(localUrl, gen, hardwareAcceleration: true);
  }

  /// Opens [localUrl] in mpv and waits for the first decoded frame.
  ///
  /// Hardware decoding/rendering can fail on some Windows GPUs and VMs (the
  /// clock runs but video params stay empty, so the surface renders black
  /// — the same issue [VideoBackground] handles). When that happens retry
  /// in software before giving up. mpv error logs are diagnostics here, not
  /// fatal: media_kit mirrors mpv's `vd`/`ad`/`ffmpeg` error lines onto
  /// `stream.error`, which used to kill a playable video outright.
  Future<void> _openMpv(
    Uri localUrl,
    int gen, {
    required bool hardwareAcceleration,
  }) async {
    if (!mounted || gen != _mpGeneration) return;
    Player? player;
    try {
      final p = MediaPlayerRegistry.create();
      player = p;
      final video = VideoController(
        p,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hardwareAcceleration,
        ),
      );
      _mp = p;
      _mpVideo = video;
      await configureMpvTls(p);
      if (YouTubeVideoSurface.mutePlayback) {
        unawaited(p.setVolume(0));
      }
      var openFailed = false;
      p.stream.playing.listen((playing) {
        if (!mounted || gen != _mpGeneration || _mp != p) return;
        final wasPlaying = _playing;
        setState(() => _playing = playing);
        if (playing != wasPlaying) {
          _forwardVideo(playing ? 'play' : 'pause');
        }
        _schedulePublish();
        if (playing) _scheduleHide();
      });
      p.stream.position.listen((position) {
        if (!mounted || gen != _mpGeneration || _mp != p) return;
        setState(() => _position = position);
        _schedulePublish();
      });
      p.stream.duration.listen((duration) {
        if (!mounted || gen != _mpGeneration || _mp != p) return;
        setState(() => _duration = duration);
        _schedulePublish();
      });
      p.stream.error.listen((e) {
        appLog('element ${widget.videoId}: mpv error: $e');
      });
      p.stream.log.listen((e) {
        if (e.level == 'error' || e.level == 'warn' || e.level == 'fatal') {
          appLog(
            'element ${widget.videoId}: mpv ${e.level}: '
            '${e.prefix}: ${e.text}',
          );
          if (e.text.contains('Failed to open')) openFailed = true;
        }
      });
      appLog(
        'element ${widget.videoId}: mpv opening (hw=$hardwareAcceleration) '
        'url=$localUrl',
      );
      // Bound the open: a stalled stream would otherwise leave the surface
      // on its loading spinner forever (the clock never starts).
      await p
          .open(Media(localUrl.toString()), play: widget.autoplay)
          .timeout(_openTimeout);
      if (!mounted || gen != _mpGeneration || _mp != p) return;
      appLog(
        'element ${widget.videoId}: mpv open returned: '
        'playing=${p.state.playing} buffering=${p.state.buffering}',
      );
      var w = p.state.videoParams.w ?? 0;
      var h = p.state.videoParams.h ?? 0;
      final sw = Stopwatch()..start();
      const maxWait = Duration(seconds: 10);
      while ((w == 0 || h == 0) && sw.elapsed < maxWait && !openFailed) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!mounted || gen != _mpGeneration || _mp != p) return;
        w = p.state.videoParams.w ?? 0;
        h = p.state.videoParams.h ?? 0;
      }
      appLog(
        'element ${widget.videoId}: mpv videoParams=${w}x$h '
        'pixfmt=${p.state.videoParams.pixelformat} '
        'after ${sw.elapsedMilliseconds} ms (hw=$hardwareAcceleration)',
      );
      if (w == 0 || h == 0) {
        if (!openFailed && hardwareAcceleration) {
          appLog(
            'element ${widget.videoId}: no video decoded with hardware '
            'acceleration — retrying software',
          );
          if (_mp == p) {
            _mp = null;
            _mpVideo = null;
          }
          await MediaPlayerRegistry.dispose(p);
          if (!mounted || gen != _mpGeneration) return;
          await _openMpv(localUrl, gen, hardwareAcceleration: false);
          return;
        }
        if (_mp == p) {
          _mp = null;
          _mpVideo = null;
        }
        await MediaPlayerRegistry.dispose(p);
        if (!mounted || gen != _mpGeneration) return;
        _failNative(
          openFailed ? 'mpv failed to open stream' : 'no video decoded',
        );
        return;
      }
      setState(() => _loading = false);
      _schedulePublish();
      unawaited(_applyRemoteState());
    } catch (e) {
      appLog(
        'element ${widget.videoId}: mpv open failed '
        '${e.runtimeType}: $e',
      );
      if (_mp == player) {
        _mp = null;
        _mpVideo = null;
      }
      await MediaPlayerRegistry.dispose(player);
      if (!mounted || gen != _mpGeneration) return;
      _failNative('mpv open failed');
    }
  }

  /// Hard cap for one mpv open (network streams can stall mid-connect).
  static const Duration _openTimeout = Duration(seconds: 20);

  /// Native playback is impossible: on macOS hand the video to the approved
  /// YouTube IFrame layer (reliable, with YouTube's own controls); on
  /// Windows/Linux show the poster + "Open in YouTube".
  void _failNative(String reason) {
    if (_useEmbed || _error) return; // already handled / repeated mpv errors
    appLog('element ${widget.videoId}: $reason');
    _teardown();
    if (!mounted) return;
    final embed = Platform.isMacOS;
    if (embed) {
      _embedReady = false;
      final ctrl = _embedCtrl ??= YouTubeEmbedController();
      ctrl.status.removeListener(_onEmbedStatus);
      ctrl.status.addListener(_onEmbedStatus);
    }
    setState(() {
      _loading = false;
      _useEmbed = embed;
      _error = !embed;
    });
    _schedulePublish();
  }

  // ---------------------------------------------------------------- controls

  Future<void> _togglePlay() async {
    _bumpControls();
    if (_useEmbed) {
      await _embedCtrl?.togglePlay();
      return;
    }
    if (_vc != null) {
      final controller = _vc!;
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        await controller.play();
      }
      return;
    }
    await _mp?.playOrPause();
  }

  Future<void> _seekBy(Duration delta) async {
    _bumpControls();
    final target = _position + delta;
    await _seekTo(target < Duration.zero ? Duration.zero : target);
  }

  Future<void> _seekTo(Duration target) async {
    final max = _duration;
    final clamped =
        target < Duration.zero
            ? Duration.zero
            : (max > Duration.zero && target > max ? max : target);
    if (_useEmbed) {
      await _embedCtrl?.seekTo(clamped);
      _forwardVideo('seekTo', positionMs: clamped.inMilliseconds);
      if (mounted) setState(() => _position = clamped);
      _schedulePublish();
      return;
    }
    if (_vc != null) {
      await _vc!.seekTo(clamped);
    } else {
      await _mp?.seek(clamped);
    }
    _forwardVideo('seekTo', positionMs: clamped.inMilliseconds);
    if (mounted) setState(() => _position = clamped);
  }

  Future<void> _toggleMute() async {
    _bumpControls();
    final mute = !_muted;
    if (_useEmbed) {
      await _embedCtrl?.setMuted(mute);
      if (mounted) setState(() => _muted = mute);
      _schedulePublish();
      return;
    }
    if (_vc != null) {
      await _vc!.setVolume(mute ? 0 : 1);
    } else {
      await _mp?.setVolume(mute ? 0 : 100);
    }
    if (mounted) setState(() => _muted = mute);
    _schedulePublish();
  }

  void _bumpControls() {
    _hideTimer?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_playing) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  static String _format(Duration d) {
    final total = d.inSeconds;
    final m = total ~/ 60;
    final s = total % 60;
    if (m >= 60) {
      final h = m ~/ 60;
      return '$h:${(m % 60).toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (_active == this) _schedulePublish();
    if (_useEmbed) {
      return YouTubeEmbedPlayer(
        videoId: widget.videoId,
        expand: true,
        controller: _embedCtrl,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 240;
        final veryCompact = constraints.maxWidth < 150;
        return MouseRegion(
          onHover: (_) {
            _makeActive();
            _bumpControls();
          },
          child: GestureDetector(
            onTapDown: (_) => _makeActive(),
            onTap: widget.tapToToggle ? _togglePlay : _bumpControls,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: Colors.black, child: _surface()),
                if (_loading)
                  const Center(
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  ),
                if (_error) _errorLayer(compact),
                if (!_loading && !_error) ...[
                  if (!_playing)
                    Center(
                      child: _RoundButton(
                        icon: Icons.play_arrow_rounded,
                        size: veryCompact ? 34 : 54,
                        iconSize: veryCompact ? 22 : 34,
                        onPressed: _togglePlay,
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      ignoring: !_controlsVisible && _playing,
                      child: AnimatedOpacity(
                        opacity: _controlsVisible || !_playing ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: _controlBar(compact, veryCompact),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _surface() {
    if (_mpVideo != null) {
      return IgnorePointer(
        child: Video(controller: _mpVideo!, fit: BoxFit.cover),
      );
    }
    final controller = _vc;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    final size = controller.value.size;
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: size.width == 0 ? 16 : size.width,
          height: size.height == 0 ? 9 : size.height,
          child: vp.VideoPlayer(controller),
        ),
      ),
    );
  }

  Widget _errorLayer(bool compact) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.thumbnailUrl != null)
          Opacity(
            opacity: 0.55,
            child: CachedNetworkImage(
              cacheManager: AppImageCache.instance,
              imageUrl: widget.thumbnailUrl!,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Video unavailable',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              TextButton.icon(
                onPressed:
                    () => launchUrl(
                      Uri.parse(
                        'https://www.youtube.com/watch?v=${widget.videoId}',
                      ),
                      mode: LaunchMode.externalApplication,
                    ),
                icon: const Icon(
                  Icons.open_in_new,
                  size: 14,
                  color: Colors.white,
                ),
                label: const Text(
                  'Open in YouTube',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _controlBar(bool compact, bool veryCompact) {
    final durationMs = _duration.inMilliseconds;
    final fraction =
        durationMs <= 0
            ? 0.0
            : (_dragFraction ?? _position.inMilliseconds / durationMs).clamp(
              0.0,
              1.0,
            );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xCC000000)],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          veryCompact ? 2 : 6,
          10,
          veryCompact ? 2 : 6,
          2,
        ),
        child: Row(
          children: [
            _barButton(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              _togglePlay,
              veryCompact,
            ),
            if (!veryCompact) ...[
              _barButton(
                Icons.replay_10_rounded,
                () => _seekBy(const Duration(seconds: -10)),
                compact,
              ),
              _barButton(
                Icons.forward_10_rounded,
                () => _seekBy(const Duration(seconds: 10)),
                compact,
              ),
            ],
            if (!compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  _format(_position),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            Expanded(
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 10,
                  ),
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: fraction,
                  onChanged: (v) => setState(() => _dragFraction = v),
                  onChangeEnd: (v) {
                    final target = Duration(
                      milliseconds: (durationMs * v).round(),
                    );
                    setState(() => _dragFraction = null);
                    _seekTo(target);
                  },
                ),
              ),
            ),
            if (!compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  _format(_duration),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            _barButton(
              _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              _toggleMute,
              compact,
            ),
          ],
        ),
      ),
    );
  }

  Widget _barButton(IconData icon, VoidCallback onPressed, bool compact) {
    final size = compact ? 26.0 : 30.0;
    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon, color: Colors.white, size: compact ? 16 : 18),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        splashRadius: 16,
      ),
    );
  }
}

/// Circular translucent play button used over the video.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.onPressed,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: Colors.white, size: iconSize),
        ),
      ),
    );
  }
}
