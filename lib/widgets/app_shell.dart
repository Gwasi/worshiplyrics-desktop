import 'package:cached_network_image/cached_network_image.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../services/platform_services.dart';
import '../state/editor_chrome.dart';
import '../state/ui_chrome.dart';
import '../state/slideshow_controller.dart';
import '../state/theme_controller.dart';
import 'slideshow_presentation_overlay.dart';
import 'slideshow_queue_sidebar.dart';
import 'theme_toggle.dart';
import '../services/image_cache.dart';

/// App shell — mirrors AppContent in src/App.tsx: sticky header, page
/// content, footer (inside pages) and the fixed bottom menu bar. The header
/// hides while the canvas editor is open; the bottom bar hides in editor or
/// slideshow mode.
/// Width of the docked slideshow-queue sidebar (right-side bar), including
/// its slide-in/out animation in [AppShell].
const double _queueSidebarWidth = 340;

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final editorOpen = context.watch<EditorChromeController>().editorOpen;
    final isInSlideshow =
        context.watch<SlideshowController>().isInSlideshow;

    if (auth.loading) {
      return const Scaffold(
        body: Center(child: Text('Loading...')),
      );
    }

    final dockVisible = !editorOpen && !isInSlideshow;
    final ui = context.watch<UiChromeController>();

    return Scaffold(
      body: Stack(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    if (!editorOpen) const _AppHeader(),
                    // No reserved clearance: content extends behind the
                    // dock, which floats over it (macOS-dock behaviour).
                    Expanded(child: child),
                  ],
                ),
              ),
              // Slideshow queue as a docked right-side bar (not a popup).
              // Slides in/out from the right edge: the clip window widens
              // while the fixed-width sidebar stays anchored to the right,
              // so it appears to glide in rather than pop.
              if (dockVisible)
                ClipRect(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      begin: 0,
                      end: ui.queueSidebarOpen ? _queueSidebarWidth : 0,
                    ),
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    builder: (context, width, _) {
                      final closed = width < 1;
                      return SizedBox(
                        width: width,
                        child: OverflowBox(
                          alignment: Alignment.centerRight,
                          maxWidth: _queueSidebarWidth,
                          child: IgnorePointer(
                            ignoring: closed,
                            child: ExcludeFocus(
                              excluding: closed,
                              child: SlideshowQueueSidebar(
                                onClose: ui.toggleQueueSidebar,
                                width: _queueSidebarWidth,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
          // macOS-Dock-style floating navigation.
          if (dockVisible)
            const Align(
              alignment: Alignment.bottomCenter,
              child: _BottomMenuBar(),
            ),
          // Fullscreen presentation overlay (mirrors <SlideshowPresentation />
          // mounted in the web AppContent).
          if (isInSlideshow) const SlideshowPresentationOverlay(),
        ],
      ),
    );
  }
}

class _AppHeader extends StatefulWidget {
  const _AppHeader();

  @override
  State<_AppHeader> createState() => _AppHeaderState();
}

class _AppHeaderState extends State<_AppHeader> {

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final settings = context.watch<SettingsService>();
    final slideshow = context.watch<SlideshowController>();
    final ui = context.watch<UiChromeController>();
    final theme = Theme.of(context);
    final logoUrl = settings.getSetting('logo_url', '');
    final siteTitle =
        settings.getSetting('site_title', 'WorshipLyrics.Me');

    return Stack(
      children: [
        Container(
          height: 48,
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outline),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          _HeaderLogo(logoUrl: logoUrl),
          const SizedBox(width: 8),
          Text(
            siteTitle,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          // Slideshow queue button (moved here from the lyrics page header).
          if (slideshow.queue.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ActionChip(
                backgroundColor: Colors.red,
                side: const BorderSide(color: Colors.red),
                avatar: const Icon(Icons.playlist_play,
                    size: 16, color: Colors.white),
                label: Text(
                  'Slideshow (${slideshow.queue.length})',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600),
                ),
                onPressed: () => ui.toggleQueueSidebar(),
              ),
            ),
          if (auth.isAuthenticated)
            IconButton(
              icon: const Icon(Icons.settings, size: 18),
              tooltip: 'Account settings',
              onPressed: () => context.go('/account-settings'),
            ),
          IconButton(
            icon: const Icon(Icons.help_outline, size: 20),
            tooltip: 'Help',
            onPressed: () => context.go('/help'),
          ),
          _ProfileAvatarButton(auth: auth),
          const ThemeToggle(),
          const SizedBox(width: 8),
        ],
          ),
        ),
        ],
    );
  }
}

class _HeaderLogo extends StatelessWidget {
  const _HeaderLogo({required this.logoUrl});
  final String logoUrl;

  @override
  Widget build(BuildContext context) {
    const fallback = AssetImage('assets/images/logo.png');
    Widget image;
    if (logoUrl.startsWith('http')) {
      image = CachedNetworkImage(
                cacheManager: AppImageCache.instance,
                imageUrl: logoUrl,
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => Image(image: fallback, width: 32, height: 32),
      );
    } else {
      image = Image(image: fallback, width: 32, height: 32, errorBuilder: (_, _, _) => const Icon(Icons.music_note, size: 28));
    }
    return ClipRRect(borderRadius: BorderRadius.circular(8), child: image);
  }
}

class _ProfileAvatarButton extends StatelessWidget {
  const _ProfileAvatarButton({required this.auth});
  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final photo = auth.profilePhoto ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: 'Profile',
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.go('/profile'),
          child: CircleAvatar(
            radius: 16,
            backgroundColor: theme.colorScheme.secondary,
            foregroundImage:
                photo.startsWith('http') ? NetworkImage(photo) : null,
            child: Text(
              auth.initials,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating macOS-Dock-style bottom navigation: frosted pill, rounded
/// app-icon tiles with per-section colors, hover magnification (Dock
/// effect), hover labels and a running-app dot under the active section.
class _BottomMenuBar extends StatefulWidget {
  const _BottomMenuBar();

  @override
  State<_BottomMenuBar> createState() => _BottomMenuBarState();
}

class _BottomMenuBarState extends State<_BottomMenuBar> {
  int _hover = -1;

  /// Shelf width: tiles + gaps + inner padding (shrink-wrapped, not
  /// window-wide).
  static const double _tile = 46;
  static const double _gap = 10;
  static const double _pad = 14;
  static double get _shelfWidth =>
      5 * _tile + 4 * _gap + 2 * _pad;

  static const _items = <({
    String route,
    IconData icon,
    String label,
  })>[
    (
      route: '/lyrics',
      icon: Icons.article_outlined,
      label: 'Lyrics',
    ),
    (
      route: '/chords',
      icon: Icons.piano_outlined,
      label: 'Chords',
    ),
    (
      route: '/',
      icon: Icons.home_outlined,
      label: 'Home',
    ),
    (
      route: '/hymns',
      icon: Icons.menu_book_outlined,
      label: 'Hymns',
    ),
    (
      route: '/canvases',
      icon: Icons.dashboard_customize_outlined,
      label: 'Decks',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    final theme = Theme.of(context);

    // Two unclipped layers: the frosted shelf (fixed size) and the icon
    // row on top of it. Icons are NOT clipped, so magnified tiles rise
    // above the shelf edge like the real macOS dock instead of cutting off.
    // macOS Tahoe / Golden Gate style: a floating, fully-rounded Liquid
    // Glass pill built from layered translucency — backdrop blur, tinted
    // glass body, specular top edge, refracted rim light, depth shadow.
    // The dock look is theme-independent: the same bright frosted shelf,
    // white tiles and black glyphs in light AND dark themes (operator
    // request — matches the reference screenshot).
    // NOTE: no Center here — the shell's Align(bottomCenter) positions and
    // centers this widget; an expanding Center inside would re-center the
    // pill in the middle of the window.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
        // Layered glass shelf: rounded top, flat bottom, flush to the
        // bottom edge of the window and centered.
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: Container(
              width: _shelfWidth,
              height: 66,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    // Bright frosted glass in both themes.
                    Colors.white.withValues(alpha: 0.60),
                    Colors.white.withValues(alpha: 0.32),
                    Colors.white.withValues(alpha: 0.42),
                  ],
                  stops: const [0.0, 0.55, 1.0],
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.65),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Icons sitting on top of the shelf (overflow allowed).
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 14, right: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                MouseRegion(
                  onEnter: (_) => setState(() => _hover = i),
                  onExit: (_) => setState(() {
                    if (_hover == i) _hover = -1;
                  }),
                  child: _DockItem(
                    item: _items[i],
                    active: _isActive(location, _items[i].route),
                    scale: _scaleFor(i),
                  ),
                ),
              ],
            ],
          ),
        ),
          ],
        ),
    );
  }

  /// Dock magnification: hovered tile grows, neighbours slightly less.
  double _scaleFor(int i) {
    if (_hover < 0) return 1.0;
    final d = (i - _hover).abs();
    if (d == 0) return 1.32;
    if (d == 1) return 1.12;
    return 1.0;
  }

  static bool _isActive(String location, String route) {
    if (route == '/') return location == '/';
    return location == route || location.startsWith('$route/');
  }
}

class _DockItem extends StatefulWidget {
  const _DockItem({
    required this.item,
    required this.active,
    required this.scale,
  });

  final ({String route, IconData icon, String label}) item;
  final bool active;
  final double scale;

  @override
  State<_DockItem> createState() => _DockItemState();
}

class _DockItemState extends State<_DockItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final target = _pressed ? 0.92 : widget.scale;
    return Tooltip(
      message: widget.item.label,
      waitDuration: const Duration(milliseconds: 250),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () => context.go(widget.item.route),
        child: AnimatedScale(
          scale: target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  // Monochrome glass tiles: white body + black glyph in
                  // BOTH themes (operator request — theme-independent).
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0.96),
                      Colors.white.withValues(alpha: 0.80),
                      Colors.white.withValues(alpha: 0.90),
                    ],
                    stops: const [0.0, 0.35, 1.0],
                  ),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                      color: Colors.black.withValues(alpha: 0.14),
                      width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(widget.item.icon,
                    size: 26, color: Colors.black),
              ),
              const SizedBox(height: 4),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.active
                      ? Colors.black
                      : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
