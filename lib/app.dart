import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'router.dart';
import 'services/app_window.dart';
import 'services/auth_service.dart';
import 'services/platform_services.dart';
import 'state/editor_chrome.dart';
import 'state/ui_chrome.dart';
import 'state/slideshow_controller.dart';
import 'state/theme_controller.dart';

class WorshipLyricsApp extends StatelessWidget {
  const WorshipLyricsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthService()),
        ChangeNotifierProvider(create: (_) => SettingsService()),
        ChangeNotifierProvider(create: (_) => ThemeController()),
        ChangeNotifierProvider(create: (_) => EditorChromeController()),
        ChangeNotifierProvider(create: (_) => UiChromeController()),
        ChangeNotifierProxyProvider<AuthService, SlideshowController>(
          create: (_) => SlideshowController(),
          update: (_, auth, slideshow) =>
              slideshow!..bindUser(auth.user?.id),
        ),
        Provider(create: (_) => CustomContentService()..fetch()),
        Provider(create: (_) => NavigationService()),
        Provider(create: (_) => ProfilesService()),
      ],
      child: Consumer<ThemeController>(
        builder: (context, themeController, _) {
          final auth = context.watch<AuthService>();
          // Splash while the stored session restores, so the auth gate
          // never flashes content before deciding.
          if (auth.loading) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppThemes.light(),
              darkTheme: AppThemes.dark(),
              themeMode: themeController.mode,
              home: const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          return _SignedOutBounce(
            child: MaterialApp.router(
              title: 'WorshipLyrics',
              debugShowCheckedModeBanner: false,
              theme: AppThemes.light(),
              darkTheme: AppThemes.dark(),
              themeMode: themeController.mode,
              routerConfig: AppRouter.router,
            ),
          );
        },
      ),
    );
  }
}

/// Bounces the user to /auth the moment the session ends mid-use (the
/// router redirect only fires on navigation, so sign-out needs this).
class _SignedOutBounce extends StatefulWidget {
  const _SignedOutBounce({required this.child});

  final Widget child;

  @override
  State<_SignedOutBounce> createState() => _SignedOutBounceState();
}

class _SignedOutBounceState extends State<_SignedOutBounce> {
  late final AuthService _auth;
  bool _wasAuthed = true;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthService>();
    _auth.addListener(_check);
    // Initial decision once the session has restored: signed-out users get
    // the small auth window; signed-in users ignore it entirely.
    _check();
  }

  @override
  void dispose() {
    _auth.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final authed = _auth.isAuthenticated;
    debugPrint('[gate] authed=$authed wasAuthed=$_wasAuthed');
    // The router may not have completed its first navigation yet when this
    // widget mounts (it wraps MaterialApp.router) — an empty match list
    // must not be touched (.last would throw).
    String loc = '';
    try {
      final config =
          AppRouter.router.routerDelegate.currentConfiguration;
      if (config != null && config.isNotEmpty) {
        loc = config.last.matchedLocation;
      }
    } catch (_) {
      loc = '';
    }
    if (!authed) {
      if (!loc.startsWith('/auth')) AppRouter.router.go('/auth');
      // Small window showing only the sign-in card.
      AppWindow.showAuthSize();
    } else {
      if (!_wasAuthed) {
        // Just signed in: restore the full desktop window.
        AppWindow.showDefaultSize();
      }
      // Sign-in navigation can race the auth event (the redirect guard
      // saw a momentarily-null session and bounced back to /auth) — move
      // forward now that we are authenticated.
      if (loc.startsWith('/auth')) AppRouter.router.go('/');
    }
    _wasAuthed = authed;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
