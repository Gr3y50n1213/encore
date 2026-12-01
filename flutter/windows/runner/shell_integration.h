// What Encore shows outside its window on Windows (section 20): the buttons under
// the taskbar picture, progress on the taskbar button, the Jump List, the icon in
// the notification area and the system's file chooser.
#ifndef RUNNER_SHELL_INTEGRATION_H_
#define RUNNER_SHELL_INTEGRATION_H_

#include <windows.h>

#include <shobjidl.h>

#include <string>
#include <vector>

// The ids of the three buttons under the taskbar picture, as WM_COMMAND brings
// them.
constexpr UINT kThumbPrevious = 40001;
constexpr UINT kThumbPlayPause = 40002;
constexpr UINT kThumbNext = 40003;

class Taskbar {
 public:
  Taskbar() = default;
  ~Taskbar();
  Taskbar(const Taskbar&) = delete;
  Taskbar& operator=(const Taskbar&) = delete;

  // The taskbar made the window's button (again).
  void ButtonCreated(HWND window);
  void SetPlayback(HWND window, bool song, bool playing);
  // 0 to 1; below 0 takes the bar away.
  void SetProgress(HWND window, double value);

 private:
  void Buttons(HWND window);
  void Progress(HWND window);

  ITaskbarList3* list_ = nullptr;
  bool added_ = false;
  bool song_ = false;
  bool playing_ = false;
  double progress_ = -1;
  HICON icons_[4] = {};
};

struct JumpTask {
  std::wstring title;
  std::wstring command;
};

// The Jump List's tasks; each starts the app with --command=, which the running
// window is handed. The system's Recent list is not asked for.
void SetJumpList(const wchar_t* app_id, const std::vector<JumpTask>& tasks);

class TrayIcon {
 public:
  void Show(HWND window, UINT message, bool on);
  // The taskbar was started again: the icon goes back.
  void Restore();
  void SetPlayback(const std::wstring& title, bool song, bool playing);
  // The menu at the pointer; the command picked, or an empty string.
  std::string Menu(HWND window) const;

 private:
  void Add();

  HWND window_ = nullptr;
  UINT message_ = 0;
  bool shown_ = false;
  bool song_ = false;
  bool playing_ = false;
  std::wstring title_;
};

// The system's Open dialog. `extensions` are "png;jpg" or "*". An empty string
// when nothing was chosen.
std::wstring ChooseFile(HWND owner, const std::wstring& title,
                        const std::wstring& kind,
                        const std::wstring& extensions);

// The system's Save As dialog, offering `name`; it asks before a file is
// replaced. `extension` is the one ending ("png"). An empty string when nothing
// was chosen.
std::wstring SaveFile(HWND owner, const std::wstring& title,
                      const std::wstring& name, const std::wstring& kind,
                      const std::wstring& extension);

std::wstring Utf16FromUtf8Text(const std::string& text);

#endif  // RUNNER_SHELL_INTEGRATION_H_
