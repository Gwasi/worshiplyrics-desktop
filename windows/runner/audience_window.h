#ifndef RUNNER_AUDIENCE_WINDOW_H_
#define RUNNER_AUDIENCE_WINDOW_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <memory>
#include <vector>

#include "win32_window.h"

namespace flutter {
class FlutterViewController;
}  // namespace flutter

// Audience window (external display) - the Windows counterpart of the
// AppDelegate.swift audience window on macOS. Hosts a second FlutterEngine
// running the `audienceMain` entry point, borderless and fullscreen on the
// display that does not contain the presenter window (primary when only one
// display exists), and mirrors slide state / video transport commands pushed
// by the presenter engine over `com.worshiplyrics/audience_state`.
class AudienceWindow : public Win32Window {
 public:
  explicit AudienceWindow(HWND main_window);
  ~AudienceWindow() override;

  // Creates the window, engine and view, and places it fullscreen. Returns
  // false when Flutter could not start the audience engine.
  bool CreateAudienceWindow();

  // Stores and forwards a `state` payload to the audience Dart isolate. Replayed
  // when the Dart side reports ready (like AppDelegate.replayLastSync).
  void SendState(const flutter::EncodableMap& state);

  // Forwards a presenter transport action (`play` / `pause` / `seekTo`).
  // Queued until the audience Dart side reports ready.
  void SendVideoControl(const flutter::EncodableMap& video);

  // Destroys the native window and tears down the second engine.
  void Close();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void PlaceFullscreen();
  void ReplayState();
  void FlushPendingVideo();

  HWND main_window_ = nullptr;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      state_channel_;
  bool dart_ready_ = false;
  bool has_last_state_ = false;
  flutter::EncodableMap last_state_;
  std::vector<flutter::EncodableMap> pending_video_;
};

#endif  // RUNNER_AUDIENCE_WINDOW_H_
