#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#if defined(_WIN32) || defined(_WIN64)
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>

#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "user32.lib")

static moonbit_bytes_t kb_agent_bytes(const char *data, size_t len) {
  moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)len);
  if (len > 0 && data != NULL) {
    memcpy(out, data, len);
  }
  return out;
}

static void kb_append_str(char *buf, size_t cap, size_t *len, const char *s) {
  if (s == NULL) return;
  size_t n = strlen(s);
  if (*len + n >= cap) n = cap - *len - 1;
  if (n > 0) {
    memcpy(buf + *len, s, n);
    *len += n;
    buf[*len] = '\0';
  }
}

static void kb_append_wide(char *buf, size_t cap, size_t *len, const wchar_t *w) {
  if (w == NULL) return;
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
  if (n <= 1) return;
  char *tmp = (char *)malloc((size_t)n);
  if (tmp == NULL) return;
  WideCharToMultiByte(CP_UTF8, 0, w, -1, tmp, n, NULL, NULL);
  for (int i = 0; tmp[i] != '\0'; i++) {
    if (tmp[i] == '\n' || tmp[i] == '\r' || tmp[i] == '\t') tmp[i] = ' ';
  }
  kb_append_str(buf, cap, len, tmp);
  free(tmp);
}

typedef struct KbMonEnum {
  HMONITOR target;
  int count;
  int index;
  int primary;
  int width;
  int height;
} KbMonEnum;

static BOOL CALLBACK kb_mon_enum_proc(HMONITOR h, HDC hdc, LPRECT rc, LPARAM lp) {
  (void)hdc;
  (void)rc;
  KbMonEnum *e = (KbMonEnum *)lp;
  e->count++;
  if (h == e->target) {
    MONITORINFOEXW mi;
    ZeroMemory(&mi, sizeof(mi));
    mi.cbSize = sizeof(mi);
    if (GetMonitorInfoW(h, (LPMONITORINFO)&mi)) {
      e->index = e->count;
      e->primary = (mi.dwFlags & MONITORINFOF_PRIMARY) ? 1 : 0;
      e->width = mi.rcMonitor.right - mi.rcMonitor.left;
      e->height = mi.rcMonitor.bottom - mi.rcMonitor.top;
    }
  }
  return TRUE;
}

static int kb_monitor_info_for(HMONITOR target, int *index, int *count, int *primary, int *width, int *height) {
  KbMonEnum e;
  ZeroMemory(&e, sizeof(e));
  e.target = target;
  EnumDisplayMonitors(NULL, NULL, kb_mon_enum_proc, (LPARAM)&e);
  if (e.count <= 0) e.count = 1;
  if (e.index == 0) e.index = 1;
  if (e.width <= 0 || e.height <= 0) {
    MONITORINFO mi;
    ZeroMemory(&mi, sizeof(mi));
    mi.cbSize = sizeof(mi);
    if (target != NULL && GetMonitorInfoW(target, &mi)) {
      e.primary = (mi.dwFlags & MONITORINFOF_PRIMARY) ? 1 : 0;
      e.width = mi.rcMonitor.right - mi.rcMonitor.left;
      e.height = mi.rcMonitor.bottom - mi.rcMonitor.top;
    }
    if (e.width <= 0 || e.height <= 0) {
      e.width = GetSystemMetrics(SM_CXSCREEN);
      e.height = GetSystemMetrics(SM_CYSCREEN);
    }
  }
  *index = e.index;
  *count = e.count;
  *primary = e.primary;
  *width = e.width;
  *height = e.height;
  return 0;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_agent_screen_info(void) {
  static int dpi_ready = 0;
  if (!dpi_ready) {
    SetProcessDPIAware();
    dpi_ready = 1;
  }
  char out[4096];
  size_t len = 0;
  out[0] = '\0';
  HWND fg = GetForegroundWindow();
  wchar_t title[512];
  title[0] = L'\0';
  if (fg != NULL) {
    GetWindowTextW(fg, title, 512);
  }
  wchar_t proc_path[MAX_PATH + 4];
  proc_path[0] = L'\0';
  wchar_t proc_name[256];
  proc_name[0] = L'\0';
  if (fg != NULL) {
    DWORD pid = 0;
    GetWindowThreadProcessId(fg, &pid);
    if (pid != 0) {
      HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
      if (h != NULL) {
        DWORD cap = MAX_PATH + 3;
        if (QueryFullProcessImageNameW(h, 0, proc_path, &cap)) {
          wchar_t *slash = wcsrchr(proc_path, L'\\');
          const wchar_t *base = slash != NULL ? slash + 1 : proc_path;
          wcsncpy(proc_name, base, 255);
          proc_name[255] = L'\0';
          size_t plen = wcslen(proc_name);
          if (plen > 4 && _wcsicmp(proc_name + plen - 4, L".exe") == 0) {
            proc_name[plen - 4] = L'\0';
          }
        }
        CloseHandle(h);
      }
    }
  }
  POINT origin = { 0, 0 };
  HMONITOR target = fg != NULL ? MonitorFromWindow(fg, MONITOR_DEFAULTTOPRIMARY) : MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY);
  int idx = 1, count = 1, primary = 1, mw = 0, mh = 0;
  kb_monitor_info_for(target, &idx, &count, &primary, &mw, &mh);
  POINT pt;
  GetCursorPos(&pt);
  HMONITOR cmon = MonitorFromPoint(pt, MONITOR_DEFAULTTOPRIMARY);
  int cidx = 1, ccount = 1, cprimary = 0, cw = 0, ch = 0;
  kb_monitor_info_for(cmon, &cidx, &ccount, &cprimary, &cw, &ch);
  (void)ccount; (void)cprimary; (void)cw; (void)ch;

  char num[512];
  kb_append_str(out, sizeof(out), &len, "title=");
  kb_append_wide(out, sizeof(out), &len, title);
  kb_append_str(out, sizeof(out), &len, "\nprocess=");
  kb_append_wide(out, sizeof(out), &len, proc_name);
  snprintf(num, sizeof(num), "\nmonitor_index=%d\nmonitor_count=%d\nmonitor_width=%d\nmonitor_height=%d\nmonitor_primary=%d\ncursor_monitor=%d\ncursor_x=%ld\ncursor_y=%ld\n", idx, count, mw, mh, primary, cidx, (long)pt.x, (long)pt.y);
  kb_append_str(out, sizeof(out), &len, num);
  return kb_agent_bytes(out, len);
}

static char g_log_path_a[1024] = "";
static FILE *g_log_file = NULL;
static int g_log_tried = 0;

static void kb_agent_log_init(void) {
  if (g_log_tried) return;
  g_log_tried = 1;
  const char *override = getenv("KB_AGENT_LOG");
  if (override != NULL && override[0] != '\0') {
    strncpy(g_log_path_a, override, sizeof(g_log_path_a) - 1);
  } else {
    const char *local = getenv("LOCALAPPDATA");
    if (local == NULL || local[0] == '\0') local = getenv("TEMP");
    if (local == NULL || local[0] == '\0') local = ".";
    char dir1[900], dir2[900];
    snprintf(dir1, sizeof(dir1), "%s\\kb", local);
    snprintf(dir2, sizeof(dir2), "%s\\kb\\logs", local);
    /* Create directory chain via wide strings */
    wchar_t w1[900], w2[900];
    MultiByteToWideChar(CP_UTF8, 0, dir1, -1, w1, 900);
    CreateDirectoryW(w1, NULL);
    MultiByteToWideChar(CP_UTF8, 0, dir2, -1, w2, 900);
    CreateDirectoryW(w2, NULL);
    snprintf(g_log_path_a, sizeof(g_log_path_a), "%s\\agent-%lu.jsonl", dir2, (unsigned long)GetCurrentProcessId());
  }
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_agent_log_path(void) {
  kb_agent_log_init();
  return kb_agent_bytes(g_log_path_a, strlen(g_log_path_a));
}

MOONBIT_FFI_EXPORT void kb_agent_log(int32_t is_out, moonbit_bytes_t line_b) {
  kb_agent_log_init();
  const char *line = line_b == NULL ? "" : (const char *)line_b;
  if (g_log_file == NULL) {
    wchar_t wpath[1024];
    MultiByteToWideChar(CP_UTF8, 0, g_log_path_a, -1, wpath, 1024);
    g_log_file = _wfopen(wpath, L"ab");
  }
  if (g_log_file == NULL) return;
  ULONGLONG now = GetTickCount64();
  fprintf(g_log_file, "{\"ts\":%llu,\"dir\":\"%s\",\"msg\":%s}\n",
          (unsigned long long)now, is_out ? "out" : "in", line);
  fflush(g_log_file);
}

MOONBIT_FFI_EXPORT int32_t kb_agent_shell_open(moonbit_bytes_t target_b) {
  if (target_b == NULL) {
    return -1;
  }
  const char *target = (const char *)target_b;
  if (target[0] == '\0') {
    return -1;
  }
  int n = MultiByteToWideChar(CP_UTF8, 0, target, -1, NULL, 0);
  if (n <= 0) {
    return -1;
  }
  wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
  if (w == NULL) {
    return -1;
  }
  MultiByteToWideChar(CP_UTF8, 0, target, -1, w, n);
  HINSTANCE r = ShellExecuteW(NULL, L"open", w, NULL, NULL, SW_SHOWNORMAL);
  free(w);
  return ((INT_PTR)r > 32) ? 0 : -2;
}

#else

#include <string.h>

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_agent_screen_info(void) {
  return moonbit_make_bytes_raw(0);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_agent_log_path(void) {
  return moonbit_make_bytes_raw(0);
}

MOONBIT_FFI_EXPORT void kb_agent_log(int32_t is_out, moonbit_bytes_t line_b) {
  (void)is_out;
  (void)line_b;
}

MOONBIT_FFI_EXPORT int32_t kb_agent_shell_open(moonbit_bytes_t target_b) {
  (void)target_b;
  return -100;
}

#endif
