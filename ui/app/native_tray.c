#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static moonbit_bytes_t kb_bytes_from_utf8(const char *data, size_t len) {
  moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)len);
  if (len > 0 && data != NULL) {
    memcpy(out, data, len);
  }
  return out;
}

#if defined(_WIN32) || defined(_WIN64)

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>

#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "advapi32.lib")

#define KB_TRAY_CALLBACK (WM_APP + 0x41)
#define KB_TRAY_ID 1

static HWND g_tray_hwnd = NULL;
static HICON g_tray_icon = NULL;
static int g_tray_icon_owned = 0;
static NOTIFYICONDATAW g_nid;
static int g_tray_added = 0;
static UINT g_taskbar_created = 0;
static int g_pending_toggle = 0;
static int g_pending_stop = 0;
static int g_pending_pause = 0;
static DWORD g_last_esc_tick = 0;
static volatile int g_user_input_flag = 0;
static HHOOK g_mouse_hook = NULL;
static HHOOK g_key_hook = NULL;

static LRESULT CALLBACK kb_ll_mouse_proc(int code, WPARAM wp, LPARAM lp) {
  if (code == HC_ACTION && wp == WM_MOUSEMOVE) {
    MSLLHOOKSTRUCT *m = (MSLLHOOKSTRUCT *)lp;
    if (m != NULL && !(m->flags & LLMHF_INJECTED)) {
      HWND fg = GetForegroundWindow();
      DWORD pid = 0;
      if (fg != NULL) GetWindowThreadProcessId(fg, &pid);
      if (pid != GetCurrentProcessId()) g_user_input_flag = 1;
    }
  }
  return CallNextHookEx(NULL, code, wp, lp);
}

static LRESULT CALLBACK kb_ll_key_proc(int code, WPARAM wp, LPARAM lp) {
  if (code == HC_ACTION && (wp == WM_KEYDOWN || wp == WM_SYSKEYDOWN)) {
    KBDLLHOOKSTRUCT *k = (KBDLLHOOKSTRUCT *)lp;
    if (k != NULL && !(k->flags & LLKHF_INJECTED)) {
      HWND fg = GetForegroundWindow();
      DWORD pid = 0;
      if (fg != NULL) GetWindowThreadProcessId(fg, &pid);
      if (pid != GetCurrentProcessId()) g_user_input_flag = 1;
    }
  }
  return CallNextHookEx(NULL, code, wp, lp);
}

static void kb_install_input_watch(void) {
  if (g_mouse_hook == NULL) {
    g_mouse_hook = SetWindowsHookExW(WH_MOUSE_LL, kb_ll_mouse_proc, GetModuleHandleW(NULL), 0);
  }
  if (g_key_hook == NULL) {
    g_key_hook = SetWindowsHookExW(WH_KEYBOARD_LL, kb_ll_key_proc, GetModuleHandleW(NULL), 0);
  }
}

static void kb_uninstall_input_watch(void) {
  if (g_mouse_hook != NULL) {
    UnhookWindowsHookEx(g_mouse_hook);
    g_mouse_hook = NULL;
  }
  if (g_key_hook != NULL) {
    UnhookWindowsHookEx(g_key_hook);
    g_key_hook = NULL;
  }
}

static wchar_t *kb_widen(const char *s) {
  if (s == NULL) {
    return NULL;
  }
  int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
  if (n <= 0) {
    return NULL;
  }
  wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
  if (w != NULL) {
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
  }
  return w;
}

static int kb_file_exists_w(const wchar_t *path) {
  DWORD attr = GetFileAttributesW(path);
  return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

static int kb_exe_dir_w(wchar_t *out, size_t cap) {
  if (GetModuleFileNameW(NULL, out, (DWORD)cap) == 0) {
    return -1;
  }
  wchar_t *slash = wcsrchr(out, L'\\');
  if (slash == NULL) {
    return -1;
  }
  *slash = L'\0';
  return 0;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_asset_path(moonbit_bytes_t rel_b) {
  const char *rel = (const char *)rel_b;
  if (rel == NULL || rel[0] == '\0') {
    return kb_bytes_from_utf8("", 0);
  }
  wchar_t wrel[512];
  size_t rl = strlen(rel);
  if (rl >= 500) {
    return kb_bytes_from_utf8("", 0);
  }
  for (size_t i = 0; i <= rl; i++) {
    wrel[i] = rel[i] == '/' ? L'\\' : (wchar_t)(unsigned char)rel[i];
  }
  wchar_t candidates[4][1024];
  int count = 0;
  wchar_t exe_dir[MAX_PATH + 4];
  if (kb_exe_dir_w(exe_dir, MAX_PATH + 1) == 0) {
    swprintf(candidates[count], 1024, L"%ls\\assets\\%ls", exe_dir, wrel);
    count++;
  }
  wchar_t cwd[1024];
  DWORD cwd_len = GetCurrentDirectoryW(1024, cwd);
  if (cwd_len > 0 && cwd_len < 1024) {
    swprintf(candidates[count], 1024, L"%ls\\assets\\%ls", cwd, wrel);
    count++;
    swprintf(candidates[count], 1024, L"%ls\\..\\assets\\%ls", cwd, wrel);
    count++;
  }
  for (int i = 0; i < count; i++) {
    if (kb_file_exists_w(candidates[i])) {
      int n = WideCharToMultiByte(CP_UTF8, 0, candidates[i], -1, NULL, 0, NULL, NULL);
      if (n > 1 && n <= 4096) {
        char buf[4096];
        WideCharToMultiByte(CP_UTF8, 0, candidates[i], -1, buf, sizeof(buf), NULL, NULL);
        return kb_bytes_from_utf8(buf, (size_t)(n - 1));
      }
    }
  }
  return kb_bytes_from_utf8("", 0);
}

static int kb_settings_path_w(wchar_t *out, size_t cap) {
  wchar_t base[MAX_PATH + 4];
  DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH + 1);
  if (n == 0 || n >= MAX_PATH + 1) {
    return -1;
  }
  wchar_t dir[MAX_PATH + 16];
  swprintf(dir, MAX_PATH + 16, L"%ls\\kb", base);
  CreateDirectoryW(dir, NULL);
  swprintf(out, cap, L"%ls\\ui-settings.txt", dir);
  return 0;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_settings_load(void) {
  wchar_t path[MAX_PATH + 40];
  if (kb_settings_path_w(path, MAX_PATH + 40) != 0) {
    return kb_bytes_from_utf8("", 0);
  }
  FILE *f = _wfopen(path, L"rb");
  if (f == NULL) {
    return kb_bytes_from_utf8("", 0);
  }
  char *buf = NULL;
  size_t len = 0, cap = 0;
  char chunk[512];
  size_t got;
  while ((got = fread(chunk, 1, sizeof(chunk), f)) > 0) {
    if (len + got + 1 > cap) {
      size_t ncap = cap == 0 ? 512 : cap * 2;
      while (ncap < len + got + 1) ncap *= 2;
      char *nb = (char *)realloc(buf, ncap);
      if (nb == NULL) break;
      buf = nb;
      cap = ncap;
    }
    memcpy(buf + len, chunk, got);
    len += got;
  }
  fclose(f);
  moonbit_bytes_t out = kb_bytes_from_utf8(buf == NULL ? "" : buf, len);
  free(buf);
  return out;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_settings_save(moonbit_bytes_t state_b, moonbit_bytes_t tray_b) {
  const char *state = state_b == NULL ? "idle" : (const char *)state_b;
  const char *tray = tray_b == NULL ? "state" : (const char *)tray_b;
  wchar_t path[MAX_PATH + 40];
  if (kb_settings_path_w(path, MAX_PATH + 40) != 0) {
    return -1;
  }
  FILE *f = _wfopen(path, L"wb");
  if (f == NULL) {
    return -1;
  }
  fprintf(f, "state=%s\ntray=%s\n", state, tray);
  fclose(f);
  return 0;
}

static void kb_show_main_window(void);

static int kb_show_main_for_title(const wchar_t *title) {
  if (title == NULL || title[0] == L'\0') {
    return -1;
  }
  kb_show_main_window();
  return 0;
}

static wchar_t g_main_title[256] = L"kb — Klein Bottle";
static HWND g_main_hwnd = NULL;
static WNDPROC g_main_orig_proc = NULL;
static int g_exit_requested = 0;

static LRESULT CALLBACK kb_main_subclass_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (msg == WM_CLOSE && !g_exit_requested && g_tray_added) {
    /* Close button hides kb to the notification area; Exit in the tray menu really exits.
       When the tray icon is disabled there is no way to restore, so close normally. */
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (msg == WM_DESTROY && g_main_hwnd == hwnd) {
    g_main_hwnd = NULL;
  }
  WNDPROC orig = g_main_orig_proc != NULL ? g_main_orig_proc : DefWindowProcW;
  return CallWindowProcW(orig, hwnd, msg, wp, lp);
}

static void kb_try_hook_main(void) {
  if (g_main_hwnd != NULL && IsWindow(g_main_hwnd)) {
    return;
  }
  g_main_hwnd = NULL;
  g_main_orig_proc = NULL;
  HWND h = FindWindowW(NULL, g_main_title);
  if (h == NULL) {
    return;
  }
  g_main_hwnd = h;
  g_main_orig_proc = (WNDPROC)SetWindowLongPtrW(h, GWLP_WNDPROC, (LONG_PTR)kb_main_subclass_proc);
}

static void kb_show_main_window(void) {
  kb_try_hook_main();
  HWND h = g_main_hwnd;
  if (h == NULL || !IsWindow(h)) {
    h = FindWindowW(NULL, g_main_title);
  }
  if (h == NULL) {
    return;
  }
  if (IsIconic(h)) {
    ShowWindow(h, SW_RESTORE);
  } else {
    ShowWindow(h, SW_SHOW);
  }
  SetForegroundWindow(h);
}

static LRESULT CALLBACK kb_tray_proc2(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (msg == WM_TIMER) {
    kb_try_hook_main();
    return 0;
  }
  if (msg == WM_HOTKEY) {
    if (wp == 1) {
      g_pending_toggle = 1;
    }
    return 0;
  }
  if (g_taskbar_created != 0 && msg == g_taskbar_created) {
    if (g_tray_added) {
      Shell_NotifyIconW(NIM_ADD, &g_nid);
    }
    return 0;
  }
  if (msg == KB_TRAY_CALLBACK) {
    UINT ev = (UINT)(lp & 0xFFFF);
    if (ev == WM_LBUTTONUP || ev == WM_LBUTTONDBLCLK) {
      kb_show_main_for_title(g_main_title);
      return 0;
    }
    if (ev == WM_RBUTTONUP) {
      HMENU menu = CreatePopupMenu();
      if (menu == NULL) {
        return 0;
      }
      AppendMenuW(menu, MF_STRING, 1, L"Open kb");
      AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
      AppendMenuW(menu, MF_STRING, 3, L"Talk / Mute");
      AppendMenuW(menu, MF_STRING, 4, L"Pause / Resume");
      AppendMenuW(menu, MF_STRING, 5, L"Stop task");
      AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
      AppendMenuW(menu, MF_STRING, 2, L"Exit");
      POINT pt;
      GetCursorPos(&pt);
      SetForegroundWindow(hwnd);
      int cmd = TrackPopupMenu(
        menu,
        TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY,
        pt.x,
        pt.y,
        0,
        hwnd,
        NULL
      );
      PostMessageW(hwnd, WM_NULL, 0, 0);
      DestroyMenu(menu);
      if (cmd == 1) {
        kb_show_main_window();
      } else if (cmd == 3) {
        g_pending_toggle = 1;
      } else if (cmd == 4) {
        g_pending_pause = 1;
      } else if (cmd == 5) {
        g_pending_stop = 1;
      } else if (cmd == 2) {
        g_exit_requested = 1;
        kb_try_hook_main();
        HWND main_hwnd = g_main_hwnd != NULL ? g_main_hwnd : FindWindowW(NULL, g_main_title);
        if (main_hwnd != NULL) {
          PostMessageW(main_hwnd, WM_CLOSE, 0, 0);
        } else {
          PostQuitMessage(0);
        }
      }
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

static int kb_tray_ensure_window(void) {
  if (g_tray_hwnd != NULL) {
    return 0;
  }
  WNDCLASSEXW wc;
  ZeroMemory(&wc, sizeof(wc));
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = kb_tray_proc2;
  wc.hInstance = GetModuleHandleW(NULL);
  wc.lpszClassName = L"KbTrayHostWindowClass";
  RegisterClassExW(&wc);
  g_tray_hwnd = CreateWindowExW(
    0,
    L"KbTrayHostWindowClass",
    L"kb tray host",
    WS_OVERLAPPED,
    0,
    0,
    0,
    0,
    NULL,
    NULL,
    GetModuleHandleW(NULL),
    NULL
  );
  if (g_tray_hwnd == NULL) {
    return -1;
  }
  g_taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");
  ZeroMemory(&g_nid, sizeof(g_nid));
  g_nid.cbSize = sizeof(g_nid);
  g_nid.hWnd = g_tray_hwnd;
  g_nid.uID = KB_TRAY_ID;
  g_nid.uCallbackMessage = KB_TRAY_CALLBACK;
  g_nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  SetTimer(g_tray_hwnd, 1, 300, NULL);
  RegisterHotKey(g_tray_hwnd, 1, MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT, VK_SPACE);
  kb_install_input_watch();
  kb_try_hook_main();
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_poll_events(void) {
  kb_tray_ensure_window();
  int flags = 0;
  if (g_pending_toggle) {
    g_pending_toggle = 0;
    flags |= 1;
  }
  if (g_pending_stop) {
    g_pending_stop = 0;
    flags |= 2;
  }
  if (g_pending_pause) {
    g_pending_pause = 0;
    flags |= 4;
  }
  if (g_user_input_flag) {
    g_user_input_flag = 0;
    flags |= 8;
  }
  // Esc twice within 1 second stops the current task and listening.
  if (GetAsyncKeyState(VK_ESCAPE) & 0x0001) {
    DWORD now = GetTickCount();
    if (g_last_esc_tick != 0 && now - g_last_esc_tick <= 1000) {
      flags |= 2;
      g_last_esc_tick = 0;
    } else {
      g_last_esc_tick = now;
    }
  }
  return flags;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_update(moonbit_bytes_t icon_path_b, moonbit_bytes_t tooltip_b, moonbit_bytes_t title_b) {
  if (kb_tray_ensure_window() != 0) {
    return -1;
  }
  const char *icon_path = icon_path_b == NULL ? "" : (const char *)icon_path_b;
  const char *tooltip = tooltip_b == NULL ? "kb" : (const char *)tooltip_b;
  const char *title = title_b == NULL ? "" : (const char *)title_b;
  if (title[0] != '\0') {
    wchar_t *wt = kb_widen(title);
    if (wt != NULL) {
      wcsncpy(g_main_title, wt, 255);
      g_main_title[255] = L'\0';
      free(wt);
    }
  }
  HICON new_icon = NULL;
  int new_owned = 0;
  if (icon_path[0] != '\0') {
    wchar_t *wpath = kb_widen(icon_path);
    if (wpath != NULL) {
      new_icon = (HICON)LoadImageW(
        NULL,
        wpath,
        IMAGE_ICON,
        0,
        0,
        LR_LOADFROMFILE | LR_DEFAULTSIZE
      );
      free(wpath);
      if (new_icon != NULL) {
        new_owned = 1;
      }
    }
    if (new_icon == NULL) {
      return -2;
    }
  } else {
    new_icon = LoadIconW(NULL, (LPCWSTR)IDI_APPLICATION);
    new_owned = 0;
    if (new_icon == NULL) {
      return -3;
    }
  }
  wchar_t *wtip = kb_widen(tooltip);
  if (wtip != NULL) {
    wcsncpy(g_nid.szTip, wtip, 127);
    g_nid.szTip[127] = L'\0';
    free(wtip);
  }
  g_nid.hIcon = new_icon;
  BOOL ok;
  if (!g_tray_added) {
    ok = Shell_NotifyIconW(NIM_ADD, &g_nid);
  } else {
    ok = Shell_NotifyIconW(NIM_MODIFY, &g_nid);
  }
  if (!ok) {
    if (new_owned) {
      DestroyIcon(new_icon);
    }
    return -4;
  }
  if (g_tray_icon_owned && g_tray_icon != NULL) {
    DestroyIcon(g_tray_icon);
  }
  g_tray_icon = new_icon;
  g_tray_icon_owned = new_owned;
  g_tray_added = 1;
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_hide(void) {
  if (g_tray_hwnd != NULL && g_tray_added) {
    Shell_NotifyIconW(NIM_DELETE, &g_nid);
    g_tray_added = 0;
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_shutdown(void) {
  g_exit_requested = 0;
  g_main_hwnd = NULL;
  g_main_orig_proc = NULL;
  kb_uninstall_input_watch();
  if (g_tray_hwnd != NULL) {
    UnregisterHotKey(g_tray_hwnd, 1);
    KillTimer(g_tray_hwnd, 1);
    if (g_tray_added) {
      Shell_NotifyIconW(NIM_DELETE, &g_nid);
      g_tray_added = 0;
    }
    DestroyWindow(g_tray_hwnd);
    g_tray_hwnd = NULL;
  }
  if (g_tray_icon_owned && g_tray_icon != NULL) {
    DestroyIcon(g_tray_icon);
  }
  g_tray_icon = NULL;
  g_tray_icon_owned = 0;
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_autostart_get(void) {
  HKEY key;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) {
    return 0;
  }
  wchar_t buf[1024];
  DWORD size = sizeof(buf);
  DWORD type = 0;
  LONG rc = RegQueryValueExW(key, L"kb", NULL, &type, (LPBYTE)buf, &size);
  RegCloseKey(key);
  return rc == ERROR_SUCCESS ? 1 : 0;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_autostart_set(int32_t enable) {
  HKEY key;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_SET_VALUE, &key) != ERROR_SUCCESS) {
    return -1;
  }
  LONG rc;
  if (enable) {
    wchar_t exe[MAX_PATH + 4];
    if (GetModuleFileNameW(NULL, exe, MAX_PATH + 1) == 0) {
      RegCloseKey(key);
      return -1;
    }
    wchar_t value[MAX_PATH + 8];
    swprintf(value, MAX_PATH + 8, L"\"%ls\"", exe);
    rc = RegSetValueExW(key, L"kb", 0, REG_SZ, (const BYTE *)value, (DWORD)((wcslen(value) + 1) * sizeof(wchar_t)));
  } else {
    rc = RegDeleteValueW(key, L"kb");
    if (rc == ERROR_FILE_NOT_FOUND) {
      rc = ERROR_SUCCESS;
    }
  }
  RegCloseKey(key);
  return rc == ERROR_SUCCESS ? 0 : -1;
}

#else

#include <sys/stat.h>
#include <sys/types.h>

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_asset_path(moonbit_bytes_t rel_b) {
  const char *rel = (const char *)rel_b;
  if (rel == NULL || rel[0] == '\0') {
    return kb_bytes_from_utf8("", 0);
  }
  char candidates[3][1024];
  const char *home = getenv("HOME");
  int count = 0;
  snprintf(candidates[count++], 1024, "assets/%s", rel);
  snprintf(candidates[count++], 1024, "../assets/%s", rel);
  if (home != NULL && home[0] != '\0') {
    snprintf(candidates[count++], 1024, "%s/Applications/kb.app/Contents/Resources/assets/%s", home, rel);
  }
  for (int i = 0; i < count; i++) {
    FILE *f = fopen(candidates[i], "rb");
    if (f != NULL) {
      fclose(f);
      return kb_bytes_from_utf8(candidates[i], strlen(candidates[i]));
    }
  }
  return kb_bytes_from_utf8("", 0);
}

static int kb_settings_path_posix(char *out, size_t cap) {
  const char *xdg = getenv("XDG_CONFIG_HOME");
  const char *home = getenv("HOME");
  if (xdg != NULL && xdg[0] != '\0') {
    char dir[900];
    snprintf(dir, sizeof(dir), "%s/kb", xdg);
    mkdir(xdg, 0755);
    mkdir(dir, 0755);
    snprintf(out, cap, "%s/ui-settings.txt", dir);
    return 0;
  }
  if (home != NULL && home[0] != '\0') {
    char dir1[900], dir2[900];
    snprintf(dir1, sizeof(dir1), "%s/.config", home);
    snprintf(dir2, sizeof(dir2), "%s/.config/kb", home);
    mkdir(dir1, 0755);
    mkdir(dir2, 0755);
    snprintf(out, cap, "%s/ui-settings.txt", dir2);
    return 0;
  }
  return -1;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_settings_load(void) {
  char path[1024];
  if (kb_settings_path_posix(path, sizeof(path)) != 0) {
    return kb_bytes_from_utf8("", 0);
  }
  FILE *f = fopen(path, "rb");
  if (f == NULL) {
    return kb_bytes_from_utf8("", 0);
  }
  char *buf = NULL;
  size_t len = 0, cap = 0;
  char chunk[512];
  size_t got;
  while ((got = fread(chunk, 1, sizeof(chunk), f)) > 0) {
    if (len + got + 1 > cap) {
      size_t ncap = cap == 0 ? 512 : cap * 2;
      while (ncap < len + got + 1) ncap *= 2;
      char *nb = (char *)realloc(buf, ncap);
      if (nb == NULL) break;
      buf = nb;
      cap = ncap;
    }
    memcpy(buf + len, chunk, got);
    len += got;
  }
  fclose(f);
  moonbit_bytes_t out = kb_bytes_from_utf8(buf == NULL ? "" : buf, len);
  free(buf);
  return out;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_settings_save(moonbit_bytes_t state_b, moonbit_bytes_t tray_b) {
  char path[1024];
  if (kb_settings_path_posix(path, sizeof(path)) != 0) {
    return -1;
  }
  FILE *f = fopen(path, "wb");
  if (f == NULL) {
    return -1;
  }
  const char *state = state_b == NULL ? "idle" : (const char *)state_b;
  const char *tray = tray_b == NULL ? "state" : (const char *)tray_b;
  fprintf(f, "state=%s\ntray=%s\n", state, tray);
  fclose(f);
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_update(moonbit_bytes_t icon_path_b, moonbit_bytes_t tooltip_b, moonbit_bytes_t title_b) {
  (void)icon_path_b;
  (void)tooltip_b;
  (void)title_b;
  return -1;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_hide(void) {
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_shutdown(void) {
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_tray_poll_events(void) {
  return 0;
}


MOONBIT_FFI_EXPORT int32_t kb_ui_autostart_get(void) {
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_autostart_set(int32_t enable) {
  (void)enable;
  return -1;
}

#endif
