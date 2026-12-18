#include <moonbit.h>
#include <stdint.h>

#if defined(_WIN32) || defined(_WIN64)
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

#pragma comment(lib, "user32.lib")

static DWORD kb_last_escape_tick = 0;

MOONBIT_FFI_EXPORT int32_t kb_live_mouse_move(int32_t x, int32_t y, int32_t frame_w, int32_t frame_h) {
  if (frame_w <= 0 || frame_h <= 0) {
    return -1;
  }
  int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
  int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
  int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  if (vw <= 0 || vh <= 0) {
    return -2;
  }
  if (x < 0) x = 0;
  if (y < 0) y = 0;
  if (x >= frame_w) x = frame_w - 1;
  if (y >= frame_h) y = frame_h - 1;
  int px = vx + (int)((int64_t)x * vw / frame_w);
  int py = vy + (int)((int64_t)y * vh / frame_h);
  return SetCursorPos(px, py) ? 0 : -3;
}

MOONBIT_FFI_EXPORT int32_t kb_live_mouse_button(int32_t button, int32_t down) {
  INPUT input;
  ZeroMemory(&input, sizeof(input));
  input.type = INPUT_MOUSE;
  DWORD flag = 0;
  if (button == 0) {
    flag = down ? MOUSEEVENTF_LEFTDOWN : MOUSEEVENTF_LEFTUP;
  } else if (button == 1) {
    flag = down ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_RIGHTUP;
  } else if (button == 2) {
    flag = down ? MOUSEEVENTF_MIDDLEDOWN : MOUSEEVENTF_MIDDLEUP;
  } else {
    return -1;
  }
  input.mi.dwFlags = flag;
  return SendInput(1, &input, sizeof(INPUT)) == 1 ? 0 : -2;
}

MOONBIT_FFI_EXPORT int32_t kb_live_scroll(int32_t dx_lines, int32_t dy_lines) {
  if (dy_lines != 0) {
    INPUT input;
    ZeroMemory(&input, sizeof(input));
    input.type = INPUT_MOUSE;
    input.mi.dwFlags = MOUSEEVENTF_WHEEL;
    input.mi.mouseData = (DWORD)(int32_t)(dy_lines * WHEEL_DELTA);
    if (SendInput(1, &input, sizeof(INPUT)) != 1) {
      return -2;
    }
  }
  if (dx_lines != 0) {
    INPUT input;
    ZeroMemory(&input, sizeof(input));
    input.type = INPUT_MOUSE;
    input.mi.dwFlags = MOUSEEVENTF_HWHEEL;
    input.mi.mouseData = (DWORD)(int32_t)(-dx_lines * WHEEL_DELTA);
    if (SendInput(1, &input, sizeof(INPUT)) != 1) {
      return -2;
    }
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_live_key(int32_t vk, int32_t extended, int32_t down) {
  if (vk <= 0 || vk > 0xFF) {
    return -1;
  }
  INPUT input;
  ZeroMemory(&input, sizeof(input));
  input.type = INPUT_KEYBOARD;
  input.ki.wVk = (WORD)vk;
  input.ki.wScan = (WORD)MapVirtualKeyW((UINT)vk, 0);
  DWORD flags = 0;
  if (!down) flags |= KEYEVENTF_KEYUP;
  if (extended) flags |= KEYEVENTF_EXTENDEDKEY;
  input.ki.dwFlags = flags;
  return SendInput(1, &input, sizeof(INPUT)) == 1 ? 0 : -2;
}

static int32_t kb_live_send_unicode(uint16_t code) {
  for (int phase = 0; phase < 2; phase++) {
    INPUT input;
    ZeroMemory(&input, sizeof(input));
    input.type = INPUT_KEYBOARD;
    input.ki.wVk = 0;
    input.ki.wScan = code;
    input.ki.dwFlags = KEYEVENTF_UNICODE | (phase ? KEYEVENTF_KEYUP : 0);
    if (SendInput(1, &input, sizeof(INPUT)) != 1) {
      return -2;
    }
  }
  return 0;
}

static int32_t kb_live_send_vk_tap(int32_t vk) {
  for (int phase = 0; phase < 2; phase++) {
    INPUT input;
    ZeroMemory(&input, sizeof(input));
    input.type = INPUT_KEYBOARD;
    input.ki.wVk = (WORD)vk;
    input.ki.wScan = (WORD)MapVirtualKeyW((UINT)vk, 0);
    input.ki.dwFlags = phase ? KEYEVENTF_KEYUP : 0;
    if (SendInput(1, &input, sizeof(INPUT)) != 1) {
      return -2;
    }
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_live_text(moonbit_bytes_t wide) {
  if (wide == NULL) {
    return -1;
  }
  const uint16_t *p = (const uint16_t *)wide;
  while (*p != 0) {
    uint16_t code = *p++;
    int32_t rc;
    if (code == 0x0A || code == 0x0D) {
      rc = kb_live_send_vk_tap(0x0D);
    } else if (code == 0x09) {
      rc = kb_live_send_vk_tap(0x09);
    } else {
      rc = kb_live_send_unicode(code);
    }
    if (rc != 0) {
      return rc;
    }
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_live_double_escape(void) {
  if (GetAsyncKeyState(VK_ESCAPE) & 0x0001) {
    DWORD now = GetTickCount();
    if (kb_last_escape_tick != 0 && (DWORD)(now - kb_last_escape_tick) <= 1000) {
      kb_last_escape_tick = 0;
      return 1;
    }
    kb_last_escape_tick = now;
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_live_screen_width(void) {
  return GetSystemMetrics(SM_CXVIRTUALSCREEN);
}

MOONBIT_FFI_EXPORT int32_t kb_live_screen_height(void) {
  return GetSystemMetrics(SM_CYVIRTUALSCREEN);
}

#else

MOONBIT_FFI_EXPORT int32_t kb_live_mouse_move(int32_t x, int32_t y, int32_t frame_w, int32_t frame_h) {
  (void)x; (void)y; (void)frame_w; (void)frame_h;
  return -100;
}

MOONBIT_FFI_EXPORT int32_t kb_live_mouse_button(int32_t button, int32_t down) {
  (void)button; (void)down;
  return -100;
}

MOONBIT_FFI_EXPORT int32_t kb_live_scroll(int32_t dx_lines, int32_t dy_lines) {
  (void)dx_lines; (void)dy_lines;
  return -100;
}

MOONBIT_FFI_EXPORT int32_t kb_live_key(int32_t vk, int32_t extended, int32_t down) {
  (void)vk; (void)extended; (void)down;
  return -100;
}

MOONBIT_FFI_EXPORT int32_t kb_live_text(moonbit_bytes_t wide) {
  (void)wide;
  return -100;
}

MOONBIT_FFI_EXPORT int32_t kb_live_double_escape(void) {
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_live_screen_width(void) {
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_live_screen_height(void) {
  return 0;
}

#endif
