# Vendored `media_kit_libs_windows_video` 1.0.11 (ARM64 patch)

Copied from `media_kit_libs_windows_video` 1.0.11 (MIT, see `LICENSE`) and
wired through `dependency_overrides` in the app's `pubspec.yaml`.

Only `windows/CMakeLists.txt` differs from upstream: it checks
`FLUTTER_TARGET_PLATFORM` and downloads the matching prebuilt SDK.

| Target | libmpv | ANGLE |
| --- | --- | --- |
| `windows-x64` | media-kit `2023-09-24` x86_64 (same as upstream 1.0.11) | `alexmercerind/flutter-windows-ANGLE-OpenGL-ES` v1.0.1 `ANGLE.7z` |
| `windows-arm64` | media-kit `libmpv-win32-video-cmake` `20241021` aarch64 | `talynone/flutter-windows-ANGLE-OpenGL-ES` v1.0.1 `ANGLE_WINARM64.7z` |

All archives are verified by MD5 before extraction. Builds only happen on a
native Windows ARM64 host (`flutter build windows --release` on
`windows-11-arm`), which makes Flutter target `windows-arm64`.
