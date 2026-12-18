import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'services/auth_service.dart';

import 'features/admin/admin_panel_page.dart';
import 'features/auth/auth_page.dart';
import 'features/canvases/canvases_page.dart';
import 'features/canvases/deck_view_page.dart';
import 'features/canvases/hymns_page.dart';
import 'features/canvases/public_decks_page.dart';
import 'features/chords/chords_page.dart';
import 'features/chords/create_chord_page.dart';
import 'features/explorer/explorer_page.dart';
import 'features/favorites/favorites_page.dart';
import 'features/help/help_page.dart';
import 'features/home/create_page.dart';
import 'features/home/home_page.dart';
import 'features/lyrics/create_lyric_page.dart';
import 'features/lyrics/edit_lyric_page.dart';
import 'features/lyrics/lyric_view_page.dart';
import 'features/lyrics/lyrics_page.dart';
import 'features/not_found_page.dart';
import 'features/profile/account_settings_page.dart';
import 'features/profile/profile_page.dart';
import 'features/settings/app_settings_page.dart';
import 'features/slideshow/presenter_view.dart';
import 'features/slideshow/projector_page.dart';
import 'widgets/app_shell.dart';
import 'widgets/video_background.dart';

/// Routes mirror the web app's react-router table (src/App.tsx).
/// All pages use [NoTransitionPage] so section switches are instant
/// (no slide-in animation).
class AppRouter {
  AppRouter._();

  static final GoRouter router = GoRouter(
    initialLocation: Platform.environment['WL_INITIAL_ROUTE'] ?? '/',
    // Auth gate: everything requires an account until signed in.
    redirect: (context, state) {
      final auth = context.read<AuthService>();
      if (auth.loading) return null;
      final loc = state.matchedLocation;
      if (!auth.isAuthenticated) {
        return loc == '/auth' ? null : '/auth';
      }
      if (loc == '/auth') return '/';
      return null;
    },
    routes: [
      // Fullscreen projector — outside the shell (like web /present).
      GoRoute(
        path: '/present',
        pageBuilder: (context, state) => NoTransitionPage(
          key: state.pageKey,
          child: const ProjectorPage(),
        ),
      ),
      // Auth — outside the shell: the sign-in card must not show the app
      // header or bottom dock (it lives in the small auth window).
      GoRoute(
        path: '/auth',
        pageBuilder: (context, state) => NoTransitionPage(
          key: state.pageKey,
          child: AuthPage(
            signup: state.uri.queryParameters['signup'] == 'true',
          ),
        ),
      ),
      // PowerPoint-style presenter view — outside the shell. The main
      // window stays on the primary display here while the audience
      // window (second FlutterEngine) presents fullscreen externally.
      GoRoute(
        path: '/presenter',
        pageBuilder: (context, state) => NoTransitionPage(
          key: state.pageKey,
          child: const PresenterView(),
        ),
      ),
      // Debug harness: view a video background standalone.
      GoRoute(
        path: '/debug/videobg',
        pageBuilder: (context, state) => NoTransitionPage(
          key: state.pageKey,
          child: _DebugVideoBackgroundPage(
            url: state.uri.queryParameters['url'] ?? '',
          ),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const HomeGatePage(),
            ),
          ),
          GoRoute(
            path: '/explorer',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const ExplorerPage(),
            ),
          ),
          GoRoute(
            path: '/chords',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const ChordsPage(),
            ),
          ),
          GoRoute(
            path: '/chords/:slug',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: ChordsPage(slug: state.pathParameters['slug']),
            ),
          ),
          GoRoute(
            path: '/chord/:slug',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: ChordsPage(slug: state.pathParameters['slug']),
            ),
          ),
          GoRoute(
            path: '/create',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const CreatePage(),
            ),
          ),
          GoRoute(
            path: '/create-chord',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const CreateChordPage(),
            ),
          ),
          GoRoute(
            path: '/create-lyric',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const CreateLyricPage(),
            ),
          ),
          GoRoute(
            path: '/edit-lyric/:slug',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: EditLyricPage(slug: state.pathParameters['slug']!),
            ),
          ),
          GoRoute(
            path: '/app-settings',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const AppSettingsPage(),
            ),
          ),
          GoRoute(
            path: '/lyrics',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const LyricsPage(languageTab: 'en'),
            ),
            routes: [
              for (final lang in ['en', 'my', 'ls', 'other'])
                GoRoute(
                  path: lang,
                  pageBuilder: (context, state) => NoTransitionPage(
                    key: state.pageKey,
                    child: LyricsPage(languageTab: lang),
                  ),
                ),
            ],
          ),
          GoRoute(
            path: '/lyrics/:slug',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: LyricViewPage(slug: state.pathParameters['slug']!),
            ),
          ),
          GoRoute(
            path: '/share/lyrics/:lyricId',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: LyricViewPage(lyricId: state.pathParameters['lyricId']!),
            ),
          ),
          GoRoute(
            path: '/favorites',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const FavoritesPage(),
            ),
          ),
          GoRoute(
            path: '/help',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const HelpPage(),
            ),
          ),
          GoRoute(
            path: '/hymns',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const HymnsPage(),
            ),
          ),
          GoRoute(
            path: '/canvases',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: CanvasesPage(editId: state.uri.queryParameters['edit']),
            ),
          ),
          GoRoute(
            path: '/decks',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const PublicDecksPage(),
            ),
          ),
          GoRoute(
            path: '/decks/:id',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: DeckViewPage(deckId: state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const ProfilePage(),
            ),
          ),
          GoRoute(
            path: '/user/:userId',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: ProfilePage(userId: state.pathParameters['userId']),
            ),
          ),
          GoRoute(
            path: '/admin',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const AdminPanelPage(),
            ),
          ),
          GoRoute(
            path: '/account-settings',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const AccountSettingsPage(),
            ),
          ),
          GoRoute(
            path: '/:unknown',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const NotFoundPage(),
            ),
          ),
          GoRoute(
            path: '/:a/:b',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const NotFoundPage(),
            ),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => const NotFoundPage(),
  );
}

/// Standalone page showing [VideoBackground] with visible status text —
/// used to diagnose video playback from captured console logs.
class _DebugVideoBackgroundPage extends StatelessWidget {
  const _DebugVideoBackgroundPage({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          VideoBackground(url: url),
          Positioned(
            left: 8,
            bottom: 8,
            child: Material(
              color: Colors.black54,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'videobg: $url',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
