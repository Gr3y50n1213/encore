// Windows Hello's prompt, bound to the app's window. Kept in a library of its own:
// it is the only part that needs the Windows Runtime's headers.
#ifndef RUNNER_HELLO_H_
#define RUNNER_HELLO_H_

#include <windows.h>

#include <string>

// Posts `message` to `window` with wParam 1 when Hello is set up for this account.
void CheckHello(HWND window, UINT message);

// Shows the prompt over `window` with `words`, and posts `message` with wParam 1
// when the person passed it, 0 otherwise.
void AskHello(HWND window, const std::wstring& words, UINT message);

#endif  // RUNNER_HELLO_H_
