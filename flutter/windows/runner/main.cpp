#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shobjidl_core.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

BOOL CALLBACK FindEncore(HWND window, LPARAM found) {
  if (::GetPropW(window, kWindowProperty) == nullptr) return TRUE;
  *reinterpret_cast<HWND*>(found) = window;
  return FALSE;
}

// Hands `command` to the copy that is already running. False when no window of it
// turns up within 5 s.
bool HandToRunning(const std::string& command) {
  for (int tries = 0; tries < 50; tries++) {
    HWND window = nullptr;
    ::EnumWindows(FindEncore, reinterpret_cast<LPARAM>(&window));
    if (window != nullptr) {
      DWORD process = 0;
      ::GetWindowThreadProcessId(window, &process);
      // It may come forward: this process was just started by the person.
      ::AllowSetForegroundWindow(process);
      COPYDATASTRUCT data = {};
      data.dwData = kCommandData;
      data.cbData = static_cast<DWORD>(command.size());
      data.lpData = const_cast<char*>(command.data());
      DWORD_PTR answer = 0;
      return ::SendMessageTimeoutW(window, WM_COPYDATA, 0,
                                   reinterpret_cast<LPARAM>(&data),
                                   SMTO_ABORTIFHUNG, 5000, &answer) != 0;
    }
    ::Sleep(100);
  }
  return false;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // The name Windows knows the app by, the same as on the installer's shortcut, so
  // the media controls show "Encore" and its icon. The mutex of that name tells the
  // installer and the uninstaller that the app is running.
  ::SetCurrentProcessExplicitAppUserModelID(L"uk.gcartee.encore");
  ::CreateMutexW(nullptr, FALSE, L"uk.gcartee.encore");
  const bool running = ::GetLastError() == ERROR_ALREADY_EXISTS;

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // One copy at a time: a second start brings the first forward, and a Jump List
  // line does its work there.
  if (running) {
    std::string command = "open";
    const std::string prefix = "--command=";
    for (const std::string& argument : command_line_arguments) {
      if (argument.rfind(prefix, 0) == 0) {
        command = argument.substr(prefix.size());
      }
    }
    if (HandToRunning(command)) {
      ::CoUninitialize();
      return EXIT_SUCCESS;
    }
  }

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Encore", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
