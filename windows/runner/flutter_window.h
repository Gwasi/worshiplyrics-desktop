#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "audience_window.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void RegisterChannels();
  void OpenAudience();
  void CloseAudience();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Presentation / external-display channel (com.worshiplyrics/audience):
  // opens the second window + engine running audienceMain and forwards the
  // presenter's slide state and video transport commands to it.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      audience_channel_;
  std::unique_ptr<AudienceWindow> audience_window_;

  // Close is deferred to the next message-loop turn so the second engine is
  // not torn down while the presenter engine's platform callback is on the
  // stack (both engines share the platform thread).
  bool close_pending_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
