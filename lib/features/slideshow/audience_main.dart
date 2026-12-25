import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../services/app_log.dart';
import '../../services/content_services.dart';
import '../../state/slideshow_controller.dart';
import '../../widgets/youtube_video_surface.dart';
import 'presentation_stage.dart';

/// Audience window (external display) — the "real" slideshow in a
/// PowerPoint-style setup. Runs in a second FlutterEngine created by
/// AppDelegate.swift via the `audienceMain` entry point (see main.dart).
///
/// The presenter window pushes `{kind, id, slideIndex, themeMode, …}` over
/// the `com.worshiplyrics/audience_state` channel; this app resolves the
/// content from the same local cache and renders it with the shared
/// [PresentationStage] — identical output to the in-app fullscreen view.
class AudienceApp extends StatefulWidget {
  const AudienceApp({super.key});

  @override
  State<AudienceApp> createState() => _AudienceAppState();
}

class _AudienceAppState extends State<AudienceApp> {
  static const _channel = MethodChannel('com.worshiplyrics/audience_state');

  ThemeMode _themeMode = ThemeMode.dark;
  PresentationEntry? _entry;
  int _slideIndex = 0;
  bool _black = false;
  String _message = 'Waiting for presentation…';

  @override
  void initState() {
    super.initState();
    appLog('audience: app ready (os=${Platform.operatingSystem})');
    // The presenter preview already produces the sound on this window; the
    // audience copy plays muted to avoid echo/double audio.
    YouTubeVideoSurface.mutePlayback = true;
    _channel.setMethodCallHandler(_onMessage);
    // Tell the native side we're up; it replays the last state push.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_channel.invokeMethod<bool>('ready').catchError((_) => false));
    });
  }

  Future<void> _onMessage(MethodCall call) async {
    if (call.method == 'videoControl') {
      // Transport command mirrored from the presenter preview (play/pause/
      // seek) — drive this window's player so the external display follows.
      YouTubeVideoSurface.applyRemoteControl(
        Map<String, dynamic>.from(call.arguments as Map),
      );
      return;
    }
    if (call.method != 'state') return;
    final args = Map<String, dynamic>.from(call.arguments as Map);
    final mode =
        args['themeMode'] == 'light' ? ThemeMode.light : ThemeMode.dark;
    final id = args['id'] as String? ?? '';
    final slideIndex = (args['slideIndex'] as num?)?.toInt() ?? 0;

    if (id.isEmpty) {
      if (!mounted) return;
      setState(() {
        _themeMode = mode;
        _entry = null;
        _black = args['blackScreen'] == true;
        _message = 'Waiting for presentation…';
      });
      return;
    }

    final kind = args['kind'] as String? ?? 'lyric';
    final customText = args['customText'] as String?;
    final backgroundImage = args['backgroundImage'] as String?;
    appLog('audience: state kind=$kind id=$id slide=$slideIndex');

    PresentationEntry? entry;
    try {
      if (kind == 'canvas') {
        final canvas = await CanvasesService().byId(id);
        if (canvas != null) {
          entry = PresentationEntry(
            queueItemId: id,
            lyric: canvasToLyric(canvas),
            canvas: canvas,
            customText: customText,
            backgroundImage: backgroundImage,
          );
        }
      } else {
        final lyric = await LyricsService().byId(id);
        if (lyric != null) {
          entry = PresentationEntry(
            queueItemId: id,
            lyric: lyric,
            customText: customText,
            backgroundImage: backgroundImage,
          );
        }
      }
    } catch (e) {
      appLog('audience: resolve $id failed: $e');
    }

    if (!mounted) return;
    if (entry == null) appLog('audience: content $id not available');
    setState(() {
      _themeMode = mode;
      _entry = entry;
      _slideIndex = slideIndex;
      _black = args['blackScreen'] == true;
      _message = entry == null ? 'This content is no longer available.' : '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppThemes.light(),
      darkTheme: AppThemes.dark(),
      themeMode: _themeMode,
      home: Scaffold(
        backgroundColor: Colors.black,
        body:
            entry == null
                ? Center(
                  child: Text(
                    _message,
                    style: const TextStyle(color: Colors.white54, fontSize: 22),
                  ),
                )
                : Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      child: PresentationStage(
                        entry: entry,
                        slideIndex: _slideIndex,
                        entryIndex: 0,
                      ),
                    ),
                    // Black screen (B key on the presenter) — the audience
                    // goes fully black, exactly like the in-app overlay.
                    if (_black) const ColoredBox(color: Colors.black),
                  ],
                ),
      ),
    );
  }
}
