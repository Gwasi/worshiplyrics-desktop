#include "audience_window.h"

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include <media_kit_video/media_kit_video_plugin_c_api.h>

#include "runner_log.h"

namespace {

struct MonitorChoice {
  HMONITOR handle = nullptr;
  RECT rect{};
  bool primary = false;
};

BOOL CALLBACK CollectMonitors(HMONITOR monitor, HDC, LPRECT, LPARAM lparam) {
  auto* monitors = reinterpret_cast<std::vector<MonitorChoice>*>(lparam);
  MONITORINFO info{};
  info.cbSize = sizeof(MONITORINFO);
  if (GetMonitorInfoW(monitor, &info)) {
    MonitorChoice choice;
    choice.handle = monitor;
    choice.rect = info.rcMonitor;
    choice.primary = (info.dwFlags & MONITORINFOF_PRIMARY) != 0;
    monitors->push_back(choice);
    RunnerLog("audience: monitor " +
              std::string(choice.primary ? "primary" : "external") + " " +
              std::to_string(info.rcMonitor.right - info.rcMonitor.left) +
              "x" +
              std::to_string(info.rcMonitor.bottom - info.rcMonitor.top) +
              " at " + std::to_string(info.rcMonitor.left) + "," +
              std::to_string(info.rcMonitor.top));
  }
  return TRUE;
}

// Picks the display that should show the audience slides: ideally an external
// (non-primary) monitor that does not hold the presenter window. Falls back to
// any monitor other than the presenter's, then to the primary monitor when
// only one display is attached (same single-display fallback as macOS).
MonitorChoice PickAudienceMonitor(HWND main_window) {
  std::vector<MonitorChoice> monitors;
  EnumDisplayMonitors(nullptr, nullptr, CollectMonitors,
                      reinterpret_cast<LPARAM>(&monitors));
  if (monitors.empty()) {
    MonitorChoice fallback;
    fallback.rect = RECT{0, 0, GetSystemMetrics(SM_CXSCREEN),
                         GetSystemMetrics(SM_CYSCREEN)};
    fallback.primary = true;
    return fallback;
  }

  HMONITOR main_monitor =
      main_window ? MonitorFromWindow(main_window, MONITOR_DEFAULTTONEAREST)
                  : nullptr;

  for (const auto& monitor : monitors) {
    if (!monitor.primary && monitor.handle != main_monitor) {
      return monitor;
    }
  }
  for (const auto& monitor : monitors) {
    if (monitor.handle != main_monitor) {
      return monitor;
    }
  }
  for (const auto& monitor : monitors) {
    if (!monitor.primary) {
      return monitor;
    }
  }
  return monitors.front();
}

}  // namespace

AudienceWindow::AudienceWindow(HWND main_window) : main_window_(main_window) {}

AudienceWindow::~AudienceWindow() = default;

bool AudienceWindow::CreateAudienceWindow() {
  if (!Create(L"WorshipLyrics Presentation", Point(60, 60),
              Size(1280, 720))) {
    RunnerLog("audience: native window creation failed");
    return false;
  }
  return true;
}

bool AudienceWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  // Place borderless-fullscreen on the target display before creating the
  // engine so the Flutter view starts at the monitor's size and stays hidden
  // until the first frame is ready.
  PlaceFullscreen();

  RECT frame = GetClientArea();
  const int width = static_cast<int>(frame.right - frame.left);
  const int height = static_cast<int>(frame.bottom - frame.top);

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint("audienceMain");
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      width, height, project);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    RunnerLog("audience: FlutterViewController creation failed");
    flutter_controller_ = nullptr;
    return false;
  }
  // The audience app only needs the video texture plugin; the rest of the
  // generated registrant (deep links, webview, URL launcher, connectivity)
  // is presenter-window functionality and is not needed in a second engine.
  MediaKitVideoPluginCApiRegisterWithRegistrar(
      flutter_controller_->engine()->GetRegistrarForPlugin(
          "MediaKitVideoPluginCApi"));
  RunnerLog("audience: video plugin registered");
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  // SetChildContent focuses the audience view; hand keyboard focus straight
  // back to the presenter window's view so typing/shortcuts keep working
  // there while presenting.
  if (main_window_) {
    HWND presenter_content = GetWindow(main_window_, GW_CHILD);
    SetFocus(presenter_content ? presenter_content : main_window_);
  }

  state_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.worshiplyrics/audience_state",
          &flutter::StandardMethodCodec::GetInstance());
  state_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "ready") {
          RunnerLog("audience: dart side ready");
          dart_ready_ = true;
          ReplayState();
          FlushPendingVideo();
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });

  // The window is hidden until the first frame is ready; it is shown without
  // activation so keyboard focus stays on the presenter window.
  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    HWND handle = GetHandle();
    if (!handle) {
      return;
    }
    ShowWindow(handle, SW_SHOWNOACTIVATE);
  });
  flutter_controller_->ForceRedraw();

  RunnerLog("audience: engine created");
  return true;
}

void AudienceWindow::PlaceFullscreen() {
  HWND handle = GetHandle();
  if (!handle) {
    return;
  }
  MonitorChoice monitor = PickAudienceMonitor(main_window_);
  const int x = static_cast<int>(monitor.rect.left);
  const int y = static_cast<int>(monitor.rect.top);
  const int width = static_cast<int>(monitor.rect.right - monitor.rect.left);
  const int height = static_cast<int>(monitor.rect.bottom - monitor.rect.top);
  if (width <= 0 || height <= 0) {
    RunnerLog("audience: invalid monitor bounds");
    return;
  }

  // Borderless, topmost and non-activating: covers the whole target display
  // (including its taskbar), never takes keyboard focus from presenter view,
  // and stays in the background task switcher out of the way. Preserve
  // WS_VISIBLE so a re-place (WM_DPICHANGED / WM_DISPLAYCHANGE) while shown
  // does not hide the window.
  const LONG_PTR current_style = GetWindowLongPtrW(handle, GWL_STYLE);
  LONG_PTR style = static_cast<LONG_PTR>(WS_POPUP);
  if ((current_style & static_cast<LONG_PTR>(WS_VISIBLE)) != 0) {
    style |= static_cast<LONG_PTR>(WS_VISIBLE);
  }
  SetWindowLongPtrW(handle, GWL_STYLE, style);
  LONG_PTR ex_style = GetWindowLongPtrW(handle, GWL_EXSTYLE);
  ex_style |= static_cast<LONG_PTR>(WS_EX_NOACTIVATE |
                                    WS_EX_TOOLWINDOW | WS_EX_TOPMOST);
  SetWindowLongPtrW(handle, GWL_EXSTYLE, ex_style);
  SetWindowPos(handle, HWND_TOPMOST, x, y, width, height,
               SWP_FRAMECHANGED | SWP_NOACTIVATE);

  RunnerLog("audience: fullscreen on " +
            std::string(monitor.primary ? "primary" : "external") + " " +
            std::to_string(width) + "x" + std::to_string(height) + " at " +
            std::to_string(x) + "," + std::to_string(y));
}

void AudienceWindow::SendState(const flutter::EncodableMap& state) {
  last_state_ = state;
  has_last_state_ = true;
  ReplayState();
}

void AudienceWindow::ReplayState() {
  if (!dart_ready_ || !state_channel_ || !has_last_state_) {
    return;
  }
  state_channel_->InvokeMethod(
      "state", std::make_unique<flutter::EncodableValue>(last_state_));
}

void AudienceWindow::SendVideoControl(const flutter::EncodableMap& video) {
  if (dart_ready_ && state_channel_) {
    state_channel_->InvokeMethod(
        "videoControl", std::make_unique<flutter::EncodableValue>(video));
    return;
  }
  pending_video_.push_back(video);
}

void AudienceWindow::FlushPendingVideo() {
  if (!dart_ready_ || !state_channel_) {
    return;
  }
  auto queued = std::move(pending_video_);
  pending_video_.clear();
  for (const auto& video : queued) {
    state_channel_->InvokeMethod(
        "videoControl", std::make_unique<flutter::EncodableValue>(video));
  }
}

void AudienceWindow::Close() {
  Destroy();
}

void AudienceWindow::OnDestroy() {
  if (state_channel_) {
    state_channel_->SetMethodCallHandler(nullptr);
    state_channel_.reset();
  }
  flutter_controller_ = nullptr;
  dart_ready_ = false;
  has_last_state_ = false;
  last_state_.clear();
  pending_video_.clear();
  Win32Window::OnDestroy();
}

LRESULT AudienceWindow::MessageHandler(HWND hwnd, UINT const message,
                                       WPARAM const wparam,
                                       LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_DPICHANGED:
      // Win32Window would shrink the window to the DPI-scaled suggested
      // rect; the audience window must stay borderless-fullscreen on its
      // target monitor when the displays use different DPI scales.
      PlaceFullscreen();
      return 0;
    case WM_DISPLAYCHANGE:
      // Resolution / monitor layout changed - re-fit to the best display.
      PlaceFullscreen();
      return 0;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_CLOSE:
      // The audience window is owned by the presentation session; ignore
      // direct close requests (Alt+F4) so the presenter's End Show path
      // closes it and the Dart state stays in sync.
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
