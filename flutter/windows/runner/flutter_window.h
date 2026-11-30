#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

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
  // The project to run.
  flutter::DartProject project_;

  // Fills the screen the window is on, or puts it back as it was.
  void SetFullScreen(bool on);

  // What the app asks of its window ("encore/window"): full screen, and keeping
  // the screen on.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool full_screen_ = false;
  LONG style_before_ = 0;
  WINDOWPLACEMENT placement_before_ = {};

  // How to show the window once it has drawn (maximized when it was left so).
  int show_command_ = SW_SHOWNORMAL;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
