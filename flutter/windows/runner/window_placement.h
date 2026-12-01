#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

// The window's size, place and maximized state, kept between starts in the
// registry (HKEY_CURRENT_USER), and the smallest size it can be made.

// Puts the still hidden window where it was left. Returns how to show it.
int RestoreWindowPlacement(HWND window);

void SaveWindowPlacement(HWND window);

// WM_GETMINMAXINFO: the app's smallest useful size, at the window's scale.
void LimitWindowSize(HWND window, MINMAXINFO* limits);

// Where the mini player was left, in screen pixels; false when it never was or the
// place is on no screen now.
bool LoadMiniPlace(int width, int height, POINT* place);
void SaveMiniPlace(HWND window);

#endif  // RUNNER_WINDOW_PLACEMENT_H_
