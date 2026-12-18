# WorshipLyrics — Windows smoke test

Run through this on a Windows machine after building
(`powershell -ExecutionPolicy Bypass -File windows\build_installer.ps1`).
Every item below was fixed or verified during the macOS troubleshooting
rounds; these are the ones to re-confirm on Windows.

## Platform differences (by design)
- **External-display presentation window is macOS-only** (native second
  window). On Windows, "Present on 2nd Screen" falls back to the in-app
  fullscreen slideshow; the presenter view still works in-window.
- **YouTube playback on Windows is native (mpv via media_kit), not the
  webview layer** (flutter_inappwebview has no Windows build): feed videos,
  slide video backgrounds and the lyric audio player all extract streams
  and play them natively — same content as macOS. Videos YouTube serves
  as adaptive streams only (no combined stream) show "Open in YouTube"
  on Windows; on macOS those play through the webview layer.
- **Video surfaces**: the feed player now renders picture on every
  platform (previously audio-only on macOS) — verify video+audio on both.

## Checklist
1. **Auth gate** — launch shows splash, then Sign In / Sign Up; sign in lands in the app; sign out returns to auth.
2. **Lyrics** — list loads; "Add to SlideShow" works; open a lyric; the YouTube audio player plays, seeks, ±10s.
3. **News feed** — post a message (appears instantly); delete it (card disappears instantly); like/comment; a post with a YouTube link plays or offers "Open in YouTube".
4. **Chords** — list, open sheet, create/edit a chord sheet.
5. **Decks/hymns editor** — open a deck: Slide Navigator shows thumbnails; **+** adds a slide; zoom in/out does NOT stretch content; drag/resize/rotate elements; inline text edit; Save persists (reopen to verify).
6. **Slideshow** — fullscreen overlay with keys (←/→/Space/B/Esc); queue sidebar slides in/out; "Present on 2nd Screen" → in-app fullscreen (Windows fallback).
7. **Themes** — light/dark toggle; dock looks identical in both.
8. **Sync/live** — post or delete on the web app → native feed updates within a sync cycle without reopening.
9. **Offline** — disconnect network: cached content still opens; new posts queue and push on reconnect.
10. **Installer** — setup exe installs, desktop + start-menu shortcuts, launches, uninstall clean.
11. **Database** — app opens its offline cache on Windows (sqlite3.dll bundled next to the exe; if the feed/lyrics stay empty after restart, check `sqlite3.dll` is present and reload).
