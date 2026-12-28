# media_kit_video (WorshipLyrics local patch)

Vendored copy of `media_kit_video` 2.0.1 (MIT, see `LICENSE`), used through
`dependency_overrides` in the app's `pubspec.yaml`.

## Why

The app opens a second Flutter engine/window for the audience (external
display) presentation. Upstream's Windows plugin keeps a single static
`MediaKitVideoPlugin* instance_` and subclasses one window procedure through
`GetAncestor(..., GA_ROOT)`:

- when the second engine registers the plugin, `instance_` points at the
  audience plugin, so main-thread video resize tasks posted to the presenter
  window stop being processed for the presenter engine;
- when the audience window closes, its plugin restores the audience window's
  procedure and clears `instance_`, leaving the presenter window's subclassed
  procedure with no instance (it falls through to `DefWindowProc`, breaking
  window messages and shutdown).

## Patch

`windows/media_kit_video_plugin.{h,cc}`:

- removed the static `instance_` member;
- subclasses each engine's own Flutter view window
  (`registrar->GetView()->GetNativeWindow()`) and tracks plugin instances in a
  per-HWND map (platform thread only) so every engine keeps its own task queue
  and restores only its own window procedure.

`windows/video_output_manager.{h,cc}`:

- `RenderThreadPool()` returns one process-wide single-worker `ThreadPool`
  shared by every engine's `VideoOutputManager` (intentionally leaked so it
  outlives detached manager threads during engine shutdown). Upstream keeps one
  pool per `VideoOutputManager`; with the audience engine that puts two threads
  in ANGLE/EGL/libmpv at once, which the header's own thread-safety note warns
  against and which crashes on concurrent create/resize (media-kit#1383).

`windows/angle_surface_manager.cc`:

- `SetSize` and the destructor hold the surface's Win32 mutex while D3D/EGL
  resources are recreated or torn down, keeping Flutter's raster-thread
  `Read` from touching textures mid-recreation.

Everything else is unchanged from the published 2.0.1 package.
