#include "window_placement.h"

namespace {

constexpr wchar_t kKey[] = L"Software\\Encore\\Window";
constexpr wchar_t kValue[] = L"Placement";
constexpr wchar_t kMiniValue[] = L"Mini";

// In logical pixels: the compact layout still fits.
constexpr int kMinimumWidth = 360;
constexpr int kMinimumHeight = 480;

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

bool LoadMiniPlace(int width, int height, POINT* place) {
  DWORD size = sizeof(*place);
  if (::RegGetValueW(HKEY_CURRENT_USER, kKey, kMiniValue, RRF_RT_REG_BINARY,
                     nullptr, place, &size) != ERROR_SUCCESS ||
      size != sizeof(*place)) {
    return false;
  }
  const RECT area = {place->x, place->y, place->x + width, place->y + height};
  return ::MonitorFromRect(&area, MONITOR_DEFAULTTONULL) != nullptr;
}

void SaveMiniPlace(HWND window) {
  RECT area = {};
  if (!::IsWindowVisible(window) || ::IsIconic(window) ||
      !::GetWindowRect(window, &area)) {
    return;
  }
  const POINT place = {area.left, area.top};
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kMiniValue, REG_BINARY, &place,
                    sizeof(place));
}

void LimitWindowSize(HWND window, MINMAXINFO* limits) {
  const int dpi = static_cast<int>(::GetDpiForWindow(window));
  limits->ptMinTrackSize.x = ::MulDiv(kMinimumWidth, dpi, 96);
  limits->ptMinTrackSize.y = ::MulDiv(kMinimumHeight, dpi, 96);
}
