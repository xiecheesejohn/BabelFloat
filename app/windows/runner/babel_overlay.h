#pragma once

#ifdef _WIN32
#include <windows.h>

namespace babelfloat {

// Configure the Flutter desktop window as an always-on-top, translucent floating
// overlay with optional mouse click-through (for watching videos / gaming).
inline void SetFloatingOverlayMode(HWND hwnd, bool always_on_top, bool click_through) {
  if (!hwnd) return;
  LONG_PTR ex_style = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  ex_style |= WS_EX_LAYERED | WS_EX_TOOLWINDOW;
  if (click_through) {
    ex_style |= WS_EX_TRANSPARENT;
  } else {
    ex_style &= ~WS_EX_TRANSPARENT;
  }
  SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style);
  SetWindowPos(
      hwnd,
      always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST,
      0, 0, 0, 0,
      SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

}  // namespace babelfloat
#endif
