#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "window_placement.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  show_command_ = RestoreWindowPlacement(GetHandle());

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

  channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "encore/window",
          &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const bool* asked =
            call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
        const bool on = asked != nullptr && *asked;
        if (call.method_name() == "setFullScreen") {
          SetFullScreen(on);
          result->Success();
        } else if (call.method_name() == "setAwake") {
          // Held by this thread, which lives as long as the window.
          ::SetThreadExecutionState(
              on ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED
                 : ES_CONTINUOUS);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    ::ShowWindow(this->GetHandle(), show_command_);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetFullScreen(bool on) {
  HWND window = GetHandle();
  if (window == nullptr || on == full_screen_) {
    return;
  }
  if (on) {
    MONITORINFO monitor = {};
    monitor.cbSize = sizeof(monitor);
    placement_before_.length = sizeof(placement_before_);
    if (!::GetWindowPlacement(window, &placement_before_) ||
        !::GetMonitorInfoW(
            ::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor)) {
      return;
    }
    // Set first, so the full size is never remembered.
    full_screen_ = true;
    style_before_ = ::GetWindowLongW(window, GWL_STYLE);
    ::SetWindowLongW(window, GWL_STYLE, style_before_ & ~WS_OVERLAPPEDWINDOW);
    const RECT& area = monitor.rcMonitor;
    ::SetWindowPos(window, HWND_TOP, area.left, area.top,
                   area.right - area.left, area.bottom - area.top,
                   SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    ::SetWindowLongW(window, GWL_STYLE, style_before_);
    ::SetWindowPlacement(window, &placement_before_);
    ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
    full_screen_ = false;
  }
}

void FlutterWindow::OnDestroy() {
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before Flutter sees the messages: it may answer a close itself.
  switch (message) {
    case WM_CLOSE:
      // The window's own place is what is remembered.
      SetFullScreen(false);
      SaveWindowPlacement(hwnd);
      break;
    case WM_EXITSIZEMOVE:
      if (!full_screen_) {
        SaveWindowPlacement(hwnd);
      }
      break;
    case WM_SIZE:
      if (!full_screen_ &&
          (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED)) {
        SaveWindowPlacement(hwnd);
      }
      break;
    case WM_GETMINMAXINFO:
      LimitWindowSize(hwnd, reinterpret_cast<MINMAXINFO*>(lparam));
      return 0;
  }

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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
