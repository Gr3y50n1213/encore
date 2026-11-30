#include "window_placement.h"

namespace {

constexpr wchar_t kKey[] = L"Software\\Encore\\Window";
constexpr wchar_t kValue[] = L"Placement";

// In logical pixels: the compact layout still fits.
constexpr int kMinimumWidth = 420;
constexpr int kMinimumHeight = 600;

}  // namespace

int RestoreWindowPlacement(HWND window) {
  WINDOWPLACEMENT placement = {};
  DWORD size = sizeof(placement);
  if (::RegGetValueW(HKEY_CURRENT_USER, kKey, kValue, RRF_RT_REG_BINARY,
                     nullptr, &placement, &size) != ERROR_SUCCESS ||
      size != sizeof(placement) || placement.length != sizeof(placement)) {
    return SW_SHOWNORMAL;
  }
  const bool maximized =
      placement.showCmd == SW_SHOWMAXIMIZED ||
      (placement.showCmd == SW_SHOWMINIMIZED &&
       (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  // Windows moves a place that is no longer on any screen back onto one.
  placement.showCmd = SW_HIDE;
  ::SetWindowPlacement(window, &placement);
  return maximized ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
}

void SaveWindowPlacement(HWND window) {
  WINDOWPLACEMENT placement = {};
  placement.length = sizeof(placement);
  if (!::IsWindowVisible(window) || !::GetWindowPlacement(window, &placement)) {
    return;
  }
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kValue, REG_BINARY, &placement,
                    sizeof(placement));
}

void LimitWindowSize(HWND window, MINMAXINFO* limits) {
  const int dpi = static_cast<int>(::GetDpiForWindow(window));
  limits->ptMinTrackSize.x = ::MulDiv(kMinimumWidth, dpi, 96);
  limits->ptMinTrackSize.y = ::MulDiv(kMinimumHeight, dpi, 96);
}
