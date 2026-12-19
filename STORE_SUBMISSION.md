# Microsoft Store submission (Windows)

The Store does not take the Inno Setup `.exe` from the Releases page — it takes
an **MSIX** package. Two nice consequences:

- **No code-signing certificate to buy.** Microsoft re-signs every certified
  MSIX with its own certificate, so customers install with no SmartScreen
  warning and no "unknown publisher".
- **Developer account is free** for individuals (the old $19 fee is waived in
  the new onboarding flow).

Certification takes up to 3 business days. After publishing, the Store handles
updates: bump the version and submit a new package.

## 1. Create the developer account

1. Go to **https://storedeveloper.microsoft.com** (must start here — other
   entry points show the legacy flow with the old fee).
2. **Get started for free** → **Individual** developer.
3. Sign in with a personal Microsoft account, verify identity with a
   government-issued ID + selfie, accept the App Developer Agreement.
4. You land in **Partner Center → Apps and games**.

## 2. Reserve the app name

Partner Center → **Apps and games** → **New product** → **App** →
reserve **WorshipLyrics** (or `WorshipLyrics.me`). This creates the product
with a draft submission.

## 3. Copy the three identity values

Product → **Product identity** (or *View app identity details*). The package
manifest must match these **exactly, case-sensitive**:

| Partner Center field | GitHub repository variable | Example shape |
|---|---|---|
| Package/Identity/Name | `MSIX_IDENTITY_NAME` | `12345Gwasi.WorshipLyrics` |
| Package/Identity/Publisher | `MSIX_PUBLISHER` | `CN=1A2B3C4D-5E6F-7890-ABCD-EF1234567890` |
| Package/Properties/PublisherDisplayName | `MSIX_PUBLISHER_DISPLAY_NAME` | `Gwasi` (your publisher display name) |

Set them once on the repo (Settings → Secrets and variables → Actions →
**Variables**):

```sh
gh variable set MSIX_IDENTITY_NAME          --body "..." -R Gwasi/worshiplyrics-desktop
gh variable set MSIX_PUBLISHER              --body "CN=..." -R Gwasi/worshiplyrics-desktop
gh variable set MSIX_PUBLISHER_DISPLAY_NAME --body "..." -R Gwasi/worshiplyrics-desktop
```

## 4. Build the MSIX

The MSIX build must run on Windows (`makeappx`/`signtool` do not exist on
macOS). The CI workflow does it on a Windows runner:

```sh
gh workflow run build-msix.yml -R Gwasi/worshiplyrics-desktop
gh run watch -R Gwasi/worshiplyrics-desktop
gh run download -R Gwasi/worshiplyrics-desktop -n WorshipLyrics-windows-x64-msix -D ./msix-out
```

Result: `dist/WorshipLyrics-1.0.0-windows-x64.msix` (x64, unsigned — uploaded
as the `WorshipLyrics-windows-x64-msix` artifact).

The config lives in `pubspec.yaml` under `msix_config:`; the workflow
overrides the Store identity and signing flags with the variables above.

### Local sideload build (optional)

On a Windows PC with Flutter, `dart run msix:create` builds and **test-signs**
the MSIX with the `msix` package's development certificate (and trusts it on
that PC) so you can install it locally without the Store:

```powershell
flutter pub get
dart run msix:create
```

Do **not** distribute that sideload package — its certificate is not trusted
on other machines. For the Store, always use the CI artifact.

## 5. Test before submitting

On a clean Windows 11 VM/machine:

1. Install the package: `Add-AppxPackage .\WorshipLyrics-1.0.0-windows-x64.msix`
   (a locally built sideload package also works).
2. Run the **Windows App Certification Kit** (WACK) — installed with the
   Windows SDK, or via *Windows App Cert Kit* in the Start menu:
   ```powershell
   appcert.exe reset
   appcert.exe test -appxpackagepath .\WorshipLyrics-1.0.0-windows-x64.msix -reportoutputpath .\wack-report.xml
   ```
3. Check the things reviewers check: launches, sign-in against the live
   Supabase backend, slideshow + YouTube backgrounds play, lyrics/chords load,
   offline mode, uninstall from Settings → Apps.

## 6. Submit for certification

Partner Center → product → **Start submission**. Complete every section:

| Section | What to enter |
|---|---|
| **Pricing and availability** | Free; markets as desired; public audience |
| **Properties** | Category: *Music* (secondary: *Personalization* or *Productivity*). **Privacy policy URL — required** for packaged desktop apps (see below). Website: `https://worshiplyrics.me` |
| **Age ratings** | Complete the questionnaire (faith/lyrics app; no violence, gambling, etc.) |
| **Packages** | Upload `WorshipLyrics-1.0.0-windows-x64.msix` from step 4. Wait until it shows **Validated** |
| **Store listing** | Description + at least 1 screenshot (4 recommended, 1366×768 or larger, 16:9 PNG — capture on Windows: slideshow with video background, deck editor, lyric view, news feed). **Store logo 50×50**: `windows/store/store_logo_50.png`. **Tile 300×300**: `windows/store/tile_300.png`. Feature bullets, keywords optional |
| **Submission options** | Notes for certification (see below); restricted capabilities: none |

### Notes for certification (paste and adapt)

> WorshipLyrics.me is a worship-lyrics and chord-sheet app that shares its
> backend with https://worshiplyrics.me. A free account is required to view
> personal favorites and saved content; public lyrics, chords and hymns are
> browsable after signing in through the app. Internet access is used only for
> the Supabase backend, images and YouTube playback. The news feed shows
> posts created by users; content is admin-moderated and users can report
> posts in-app. YouTube backgrounds play through a bundled loopback-served
> IFrame page on macOS and through native playback on Windows (no third-party
> browser window). The app requires the WebView2 Evergreen runtime on
> Windows 10 (included in Windows 11).

### Privacy policy

The Store requires a privacy-policy URL for packaged desktop apps even when
little data is collected. Publish one (e.g. `https://worshiplyrics.me/privacy`
or a GitHub Pages file) covering: account email, profile display name/avatar,
content you create (lyrics, chord sheets, decks, posts, comments), storage
(Supabase), contact address, and deletion (Account Settings → sign out /
request deletion). Start from this outline:

```md
# WorshipLyrics.me Privacy Policy
We collect the email address and display name you sign in with, and the
content you create (lyrics, chord sheets, hymns, slide decks, posts,
comments, favorites). Data is stored with Supabase and used only to run the
app. We do not sell data and do not run ads or third-party analytics.
Signing out clears local cached data on your device (Settings → Clear cache).
To delete your account and data, email <you@worshiplyrics.me>.
Contact: <you@worshiplyrics.me>
```

## 7. After submission

- Certification: up to **3 business days**. You get a report; if it fails, fix
  and resubmit (the package version can be unchanged if the previous one was
  never published; otherwise bump it).
- On approval, Microsoft signs the MSIX and publishes the listing within
  ~15 minutes.
- **Updates:** bump `version:` in `pubspec.yaml` and `msix_version:` under
  `msix_config:` (four parts, e.g. `1.0.1.0`), update the output name in
  `build-msix.yml`, push, and create a new submission with the new `.msix`.

## Restricted capability: `runFullTrust` (justification)

Partner Center flags `runFullTrust` as a restricted capability on every
submission and asks why it is needed. This is expected for a packaged Win32
(Desktop Bridge) app, not a rejection: the manifest launches the process with
`EntryPoint="Windows.FullTrustApplication"`, which requires the capability.
Removing it makes the package unable to start.

Paste this justification:

> WorshipLyrics.me is a native Win32 desktop application built with Flutter and
> packaged as MSIX using the standard `Windows.FullTrustApplication` entry
> point, which the MSIX packaging model requires for any non-UWP desktop app.
> The full-trust process is needed so the app can: render with its own graphics
> engine (Impeller/Direct3D) instead of XAML; play video and audio through the
> bundled libmpv engine; keep its offline-first SQLite cache in the user's local
> AppData folder; and open a second, full-screen presentation window on an
> external display for church projection. The app uses no restricted Win32
> APIs, installs no services or drivers, does not modify system settings, and
> does not run at startup. `runFullTrust` is declared solely because it is
> mandatory for launching a packaged Win32 desktop app; removing it would
> prevent the app from starting at all.

## Review-risk notes for this app

- **User-generated content** (news feed, comments): Store policies expect
  reporting/blocking and moderation for UGC apps. The app has admin moderation
  through the web admin panel; mention it in the certification notes.
- **Account deletion**: if reviewers ask, point to Account Settings and the
  contact email in the privacy policy.
- **Bundled binaries**: `libmpv-2.dll` (media_kit), `sqlite3.dll` and the
  Visual C++ runtime DLLs ship inside the MSIX — normal for full-trust Win32
  packages.
- **WebView2**: the `flutter_inappwebview_windows` plugin is not used for
  playback on Windows (native mpv is), and the WebView2 loader is bundled.

## Optional: winget (no review, no account)

To offer `winget install Gwasi.WorshipLyrics` while the Store submission is
in review, add a manifest to the `microsoft/winget-pkgs` repo pointing at the
GitHub Release `.exe` (InstallerType `inno`). That does not sign the installer
— SmartScreen still applies.
