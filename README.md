# WorshipLyrics — Native Desktop App

A **native, cross-platform desktop rebuild** of the WorshipLyrics web app
([divine-melody repo](https://github.com/Gwasi/divine-melody)), built with
**Flutter** (no webview — fully native rendering via Impeller/Skia) and the
official **supabase_flutter** client. It talks to the **same Supabase backend**
as the website, so accounts, lyrics, chords, hymns, decks and the news feed are
shared between web and desktop.

> The React web app it mirrors lives in
> [Gwasi/divine-melody](https://github.com/Gwasi/divine-melody).

## Download

Installers are attached to [Releases](../../releases):

| Platform | File | Notes |
|---|---|---|
| macOS 11+ (Intel + Apple Silicon) | `WorshipLyrics-1.0.0-universal.dmg` | Ad-hoc signed — first run: right-click → **Open** |
| Windows 10/11 x64 | `WorshipLyrics-1.0.0-windows-x64-setup.exe` | Inno Setup installer; bundles the SQLite engine |
| Any (source) | `WorshipLyrics-1.0.0-windows-src.zip` | Full source kit for building locally |

SHA-256 checksums for every asset are in `WorshipLyrics-1.0.0-checksums.txt`.

## Platforms

- **macOS** (primary — built and tested here)
- **Windows** and **Linux** (same codebase; `flutter build windows/linux`)

## Run it

```sh
cd native
flutter pub get
flutter run -d macos        # development
flutter build macos         # release .app
```

The built app lands in `native/build/macos/build/xxx.app` (and a `.dmg` via
`flutter build macos -- --target-cpu native` + `hdiutil`, or Xcode archive).

## Architecture

```
native/lib/
  main.dart                     Supabase.initialize + runApp
  app.dart                      providers (auth, settings, theme, slideshow, editor chrome)
  router.dart                   go_router — mirrors the web react-router table 1:1
  core/
    supabase_config.dart        same URL + publishable key as the web client
    theme.dart                  dark/light ThemeData from the web CSS tokens
                                (HSL values ported from src/index.css), plus
                                chord/lyric/measure/sheet semantic colors
    utils.dart                  createSlug, hymn sorting/filtering/numbering,
                                first-lyric tutorial rules, canManageCanvas,
                                resolveLyricLanguage
    transpose.dart              chromatic chord transposition
    lisu_keyboard.dart          Microsoft "Lisu (Basic)" physical-key mapping
                                (ꓪ ꓰ ꓣ …) for canvas text editing
    time_ago.dart               relative timestamps
  models/                       typed rows + JSON codecs compatible with the
                                web's Supabase schema (lyrics, chord_sheets,
                                canvases/slides/elements, posts, comments,
                                profiles, favorites, slideshow_queue, …)
  services/                     Supabase data access mirroring the web hooks
                                (useLyrics, useCanvases, usePosts, imgbb upload, …)
  state/                        ThemeController ('chord-app-theme' pref),
                                SlideshowController (queue + presentation),
                                EditorChromeController (hides shell chrome)
  features/                     one folder per web page area:
    home/ news/ auth/ lyrics/ chords/ canvases/ slideshow/
    explorer/ favorites/ profile/ admin/ settings/ help
  widgets/                      app shell (header + bottom menu bar), footer +
                                contact form, slideshow queue dialog, toasts
```

## Parity notes (web → desktop)

- **Routes** match the web table (`/`, `/lyrics/:lang`, `/lyrics/:slug`,
  `/chords`, `/chord/:slug`, `/canvases`, `/hymns`, `/decks/:id`, `/present`,
  `/auth`, `/profile`, `/user/:userId`, `/admin`, `/account-settings`, …).
- **Business rules from AGENTS.md are honored**: shared canvas editor for
  decks & hymns separated by `canvases.kind`, duplication preserves kind,
  `canManageCanvas` for owner/admin controls, hymn publication lists derived
  from `is_public`, first-lyric tutorial gates creation (account-scoped count,
  ordered steps, save cannot bypass), language resolved via
  `resolveLyricLanguage`, Lisu typing maps physical keys in the canvas editor.
- **Dark theme is the default** (same as web), toggle persisted under the
  same key `chord-app-theme`.
- **Lisu (Fraser) script**: `Lisu Makrain` font bundled in
  `assets/fonts/` and used as a fontFamilyFallback; Burmese renders via
  system fonts (macOS ships Myanmar fonts; Padauk/Noto can be added for
  Windows/Linux if needed).

### Platform notes (no-webview constraint)

1. **YouTube playback** is native everywhere: backgrounds, the lyric audio
   player, and the news-feed player all render in-app. The one approved
   browser layer is the IFrame player page, bundled in `assets/` and served
   from an in-app loopback HTTP server (a `file://` origin makes YouTube
   reject the embed with error 153). macOS uses `video_player`/AVFoundation;
   Windows uses `media_kit` (mpv), which has no Windows-less alternative.
2. **Second screen**: "Present On External Display" opens a real second
   `NSWindow` driven by a second Flutter engine (`audienceMain` entry point),
   while the main window keeps a PowerPoint-style presenter view (current +
   next slide, notes, timer). Windows and Linux fall back to in-app
   fullscreen — move the window to the projector and press F11-equivalent.
3. **Email confirmation / password reset links** open in the browser (same as
   the web); after confirming, sign in inside the app.
4. **Offline-first**: local SQLite cache, local saves, push-on-reconnect, plus
   a pending-upload queue that parks image bytes in
   `<app documents>/pending_uploads/` and swaps them for real URLs once the
   network returns.

## Building

```sh
flutter pub get

# macOS (universal)
flutter build macos --release

# Windows (on a Windows machine, or via the CI workflow)
powershell -ExecutionPolicy Bypass -File windows\build_installer.ps1
```

CI: `.github/workflows/build-windows.yml` and `build-macos.yml` rebuild both
installers on GitHub runners (manual dispatch, or on a `v*` tag).
`build-msix.yml` produces the **Microsoft Store MSIX** — see
[`STORE_SUBMISSION.md`](STORE_SUBMISSION.md) (free developer account, Microsoft
signs the package, no code-signing certificate needed).

