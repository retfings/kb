// kb Companion Overlay: a top-center, always-on-top, click-through status card
// drawn with GDI. It is excluded from screen capture so the agent never sees
// its own overlay. Windows-only for now (POSIX stubs below).
#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(_WIN32) || defined(_WIN64)

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")

#define KB_OVERLAY_CLASS L"KbCompanionOverlayClass"
#define KB_OVERLAY_BASE_W 600
#define KB_OVERLAY_BASE_H 148

static HWND g_overlay_hwnd = NULL;
static HFONT g_font_title = NULL;
static HFONT g_font_body = NULL;
static HFONT g_font_hint = NULL;
static HICON g_overlay_icon = NULL;
static HICON g_overlay_icon_next = NULL;
static int g_overlay_dpi = 96;

static char g_state[32] = "idle";
static char g_icon_path[1024] = "";
static wchar_t g_caption[1024] = L"";
static wchar_t g_hint[1024] = L"";
static int g_level = 0;
static int g_listening = 0;
static int g_live = 0;
static int g_visible = 0;

static wchar_t *kb_ov_widen(const char *s) {
  if (s == NULL) return NULL;
  int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
  if (n <= 0) return NULL;
  wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
  if (w != NULL) MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
  return w;
}

static const wchar_t *kb_state_label(const char *state) {
  if (strcmp(state, "listening") == 0) return L"Listening";
  if (strcmp(state, "thinking") == 0) return L"Thinking";
  if (strcmp(state, "working") == 0) return L"Working";
  if (strcmp(state, "paused") == 0) return L"Paused";
  if (strcmp(state, "error") == 0) return L"Can't find Search";
  if (strcmp(state, "done") == 0) return L"Done";
  return L"Idle";
}

static COLORREF kb_state_color(const char *state) {
  if (strcmp(state, "paused") == 0) return RGB(245, 181, 60);
  if (strcmp(state, "error") == 0) return RGB(240, 75, 120);
  return RGB(255, 106, 69);
}

static void kb_ov_cleanup_objects(void) {
  if (g_font_title) { DeleteObject(g_font_title); g_font_title = NULL; }
  if (g_font_body) { DeleteObject(g_font_body); g_font_body = NULL; }
  if (g_font_hint) { DeleteObject(g_font_hint); g_font_hint = NULL; }
  if (g_overlay_icon) { DestroyIcon(g_overlay_icon); g_overlay_icon = NULL; }
}

static void kb_ov_create_fonts(int dpi) {
  kb_ov_cleanup_objects();
  g_overlay_dpi = dpi;
  int h_title = -MulDiv(14, dpi, 72);
  int h_body = -MulDiv(11, dpi, 72);
  int h_hint = -MulDiv(8, dpi, 72);
  g_font_title = CreateFontW(h_title, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
      DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
      DEFAULT_PITCH | FF_SWISS, L"Microsoft YaHei UI");
  g_font_body = CreateFontW(h_body, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
      DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
      DEFAULT_PITCH | FF_SWISS, L"Microsoft YaHei UI");
  g_font_hint = CreateFontW(h_hint, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
      DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
      DEFAULT_PITCH | FF_SWISS, L"Microsoft YaHei UI");
}

static int kb_ov_scaled(int px) {
  return MulDiv(px, g_overlay_dpi, 96);
}

static void kb_ov_paint(HWND hwnd) {
  PAINTSTRUCT ps;
  HDC hdc = BeginPaint(hwnd, &ps);
  RECT rc;
  GetClientRect(hwnd, &rc);
  int w = rc.right - rc.left;
  int h = rc.bottom - rc.top;
  HDC mem = CreateCompatibleDC(hdc);
  HBITMAP bmp = CreateCompatibleBitmap(hdc, w, h);
  HGDIOBJ old_bmp = SelectObject(mem, bmp);
  HBRUSH bg = CreateSolidBrush(RGB(252, 252, 253));
  FillRect(mem, &rc, bg);
  DeleteObject(bg);

  int margin = kb_ov_scaled(18);
  int icon_size = kb_ov_scaled(84);
  int accent_w = kb_ov_scaled(6);
  COLORREF accent = kb_state_color(g_state);
  HBRUSH accent_brush = CreateSolidBrush(accent);
  RECT accent_rc = { 0, 0, accent_w, h };
  FillRect(mem, &accent_rc, accent_brush);
  DeleteObject(accent_brush);

  // state icon
  int icon_x = margin;
  int icon_y = (h - icon_size) / 2;
  if (g_overlay_icon != NULL) {
    DrawIconEx(mem, icon_x, icon_y, g_overlay_icon, icon_size, icon_size, 0, NULL, DI_NORMAL);
  }

  int text_x = icon_x + icon_size + kb_ov_scaled(14);
  int text_right = w - margin - (g_listening ? kb_ov_scaled(64) : 0);
  int title_h = kb_ov_scaled(34);
  RECT title_rc = { text_x, kb_ov_scaled(14), text_right, kb_ov_scaled(14) + title_h };
  wchar_t title[256];
  const wchar_t *label = kb_state_label(g_state);
  swprintf(title, 256, L"kb  ·  %ls%ls", label, g_live ? L"  ·  LIVE" : L"");
  SelectObject(mem, g_font_title);
  SetBkMode(mem, TRANSPARENT);
  SetTextColor(mem, accent);
  DrawTextW(mem, title, -1, &title_rc, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

  RECT cap_rc = { text_x, title_rc.bottom + kb_ov_scaled(2), text_right, h - kb_ov_scaled(34) };
  SelectObject(mem, g_font_body);
  SetTextColor(mem, RGB(34, 36, 44));
  DrawTextW(mem, g_caption, -1, &cap_rc, DT_LEFT | DT_TOP | DT_WORDBREAK | DT_END_ELLIPSIS | DT_NOPREFIX);

  RECT hint_rc = { text_x, h - kb_ov_scaled(31), w - margin, h - kb_ov_scaled(7) };
  SelectObject(mem, g_font_hint);
  SetTextColor(mem, RGB(122, 126, 138));
  DrawTextW(mem, g_hint, -1, &hint_rc, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);

  // audio level bars while listening
  if (g_listening) {
    int bars = 5;
    int bw = kb_ov_scaled(6);
    int gap = kb_ov_scaled(4);
    int base_x = w - margin - bars * (bw + gap) + gap;
    int center_y = h / 2;
    int max_h = kb_ov_scaled(48);
    int lvl = g_level;
    if (lvl < 0) lvl = 0;
    if (lvl > 100) lvl = 100;
    for (int i = 0; i < bars; i++) {
      int dist = i < (bars / 2) ? (bars / 2 - i) : (i - bars / 2);
      int factor = 100 - dist * 22;
      int bh = kb_ov_scaled(8) + MulDiv(max_h, lvl * factor, 10000);
      if (bh > max_h) bh = max_h;
      RECT br = { base_x + i * (bw + gap), center_y - bh / 2, base_x + i * (bw + gap) + bw, center_y + bh / 2 };
      HBRUSH bb = CreateSolidBrush(accent);
      HBRUSH oldb = SelectObject(mem, bb);
      RoundRect(mem, br.left, br.top, br.right, br.bottom, bw, bw);
      SelectObject(mem, oldb);
      DeleteObject(bb);
    }
  }

  // thin border
  HPEN pen = CreatePen(PS_SOLID, 1, RGB(224, 226, 232));
  HGDIOBJ old_pen = SelectObject(mem, pen);
  HGDIOBJ old_brush = SelectObject(mem, GetStockObject(HOLLOW_BRUSH));
  RoundRect(mem, 0, 0, w, h, kb_ov_scaled(20), kb_ov_scaled(20));
  SelectObject(mem, old_brush);
  SelectObject(mem, old_pen);
  DeleteObject(pen);

  BitBlt(hdc, 0, 0, w, h, mem, 0, 0, SRCCOPY);
  SelectObject(mem, old_bmp);
  DeleteObject(bmp);
  DeleteDC(mem);
  EndPaint(hwnd, &ps);
}

static LRESULT CALLBACK kb_overlay_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_PAINT:
      kb_ov_paint(hwnd);
      return 0;
    case WM_ERASEBKGND:
      return 1;
    case WM_NCHITTEST:
      return HTTRANSPARENT;
    case WM_SIZE:
      InvalidateRect(hwnd, NULL, TRUE);
      return 0;
    default:
      return DefWindowProcW(hwnd, msg, wp, lp);
  }
}

static void kb_ov_position(HWND hwnd) {
  int w = kb_ov_scaled(KB_OVERLAY_BASE_W);
  int h = kb_ov_scaled(KB_OVERLAY_BASE_H);
  RECT work;
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  int x = work.left + ((work.right - work.left) - w) / 2;
  int y = work.top + kb_ov_scaled(14);
  SetWindowPos(hwnd, HWND_TOPMOST, x, y, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
}

static int kb_ov_ensure(void) {
  if (g_overlay_hwnd != NULL && IsWindow(g_overlay_hwnd)) return 0;
  HDC screen = GetDC(NULL);
  int dpi = screen ? GetDeviceCaps(screen, LOGPIXELSX) : 96;
  if (screen) ReleaseDC(NULL, screen);
  if (dpi <= 0) dpi = 96;
  kb_ov_create_fonts(dpi);
  WNDCLASSEXW wc;
  ZeroMemory(&wc, sizeof(wc));
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = kb_overlay_proc;
  wc.hInstance = GetModuleHandleW(NULL);
  wc.hCursor = LoadCursorW(NULL, IDC_ARROW);
  wc.lpszClassName = KB_OVERLAY_CLASS;
  RegisterClassExW(&wc);
  int w = kb_ov_scaled(KB_OVERLAY_BASE_W);
  int h = kb_ov_scaled(KB_OVERLAY_BASE_H);
  g_overlay_hwnd = CreateWindowExW(
    WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT,
    KB_OVERLAY_CLASS,
    L"kb Companion",
    WS_POPUP,
    0, 0, w, h,
    NULL, NULL, GetModuleHandleW(NULL), NULL
  );
  if (g_overlay_hwnd == NULL) return -1;
  HRGN rgn = CreateRoundRectRgn(0, 0, w + 1, h + 1, kb_ov_scaled(20), kb_ov_scaled(20));
  SetWindowRgn(g_overlay_hwnd, rgn, TRUE);
  // Keep the overlay out of screenshots / capture APIs when supported.
  // KB_OVERLAY_CAPTURE=1 is a dev-only switch for screenshot tests.
  const char *cap_env = getenv("KB_OVERLAY_CAPTURE");
  if (cap_env == NULL || strcmp(cap_env, "1") != 0) {
    if (!SetWindowDisplayAffinity(g_overlay_hwnd, 0x00000011)) {
      SetWindowDisplayAffinity(g_overlay_hwnd, 0x00000001);
    }
  }
  kb_ov_position(g_overlay_hwnd);
  return 0;
}

static void kb_ov_apply_icon(void) {
  if (g_overlay_icon_next != NULL) {
    if (g_overlay_icon != NULL) DestroyIcon(g_overlay_icon);
    g_overlay_icon = g_overlay_icon_next;
    g_overlay_icon_next = NULL;
  }
}

MOONBIT_FFI_EXPORT int32_t kb_overlay_update(
  moonbit_bytes_t state_b,
  moonbit_bytes_t icon_path_b,
  moonbit_bytes_t caption_b,
  moonbit_bytes_t hint_b,
  int32_t level,
  int32_t listening,
  int32_t live
) {
  if (kb_ov_ensure() != 0) return -1;
  const char *state = state_b == NULL ? "idle" : (const char *)state_b;
  strncpy(g_state, state, sizeof(g_state) - 1);
  g_state[sizeof(g_state) - 1] = '\0';
  g_level = level;
  g_listening = listening ? 1 : 0;
  g_live = live ? 1 : 0;
  const char *icon_path = icon_path_b == NULL ? "" : (const char *)icon_path_b;
  HICON new_icon = NULL;
  if (icon_path[0] != '\0') {
    wchar_t *wpath = kb_ov_widen(icon_path);
    if (wpath != NULL) {
      int sz = kb_ov_scaled(96);
      new_icon = (HICON)LoadImageW(NULL, wpath, IMAGE_ICON, sz, sz, LR_LOADFROMFILE);
      free(wpath);
    }
  }
  if (new_icon != NULL) {
    if (g_overlay_icon_next != NULL) DestroyIcon(g_overlay_icon_next);
    g_overlay_icon_next = new_icon;
  }
  wchar_t *cap = kb_ov_widen(caption_b == NULL ? "" : (const char *)caption_b);
  if (cap != NULL) {
    wcsncpy(g_caption, cap, 1023);
    g_caption[1023] = L'\0';
    free(cap);
  }
  wchar_t *hint = kb_ov_widen(hint_b == NULL ? "" : (const char *)hint_b);
  if (hint != NULL) {
    wcsncpy(g_hint, hint, 1023);
    g_hint[1023] = L'\0';
    free(hint);
  }
  kb_ov_apply_icon();
  if (g_overlay_hwnd != NULL) {
    InvalidateRect(g_overlay_hwnd, NULL, FALSE);
    UpdateWindow(g_overlay_hwnd);
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_overlay_show(void) {
  if (kb_ov_ensure() != 0) return -1;
  g_visible = 1;
  ShowWindow(g_overlay_hwnd, SW_SHOWNOACTIVATE);
  kb_ov_position(g_overlay_hwnd);
  InvalidateRect(g_overlay_hwnd, NULL, FALSE);
  UpdateWindow(g_overlay_hwnd);
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_overlay_hide(void) {
  g_visible = 0;
  if (g_overlay_hwnd != NULL && IsWindow(g_overlay_hwnd)) {
    ShowWindow(g_overlay_hwnd, SW_HIDE);
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_overlay_visible(void) {
  return g_visible;
}

MOONBIT_FFI_EXPORT int32_t kb_overlay_shutdown(void) {
  if (g_overlay_hwnd != NULL && IsWindow(g_overlay_hwnd)) {
    DestroyWindow(g_overlay_hwnd);
  }
  g_overlay_hwnd = NULL;
  kb_ov_cleanup_objects();
  return 0;
}

#else

#include <stdint.h>

MOONBIT_FFI_EXPORT int32_t kb_overlay_update(
  moonbit_bytes_t state_b, moonbit_bytes_t icon_path_b,
  moonbit_bytes_t caption_b, moonbit_bytes_t hint_b,
  int32_t level, int32_t listening, int32_t live
) {
  (void)state_b; (void)icon_path_b; (void)caption_b; (void)hint_b;
  (void)level; (void)listening; (void)live;
  return -100;
}
MOONBIT_FFI_EXPORT int32_t kb_overlay_show(void) { return -100; }
MOONBIT_FFI_EXPORT int32_t kb_overlay_hide(void) { return 0; }
MOONBIT_FFI_EXPORT int32_t kb_overlay_visible(void) { return 0; }
MOONBIT_FFI_EXPORT int32_t kb_overlay_shutdown(void) { return 0; }

#endif
