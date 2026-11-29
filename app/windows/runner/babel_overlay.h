#pragma once

#ifdef _WIN32
#include <windows.h>

namespace babelfloat {

struct WindowSavedState {
  bool saved = false;
  RECT rect{};
  LONG_PTR style = 0;
  LONG_PTR ex_style = 0;
};

// Configure the Flutter Windows desktop window as a compact, frameless,
// always-on-top floating subtitle bar with optional mouse click-through.
inline void SetFloatingOverlayMode(
    HWND hwnd,
    bool enabled,
    bool click_through,
    WindowSavedState& state) {
  if (!hwnd) return;

  if (enabled) {
    if (!state.saved) {
      GetWindowRect(hwnd, &state.rect);
      state.style = GetWindowLongPtr(hwnd, GWL_STYLE);
      state.ex_style = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
      state.saved = true;
    }

    LONG_PTR new_style = (state.style & ~(WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU)) | WS_POPUP;
    LONG_PTR new_ex = state.ex_style | WS_EX_LAYERED | WS_EX_TOPMOST;
    if (click_through) {
      new_ex |= WS_EX_TRANSPARENT;
    } else {
      new_ex &= ~WS_EX_TRANSPARENT;
    }
    SetWindowLongPtr(hwnd, GWL_STYLE, new_style);
    SetWindowLongPtr(hwnd, GWL_EXSTYLE, new_ex);
    SetLayeredWindowAttributes(hwnd, 0, 242, LWA_ALPHA);

    // Position as a crisp bottom-center floating subtitle bar on the primary monitor.
    int screen_w = GetSystemMetrics(SM_CXSCREEN);
    int screen_h = GetSystemMetrics(SM_CYSCREEN);
    int bar_w = 760;
    int bar_h = 200;
    int x = (screen_w - bar_w) / 2;
    int y = screen_h - bar_h - 96;
    SetWindowPos(
        hwnd,
        HWND_TOPMOST,
        x, y, bar_w, bar_h,
        SWP_SHOWWINDOW | SWP_FRAMECHANGED);
  } else {
    LONG_PTR restore_style = state.saved ? state.style : WS_OVERLAPPEDWINDOW;
    LONG_PTR restore_ex = (state.saved ? state.ex_style : 0) & ~(WS_EX_TRANSPARENT | WS_EX_TOPMOST);
    SetWindowLongPtr(hwnd, GWL_STYLE, restore_style);
    SetWindowLongPtr(hwnd, GWL_EXSTYLE, restore_ex);
    SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);

    if (state.saved) {
      SetWindowPos(
          hwnd,
          HWND_NOTOPMOST,
          state.rect.left,
          state.rect.top,
          state.rect.right - state.rect.left,
          state.rect.bottom - state.rect.top,
          SWP_SHOWWINDOW | SWP_FRAMECHANGED);
    } else {
      SetWindowPos(
          hwnd,
          HWND_NOTOPMOST,
          0, 0, 0, 0,
          SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
    }
  }
}

inline void SetOverlayClickThrough(HWND hwnd, bool click_through) {
  if (!hwnd) return;
  LONG_PTR ex_style = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  ex_style |= WS_EX_LAYERED;
  if (click_through) {
    ex_style |= WS_EX_TRANSPARENT;
  } else {
    ex_style &= ~WS_EX_TRANSPARENT;
  }
  SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style);
  SetWindowPos(
      hwnd,
      nullptr,
      0, 0, 0, 0,
      SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

}  // namespace babelfloat
#endif
