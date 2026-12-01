#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>

#include "shell_integration.h"
#include "win32_window.h"

// The mark a running Encore's window carries, so a second start can find it.
constexpr wchar_t kWindowProperty[] = L"uk.gcartee.encore.window";

// WM_COPYDATA's number for a command from a second start.
constexpr ULONG_PTR kCommandData = 1;

// A window that hosts the Flutter view. The app draws its title bar (board 30,
// item 1); the frame, shadow and resize edges stay the system's.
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
  using Result = flutter::MethodResult<flutter::EncodableValue>;

  static LRESULT CALLBACK ViewProc(HWND view, UINT message, WPARAM wparam,
                                   LPARAM lparam) noexcept;

  // What the app asks of its window ("encore/window").
  void OnCall(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<Result> result);
  void Tell(const char* method, flutter::EncodableValue value);

  // Fills the screen the window is on, or puts it back as it was.
  void SetFullScreen(bool on);

  // The window small and on top for the mini player, or as it was.
  void SetMini(bool on, bool on_top);

  // The top of the window is the app's now: not full screen, not the mini player.
  bool OwnFrame() const {
    return custom_frame_ && !full_screen_ && !mini_;
  }

  // What of the frame is under the screen point, where the view covers it: a top
  // resize edge or the maximise button; HTCLIENT otherwise.
  LRESULT FrameHit(POINT screen);

  void HoverMaximize(bool over);
  void ComeForward();
  void SystemMenu();

  // The project to run.
  flutter::DartProject project_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool full_screen_ = false;
  LONG style_before_ = 0;
  WINDOWPLACEMENT placement_before_ = {};

  bool mini_ = false;
  LONG style_before_mini_ = 0;
  WINDOWPLACEMENT placement_before_mini_ = {};

  // The system's title bar is gone.
  bool custom_frame_ = false;
  // The app's title bar, with its maximise button, is drawn.
  bool title_bar_ = false;
  bool maximize_hovered_ = false;
  bool maximized_ = false;
  bool dragging_ = false;
  HWND view_ = nullptr;
  WNDPROC view_proc_ = nullptr;

  Taskbar taskbar_;
  TrayIcon tray_;
  UINT taskbar_button_message_ = 0;
  UINT taskbar_started_message_ = 0;

  // The answer Windows Hello's prompt is awaited for.
  std::unique_ptr<Result> hello_;

  // How to show the window once it has drawn (maximized when it was left so).
  int show_command_ = SW_SHOWNORMAL;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
