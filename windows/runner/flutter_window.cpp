#include "flutter_window.h"

#include <optional>
#include <string>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "runner_log.h"

namespace {

// Posted to the presenter window to tear down the audience engine after the
// Dart `close` method call has returned.
constexpr UINT kCloseAudienceMessage = WM_APP + 42;

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  RegisterChannels();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::RegisterChannels() {
  auto* messenger = flutter_controller_->engine()->messenger();
  audience_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "com.worshiplyrics/audience",
          &flutter::StandardMethodCodec::GetInstance());
  audience_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "open") {
          OpenAudience();
          result->Success(
              flutter::EncodableValue(audience_window_ != nullptr));
        } else if (method == "sync") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args && audience_window_) {
            audience_window_->SendState(*args);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (method == "video") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args && audience_window_) {
            audience_window_->SendVideoControl(*args);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (method == "close") {
          result->Success(flutter::EncodableValue(true));
          if (audience_window_ && !close_pending_) {
            close_pending_ = true;
            PostMessageW(GetHandle(), kCloseAudienceMessage, 0, 0);
          }
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::OpenAudience() {
  if (close_pending_) {
    // A close posted from a previous session has not been pumped yet:
    // finish it now so the new session starts from a clean window.
    close_pending_ = false;
    CloseAudience();
  }
  if (audience_window_) {
    RunnerLog("audience: open ignored - window already exists");
    return;
  }
  RunnerLog("audience: open");
  auto window = std::make_unique<AudienceWindow>(GetHandle());
  if (!window->CreateAudienceWindow()) {
    RunnerLog("audience: window creation failed");
    return;
  }
  audience_window_ = std::move(window);
}

void FlutterWindow::CloseAudience() {
  if (!audience_window_) {
    return;
  }
  RunnerLog("audience: close");
  audience_window_->Close();
  audience_window_.reset();
}

void FlutterWindow::OnDestroy() {
  close_pending_ = false;
  CloseAudience();
  if (audience_channel_) {
    audience_channel_->SetMethodCallHandler(nullptr);
    audience_channel_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case kCloseAudienceMessage:
      if (close_pending_) {
        close_pending_ = false;
        CloseAudience();
      }
      return 0;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
