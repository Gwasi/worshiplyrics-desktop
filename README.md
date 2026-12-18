# WorshipLyrics — Native Desktop App

A **native, cross-platform desktop rebuild** of the WorshipLyrics web app
([divine-melody repo](https://github.com/Gwasi/divine-melody)), built with
**Flutter** (no webview — fully native rendering via Impeller/Skia) and the
official **supabase_flutter** client. It talks to the **same Supabase backend**
as the website, so accounts, lyrics, chords, hymns, decks and the news feed are
shared between web and desktop.

> The sibling folder `../src` (this repo clone) is the React web app kept as
> the reference spec for the port.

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

### Known platform tradeoffs (no-webview constraint)

1. **YouTube playback**: the web embeds YouTube iframes. Native apps can't
   embed without a webview, so videos show their thumbnail and open in the
   system browser on tap (lyric view, posts, slideshow backgrounds).
2. **Projector second window**: the web opens a popup and syncs via
   BroadcastChannel. The native "Present on 2nd Screen" runs the fullscreen
   `/present` page in the same window (move it to your second monitor /
   fullscreen). Both views read the same in-process `SlideshowController`.
3. **Email confirmation / password reset links** open in the browser (same as
   the web); after confirming, sign in inside the app.
4. **Offline chord-sheet queue** (web's localStorage offline mode) is not
   ported in v1 — the app is online-first like its Supabase backend.

## Build status

See `../BUILD_STATUS.md` for the latest integration/compile status.
