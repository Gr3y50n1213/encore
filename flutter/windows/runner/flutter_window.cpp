#include "flutter_window.h"

#include <dwmapi.h>
#include <shellapi.h>
#include <windowsx.h>

#include <optional>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "hello.h"
#include "utils.h"
#include "window_placement.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr wchar_t kAppId[] = L"uk.gcartee.encore";
constexpr wchar_t kViewProperty[] = L"uk.gcartee.encore.view";

constexpr UINT kTrayMessage = WM_APP + 10;
constexpr UINT kHelloThereMessage = WM_APP + 11;
constexpr UINT kHelloDoneMessage = WM_APP + 12;

// The title bar the app draws, in logical pixels (lib/ui/title_bar.dart).
constexpr int kTitleHeight = 48;
constexpr int kCaptionButton = 46;

// The mini player (lib/ui/mini_window.dart).
constexpr int kMiniWidth = 360;
constexpr int kMiniHeight = 136;

int FrameThickness(UINT dpi) {
  return ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

bool Animations() {
  BOOL on = TRUE;
  ::SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &on, 0);
  return on != FALSE;
}

const EncodableValue* Field(const EncodableValue* arguments,
                            const char* name) {
  if (arguments == nullptr) return nullptr;
  const auto* map = std::get_if<EncodableMap>(arguments);
  if (map == nullptr) return nullptr;
  const auto found = map->find(EncodableValue(name));
  return found == map->end() ? nullptr : &found->second;
}

bool Flag(const EncodableValue* value) {
  if (value == nullptr) return false;
  const bool* flag = std::get_if<bool>(value);
  return flag != nullptr && *flag;
}

std::wstring Words(const EncodableValue* value) {
  if (value == nullptr) return std::wstring();
  const auto* text = std::get_if<std::string>(value);
  return text == nullptr ? std::wstring() : Utf16FromUtf8Text(*text);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  HWND window = GetHandle();
  taskbar_button_message_ =
      ::RegisterWindowMessageW(L"TaskbarButtonCreated");
  taskbar_started_message_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  ::SetPropW(window, kWindowProperty, reinterpret_cast<HANDLE>(1));
  // The frame is measured again, now without the system's title bar.
  custom_frame_ = true;
  title_bar_ = true;
  ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                     SWP_FRAMECHANGED);

  show_command_ = RestoreWindowPlacement(window);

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
  view_ = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(view_);
  // The view covers the whole window: it lets the frame's own places through.
  ::SetPropW(view_, kViewProperty, reinterpret_cast<HANDLE>(this));
  view_proc_ = reinterpret_cast<WNDPROC>(::SetWindowLongPtrW(
      view_, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(ViewProc)));

  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      flutter_controller_->engine()->messenger(), "encore/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<Result> result) {
        OnCall(call, std::move(result));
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

LRESULT CALLBACK FlutterWindow::ViewProc(HWND view, UINT message,
                                         WPARAM wparam,
                                         LPARAM lparam) noexcept {
  auto* self =
      reinterpret_cast<FlutterWindow*>(::GetPropW(view, kViewProperty));
  if (self == nullptr || self->view_proc_ == nullptr) {
    return ::DefWindowProcW(view, message, wparam, lparam);
  }
  const WNDPROC before = self->view_proc_;
  if (message == WM_NCHITTEST) {
    const POINT at = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    if (self->FrameHit(at) != HTCLIENT) return HTTRANSPARENT;
  } else if (message == WM_NCDESTROY) {
    ::RemovePropW(view, kViewProperty);
    ::SetWindowLongPtrW(view, GWLP_WNDPROC,
                        reinterpret_cast<LONG_PTR>(before));
  }
  return ::CallWindowProcW(before, view, message, wparam, lparam);
}

LRESULT FlutterWindow::FrameHit(POINT screen) {
  HWND window = GetHandle();
  if (window == nullptr || !OwnFrame()) return HTCLIENT;
  POINT at = screen;
  RECT area = {};
  ::ScreenToClient(window, &at);
  ::GetClientRect(window, &area);
  if (at.x < 0 || at.y < 0 || at.x >= area.right || at.y >= area.bottom) {
    return HTCLIENT;
  }
  const UINT dpi = ::GetDpiForWindow(window);
  const int edge = FrameThickness(dpi);
  if (!::IsZoomed(window) && at.y < edge) {
    if (at.x < edge * 2) return HTTOPLEFT;
    if (at.x >= area.right - edge * 2) return HTTOPRIGHT;
    return HTTOP;
  }
  const int button = ::MulDiv(kCaptionButton, static_cast<int>(dpi), 96);
  const int height = ::MulDiv(kTitleHeight, static_cast<int>(dpi), 96);
  // Windows shows Snap Layouts over what says it is the maximise button.
  if (title_bar_ && at.y < height && at.x >= area.right - 2 * button &&
      at.x < area.right - button) {
    return HTMAXBUTTON;
  }
  return HTCLIENT;
}

void FlutterWindow::Tell(const char* method, EncodableValue value) {
  if (channel_) {
    channel_->InvokeMethod(method,
                           std::make_unique<EncodableValue>(std::move(value)));
  }
}

void FlutterWindow::OnCall(const flutter::MethodCall<EncodableValue>& call,
                           std::unique_ptr<Result> result) {
  HWND window = GetHandle();
  const std::string& method = call.method_name();
  const EncodableValue* arguments = call.arguments();
  if (method == "start") {
    CheckHello(window, kHelloThereMessage);
    maximized_ = ::IsZoomed(window) != FALSE;
    EncodableMap features;
    features[EncodableValue("frame")] = EncodableValue(true);
    features[EncodableValue("mini")] = EncodableValue(true);
    features[EncodableValue("taskbar")] = EncodableValue(true);
    features[EncodableValue("tray")] = EncodableValue(true);
    features[EncodableValue("chooser")] = EncodableValue(true);
    features[EncodableValue("animations")] = EncodableValue(Animations());
    features[EncodableValue("maximized")] = EncodableValue(maximized_);
    result->Success(EncodableValue(features));
    return;
  }
  if (method == "setFullScreen") {
    SetFullScreen(Flag(arguments));
  } else if (method == "setAwake") {
    // Held by this thread, which lives as long as the window.
    ::SetThreadExecutionState(
        Flag(arguments)
            ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED
            : ES_CONTINUOUS);
  } else if (method == "minimize") {
    ::ShowWindow(window, SW_MINIMIZE);
  } else if (method == "toggleMaximize") {
    ::ShowWindow(window, ::IsZoomed(window) ? SW_RESTORE : SW_MAXIMIZE);
  } else if (method == "close") {
    ::PostMessageW(window, WM_CLOSE, 0, 0);
  } else if (method == "startDrag") {
    POINT at = {};
    ::GetCursorPos(&at);
    dragging_ = true;
    ::ReleaseCapture();
    ::PostMessageW(window, WM_NCLBUTTONDOWN, HTCAPTION,
                   MAKELPARAM(at.x, at.y));
  } else if (method == "systemMenu") {
    SystemMenu();
  } else if (method == "power") {
    // Plugged in: on the mains, or no battery at all. Saver: battery saver is on.
    SYSTEM_POWER_STATUS status = {};
    bool plugged = true;
    bool saver = false;
    if (::GetSystemPowerStatus(&status)) {
      const bool no_battery =
          status.BatteryFlag != 255 && (status.BatteryFlag & 128) != 0;
      plugged = status.ACLineStatus == 1 || no_battery;
      saver = status.SystemStatusFlag == 1;
    }
    EncodableMap power;
    power[EncodableValue("pluggedIn")] = EncodableValue(plugged);
    power[EncodableValue("saver")] = EncodableValue(saver);
    result->Success(EncodableValue(power));
    return;
  } else if (method == "setTitleBar") {
    title_bar_ = Flag(arguments);
  } else if (method == "setMini") {
    SetMini(Flag(Field(arguments, "on")), Flag(Field(arguments, "onTop")));
  } else if (method == "setOnTop") {
    if (mini_) {
      ::SetWindowPos(window, Flag(arguments) ? HWND_TOPMOST : HWND_NOTOPMOST,
                     0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
  } else if (method == "setProgress") {
    const double* value =
        arguments == nullptr ? nullptr : std::get_if<double>(arguments);
    taskbar_.SetProgress(window, value == nullptr ? -1.0 : *value);
  } else if (method == "setPlayback") {
    const bool song = Flag(Field(arguments, "song"));
    const bool playing = Flag(Field(arguments, "playing"));
    taskbar_.SetPlayback(window, song, playing);
    tray_.SetPlayback(Words(Field(arguments, "title")), song, playing);
  } else if (method == "setJumpList") {
    std::vector<JumpTask> tasks;
    const auto* list =
        arguments == nullptr ? nullptr : std::get_if<EncodableList>(arguments);
    if (list != nullptr) {
      for (const EncodableValue& one : *list) {
        tasks.push_back(
            {Words(Field(&one, "title")), Words(Field(&one, "command"))});
      }
    }
    SetJumpList(kAppId, tasks);
  } else if (method == "setTray") {
    tray_.Show(window, kTrayMessage, Flag(arguments));
  } else if (method == "hello") {
    const auto* words =
        arguments == nullptr ? nullptr : std::get_if<std::string>(arguments);
    if (hello_ || words == nullptr) {
      result->Success(EncodableValue(false));
    } else {
      hello_ = std::move(result);
      AskHello(window, Utf16FromUtf8Text(*words), kHelloDoneMessage);
    }
    return;
  } else if (method == "chooseFile") {
    const std::wstring path = ChooseFile(
        window, Words(Field(arguments, "title")),
        Words(Field(arguments, "kind")), Words(Field(arguments, "extensions")));
    if (path.empty()) {
      result->Success();
    } else {
      result->Success(EncodableValue(Utf8FromUtf16(path.c_str())));
    }
    return;
  } else if (method == "saveFile") {
    const std::wstring path = SaveFile(
        window, Words(Field(arguments, "title")),
        Words(Field(arguments, "name")), Words(Field(arguments, "kind")),
        Words(Field(arguments, "extensions")));
    if (path.empty()) {
      result->Success();
    } else {
      result->Success(EncodableValue(Utf8FromUtf16(path.c_str())));
    }
    return;
  } else {
    result->NotImplemented();
    return;
  }
  result->Success();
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
    full_screen_ = false;
    ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
  }
}

void FlutterWindow::SetMini(bool on, bool on_top) {
  HWND window = GetHandle();
  if (window == nullptr || on == mini_) {
    return;
  }
  if (on) {
    SetFullScreen(false);
    placement_before_mini_.length = sizeof(placement_before_mini_);
    if (!::GetWindowPlacement(window, &placement_before_mini_)) return;
    // Set first, so the small size is never remembered as the window's.
    mini_ = true;
    if (::IsZoomed(window)) ::ShowWindow(window, SW_RESTORE);
    const int dpi = static_cast<int>(::GetDpiForWindow(window));
    const int width = ::MulDiv(kMiniWidth, dpi, 96);
    const int height = ::MulDiv(kMiniHeight, dpi, 96);
    POINT place = {};
    if (!LoadMiniPlace(width, height, &place)) {
      MONITORINFO monitor = {};
      monitor.cbSize = sizeof(monitor);
      ::GetMonitorInfoW(::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                        &monitor);
      const int margin = ::MulDiv(16, dpi, 96);
      place.x = monitor.rcWork.right - width - margin;
      place.y = monitor.rcWork.bottom - height - margin;
    }
    style_before_mini_ = ::GetWindowLongW(window, GWL_STYLE);
    ::SetWindowLongW(
        window, GWL_STYLE,
        static_cast<LONG>((style_before_mini_ & ~WS_OVERLAPPEDWINDOW) |
                          WS_POPUP | WS_MINIMIZEBOX));
    // Rounded corners where Windows has them (DWMWA_WINDOW_CORNER_PREFERENCE,
    // DWMWCP_ROUND).
    const int corner = 2;
    ::DwmSetWindowAttribute(window, 33, &corner, sizeof(corner));
    ::SetWindowPos(window, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, place.x,
                   place.y, width, height,
                   SWP_NOACTIVATE | SWP_FRAMECHANGED);
  } else {
    SaveMiniPlace(window);
    ::SetWindowLongW(window, GWL_STYLE, style_before_mini_);
    ::SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    ::SetWindowPlacement(window, &placement_before_mini_);
    mini_ = false;
    ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
  }
}

void FlutterWindow::HoverMaximize(bool over) {
  if (over == maximize_hovered_) return;
  maximize_hovered_ = over;
  Tell("maximizeHover", EncodableValue(over));
}

void FlutterWindow::ComeForward() {
  HWND window = GetHandle();
  if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
  ::SetForegroundWindow(window);
}

void FlutterWindow::SystemMenu() {
  HWND window = GetHandle();
  HMENU menu = ::GetSystemMenu(window, FALSE);
  if (menu == nullptr) return;
  const bool zoomed = ::IsZoomed(window) != FALSE;
  ::EnableMenuItem(menu, SC_RESTORE, zoomed ? MF_ENABLED : MF_GRAYED);
  ::EnableMenuItem(menu, SC_MOVE, zoomed ? MF_GRAYED : MF_ENABLED);
  ::EnableMenuItem(menu, SC_SIZE, zoomed ? MF_GRAYED : MF_ENABLED);
  ::EnableMenuItem(menu, SC_MAXIMIZE, zoomed ? MF_GRAYED : MF_ENABLED);
  POINT at = {};
  ::GetCursorPos(&at);
  const BOOL picked = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                       at.x, at.y, 0, window, nullptr);
  if (picked != 0) {
    ::PostMessageW(window, WM_SYSCOMMAND, static_cast<WPARAM>(picked), 0);
  }
}

void FlutterWindow::OnDestroy() {
  HWND window = GetHandle();
  if (window != nullptr) {
    tray_.Show(window, kTrayMessage, false);
    ::RemovePropW(window, kWindowProperty);
  }
  hello_ = nullptr;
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
  if (taskbar_button_message_ != 0 && message == taskbar_button_message_) {
    taskbar_.ButtonCreated(hwnd);
    return 0;
  }
  if (taskbar_started_message_ != 0 && message == taskbar_started_message_) {
    tray_.Restore();
  }
  // Before Flutter sees the messages: it may answer a close itself.
  switch (message) {
    case WM_CLOSE:
      // The window's own place is what is remembered.
      SetMini(false, false);
      SetFullScreen(false);
      SaveWindowPlacement(hwnd);
      break;
    case WM_EXITSIZEMOVE:
      if (mini_) {
        SaveMiniPlace(hwnd);
      } else if (!full_screen_) {
        SaveWindowPlacement(hwnd);
      }
      if (dragging_ && view_ != nullptr) {
        // The system's move took the button's release: the view hears of it.
        dragging_ = false;
        ::PostMessageW(view_, WM_LBUTTONUP, 0, 0);
      }
      break;
    case WM_SIZE:
      if (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED) {
        if (!full_screen_ && !mini_) {
          SaveWindowPlacement(hwnd);
        }
        const bool zoomed = wparam == SIZE_MAXIMIZED;
        if (zoomed != maximized_) {
          maximized_ = zoomed;
          Tell("maximized", EncodableValue(zoomed));
        }
      }
      break;
    case WM_GETMINMAXINFO:
      if (mini_) break;
      LimitWindowSize(hwnd, reinterpret_cast<MINMAXINFO*>(lparam));
      return 0;
    case WM_NCCALCSIZE:
      if (wparam == TRUE && OwnFrame()) {
        // The system's frame at the sides and the bottom; the top is the app's.
        auto* sizes = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        const LONG top = sizes->rgrc[0].top;
        const LRESULT answer = ::DefWindowProcW(hwnd, message, wparam, lparam);
        if (answer != 0) return answer;
        sizes->rgrc[0].top =
            top + (::IsZoomed(hwnd) ? FrameThickness(::GetDpiForWindow(hwnd))
                                    : 0);
        return 0;
      }
      break;
    case WM_NCHITTEST:
      if (OwnFrame()) {
        const LRESULT system = ::DefWindowProcW(hwnd, message, wparam, lparam);
        if (system != HTCLIENT) return system;
        const POINT at = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
        return FrameHit(at);
      }
      break;
    case WM_NCMOUSEMOVE:
      HoverMaximize(wparam == HTMAXBUTTON);
      if (wparam == HTMAXBUTTON) {
        TRACKMOUSEEVENT leave = {};
        leave.cbSize = sizeof(leave);
        leave.dwFlags = TME_LEAVE | TME_NONCLIENT;
        leave.hwndTrack = hwnd;
        ::TrackMouseEvent(&leave);
      }
      break;
    case WM_NCMOUSELEAVE:
      HoverMaximize(false);
      break;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      // The system would draw its old button over the app's.
      if (wparam == HTMAXBUTTON) return 0;
      break;
    case WM_NCLBUTTONUP:
      if (wparam == HTMAXBUTTON) {
        HoverMaximize(false);
        ::ShowWindow(hwnd, ::IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
        return 0;
      }
      break;
    case WM_SETTINGCHANGE:
      Tell("animations", EncodableValue(Animations()));
      break;
    case WM_COMMAND:
      if (HIWORD(wparam) == THBN_CLICKED) {
        const UINT id = LOWORD(wparam);
        const char* command = id == kThumbPrevious    ? "previous"
                              : id == kThumbPlayPause ? "playpause"
                              : id == kThumbNext      ? "next"
                                                      : nullptr;
        if (command != nullptr) {
          Tell("command", EncodableValue(std::string(command)));
          return 0;
        }
      }
      break;
    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (data != nullptr && data->dwData == kCommandData &&
          data->cbData < 4096) {
        const std::string command(static_cast<const char*>(data->lpData),
                                  data->cbData);
        // Only a plain start brings the window forward.
        if (command == "open") {
          ComeForward();
        } else {
          Tell("command", EncodableValue(command));
        }
        return TRUE;
      }
      break;
    }
    case kTrayMessage: {
      const UINT event = LOWORD(lparam);
      if (event == WM_CONTEXTMENU) {
        const std::string command = tray_.Menu(hwnd);
        if (command == "open") {
          ComeForward();
        } else if (!command.empty()) {
          if (command == "settings") ComeForward();
          Tell("command", EncodableValue(command));
        }
      } else if (event == NIN_SELECT || event == NIN_KEYSELECT) {
        ComeForward();
      }
      return 0;
    }
    case kHelloThereMessage:
      Tell("hello", EncodableValue(wparam != 0));
      return 0;
    case kHelloDoneMessage:
      if (hello_) {
        hello_->Success(EncodableValue(wparam != 0));
        hello_ = nullptr;
      }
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
