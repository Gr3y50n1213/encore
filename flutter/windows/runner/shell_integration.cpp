#include "shell_integration.h"

#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
// Defines PKEY_Title here, so no library has to.
#include <initguid.h>
#include <propkey.h>

#include <cstdint>
#include <cwchar>

#include "resource.h"

namespace {

enum Glyph { kPrevious = 0, kPlay = 1, kPause = 2, kNext = 3 };

bool InTriangle(double x, double y, double left, double right, double half) {
  if (x < left || x > right) return false;
  const double reach = half * (right - x) / (right - left);
  return y >= 0.5 - reach && y <= 0.5 + reach;
}

bool InBar(double x, double y, double left, double right) {
  return x >= left && x <= right && y >= 0.18 && y <= 0.82;
}

// Whether the point, in a square from 0 to 1, is part of the glyph.
bool Inside(Glyph glyph, double x, double y) {
  switch (glyph) {
    case kPlay:
      return InTriangle(x, y, 0.24, 0.86, 0.36);
    case kPause:
      return InBar(x, y, 0.24, 0.42) || InBar(x, y, 0.58, 0.76);
    case kNext:
      return InTriangle(x, y, 0.14, 0.66, 0.32) || InBar(x, y, 0.68, 0.82);
    case kPrevious:
      return InTriangle(1 - x, y, 0.14, 0.66, 0.32) || InBar(1 - x, y, 0.68, 0.82);
  }
  return false;
}

bool LightTaskbar() {
  DWORD light = 0;
  DWORD size = sizeof(light);
  return ::RegGetValueW(HKEY_CURRENT_USER,
                        L"Software\\Microsoft\\Windows\\CurrentVersion\\"
                        L"Themes\\Personalize",
                        L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr,
                        &light, &size) == ERROR_SUCCESS &&
         light != 0;
}

// A transport glyph drawn at the small icon's size, its edges smoothed.
HICON GlyphIcon(Glyph glyph) {
  const int side = ::GetSystemMetrics(SM_CXSMICON);
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = side;
  info.bmiHeader.biHeight = -side;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  HBITMAP colour =
      ::CreateDIBSection(nullptr, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (colour == nullptr || bits == nullptr) return nullptr;
  const uint32_t shade = LightTaskbar() ? 0x1Bu : 0xFFu;
  auto* pixels = static_cast<uint32_t*>(bits);
  constexpr int kSamples = 4;
  for (int row = 0; row < side; row++) {
    for (int column = 0; column < side; column++) {
      int covered = 0;
      for (int j = 0; j < kSamples; j++) {
        for (int i = 0; i < kSamples; i++) {
          const double x = (column + (i + 0.5) / kSamples) / side;
          const double y = (row + (j + 0.5) / kSamples) / side;
          if (Inside(glyph, x, y)) covered++;
        }
      }
      const uint32_t alpha =
          static_cast<uint32_t>(covered * 255 / (kSamples * kSamples));
      // Premultiplied by the alpha, as icons are.
      const uint32_t part = shade * alpha / 255;
      pixels[row * side + column] =
          (alpha << 24) | (part << 16) | (part << 8) | part;
    }
  }
  HBITMAP mask = ::CreateBitmap(side, side, 1, 1, nullptr);
  ICONINFO icon = {};
  icon.fIcon = TRUE;
  icon.hbmMask = mask;
  icon.hbmColor = colour;
  HICON made = ::CreateIconIndirect(&icon);
  ::DeleteObject(mask);
  ::DeleteObject(colour);
  return made;
}

void Tip(THUMBBUTTON& button, const wchar_t* words) {
  ::wcscpy_s(button.szTip, words);
}

}  // namespace

std::wstring Utf16FromUtf8Text(const std::string& text) {
  if (text.empty()) return std::wstring();
  const int length = static_cast<int>(text.size());
  const int wide =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), length, nullptr, 0);
  std::wstring out(static_cast<size_t>(wide), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), length, out.data(), wide);
  return out;
}

Taskbar::~Taskbar() {
  if (list_ != nullptr) list_->Release();
  for (HICON icon : icons_) {
    if (icon != nullptr) ::DestroyIcon(icon);
  }
}

void Taskbar::ButtonCreated(HWND window) {
  if (list_ == nullptr) {
    if (FAILED(::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list_)))) {
      list_ = nullptr;
      return;
    }
    if (FAILED(list_->HrInit())) {
      list_->Release();
      list_ = nullptr;
      return;
    }
  }
  added_ = false;
  Buttons(window);
  Progress(window);
}

void Taskbar::SetPlayback(HWND window, bool song, bool playing) {
  song_ = song;
  playing_ = playing;
  Buttons(window);
}

void Taskbar::SetProgress(HWND window, double value) {
  progress_ = value;
  Progress(window);
}

void Taskbar::Buttons(HWND window) {
  if (list_ == nullptr) return;
  for (int i = 0; i < 4; i++) {
    if (icons_[i] == nullptr) icons_[i] = GlyphIcon(static_cast<Glyph>(i));
  }
  THUMBBUTTON buttons[3] = {};
  const UINT ids[3] = {kThumbPrevious, kThumbPlayPause, kThumbNext};
  for (int i = 0; i < 3; i++) {
    buttons[i].dwMask = static_cast<THUMBBUTTONMASK>(THB_ICON | THB_TOOLTIP |
                                                     THB_FLAGS);
    buttons[i].iId = ids[i];
    buttons[i].dwFlags = song_ ? THBF_ENABLED : THBF_DISABLED;
  }
  buttons[0].hIcon = icons_[kPrevious];
  Tip(buttons[0], L"Previous song");
  buttons[1].hIcon = icons_[playing_ ? kPause : kPlay];
  Tip(buttons[1], playing_ ? L"Pause" : L"Play");
  buttons[2].hIcon = icons_[kNext];
  Tip(buttons[2], L"Next song");
  if (added_) {
    list_->ThumbBarUpdateButtons(window, 3, buttons);
  } else {
    added_ = SUCCEEDED(list_->ThumbBarAddButtons(window, 3, buttons));
  }
}

void Taskbar::Progress(HWND window) {
  if (list_ == nullptr) return;
  if (progress_ < 0) {
    list_->SetProgressState(window, TBPF_NOPROGRESS);
    return;
  }
  list_->SetProgressState(window, TBPF_NORMAL);
  list_->SetProgressValue(window, static_cast<ULONGLONG>(progress_ * 1000),
                          1000);
}

void SetJumpList(const wchar_t* app_id, const std::vector<JumpTask>& tasks) {
  wchar_t exe[MAX_PATH] = {};
  if (::GetModuleFileNameW(nullptr, exe, MAX_PATH) == 0) return;
  ICustomDestinationList* list = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_DestinationList, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list)))) {
    return;
  }
  list->SetAppID(app_id);
  UINT slots = 0;
  IObjectArray* removed = nullptr;
  if (FAILED(list->BeginList(&slots, IID_PPV_ARGS(&removed)))) {
    list->Release();
    return;
  }
  IObjectCollection* collection = nullptr;
  if (SUCCEEDED(::CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr,
                                   CLSCTX_INPROC_SERVER,
                                   IID_PPV_ARGS(&collection)))) {
    for (const JumpTask& task : tasks) {
      IShellLinkW* link = nullptr;
      if (FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr,
                                    CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(&link)))) {
        continue;
      }
      const std::wstring arguments = L"--command=" + task.command;
      link->SetPath(exe);
      link->SetArguments(arguments.c_str());
      link->SetIconLocation(exe, 0);
      IPropertyStore* properties = nullptr;
      if (SUCCEEDED(link->QueryInterface(IID_PPV_ARGS(&properties)))) {
        PROPVARIANT title;
        PropVariantInit(&title);
        if (SUCCEEDED(::SHStrDupW(task.title.c_str(), &title.pwszVal))) {
          title.vt = VT_LPWSTR;
          properties->SetValue(PKEY_Title, title);
          properties->Commit();
        }
        ::PropVariantClear(&title);
        properties->Release();
        collection->AddObject(link);
      }
      link->Release();
    }
    IObjectArray* array = nullptr;
    if (SUCCEEDED(collection->QueryInterface(IID_PPV_ARGS(&array)))) {
      list->AddUserTasks(array);
      array->Release();
    }
    collection->Release();
  }
  list->CommitList();
  if (removed != nullptr) removed->Release();
  list->Release();
}

void TrayIcon::Show(HWND window, UINT message, bool on) {
  window_ = window;
  message_ = message;
  if (on == shown_) return;
  shown_ = on;
  if (on) {
    Add();
  } else {
    NOTIFYICONDATAW data = {};
    data.cbSize = sizeof(data);
    data.hWnd = window_;
    data.uID = 1;
    ::Shell_NotifyIconW(NIM_DELETE, &data);
  }
}

void TrayIcon::Restore() {
  if (shown_) Add();
}

void TrayIcon::Add() {
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = 1;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = message_;
  data.hIcon = ::LoadIconW(::GetModuleHandleW(nullptr),
                           MAKEINTRESOURCEW(IDI_APP_ICON));
  ::wcscpy_s(data.szTip, L"Encore");
  ::Shell_NotifyIconW(NIM_ADD, &data);
  data.uVersion = NOTIFYICON_VERSION_4;
  ::Shell_NotifyIconW(NIM_SETVERSION, &data);
}

void TrayIcon::SetPlayback(const std::wstring& title, bool song, bool playing) {
  title_ = title;
  song_ = song;
  playing_ = playing;
}

std::string TrayIcon::Menu(HWND window) const {
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) return std::string();
  if (song_) {
    // An ampersand would underline the next letter.
    std::wstring words;
    for (wchar_t c : title_.substr(0, 60)) {
      words += c;
      if (c == L'&') words += c;
    }
    ::AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, words.c_str());
    ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  }
  const UINT transport = MF_STRING | (song_ ? MF_ENABLED : MF_GRAYED);
  ::AppendMenuW(menu, transport, 1, playing_ ? L"Pause" : L"Play");
  ::AppendMenuW(menu, transport, 2, L"Next");
  ::AppendMenuW(menu, transport, 3, L"Previous");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, 4, L"Open Encore");
  ::AppendMenuW(menu, MF_STRING, 5, L"Settings");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, 6, L"Quit Encore");
  POINT at = {};
  ::GetCursorPos(&at);
  // So a click elsewhere closes the menu.
  ::SetForegroundWindow(window);
  const BOOL picked = ::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, at.x, at.y, 0,
      window, nullptr);
  ::PostMessageW(window, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  const char* commands[] = {"",     "playpause", "next",     "previous",
                            "open", "settings",  "quit"};
  return picked > 0 && picked < 7 ? commands[picked] : "";
}

std::wstring ChooseFile(HWND owner, const std::wstring& title,
                        const std::wstring& kind,
                        const std::wstring& extensions) {
  std::wstring chosen;
  IFileOpenDialog* dialog = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return chosen;
  }
  std::wstring pattern;
  size_t from = 0;
  while (from <= extensions.size()) {
    size_t to = extensions.find(L';', from);
    if (to == std::wstring::npos) to = extensions.size();
    const std::wstring one = extensions.substr(from, to - from);
    if (!one.empty()) {
      if (!pattern.empty()) pattern += L';';
      pattern += L"*." + one;
    }
    from = to + 1;
  }
  const COMDLG_FILTERSPEC filter = {kind.c_str(), pattern.c_str()};
  dialog->SetFileTypes(1, &filter);
  dialog->SetTitle(title.c_str());
  if (SUCCEEDED(dialog->Show(owner))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item))) {
      PWSTR path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
        chosen = path;
        ::CoTaskMemFree(path);
      }
      item->Release();
    }
  }
  dialog->Release();
  return chosen;
}

std::wstring SaveFile(HWND owner, const std::wstring& title,
                      const std::wstring& name, const std::wstring& kind,
                      const std::wstring& extension) {
  std::wstring chosen;
  IFileSaveDialog* dialog = nullptr;
  if (FAILED(::CoCreateInstance(CLSID_FileSaveDialog, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return chosen;
  }
  const std::wstring pattern = L"*." + extension;
  const COMDLG_FILTERSPEC filter = {kind.c_str(), pattern.c_str()};
  dialog->SetFileTypes(1, &filter);
  dialog->SetDefaultExtension(extension.c_str());
  dialog->SetFileName(name.c_str());
  dialog->SetTitle(title.c_str());
  if (SUCCEEDED(dialog->Show(owner))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item))) {
      PWSTR path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
        chosen = path;
        ::CoTaskMemFree(path);
      }
      item->Release();
    }
  }
  dialog->Release();
  return chosen;
}
