// kb-ui realtime runtime bridge:
//  - spawns kb-agent.exe and kb-voice.exe as hidden child processes
//  - line-oriented UTF-8 pipes for NDJSON protocols (no network ports)
//  - timer-queue tick used by the MoUI poll subscription
#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

#pragma comment(lib, "user32.lib")

typedef struct KbProc {
  int started;
  volatile int running;
  HANDLE process;
  HANDLE thread;
  HANDLE stdin_write;
  HANDLE stdout_read;
  HANDLE reader_thread;
  CRITICAL_SECTION send_lock;
  CRITICAL_SECTION queue_lock;
  char **queue;
  int q_head;
  int q_tail;
  int q_cap;
} KbProc;

static KbProc g_procs[2];
static int g_locks_ready = 0;
static CRITICAL_SECTION g_init_lock;

static void kb_locks_init(void) {
  if (g_locks_ready) return;
  InitializeCriticalSection(&g_init_lock);
  for (int i = 0; i < 2; i++) {
    InitializeCriticalSection(&g_procs[i].send_lock);
    InitializeCriticalSection(&g_procs[i].queue_lock);
  }
  g_locks_ready = 1;
}

static wchar_t *kb_widen(const char *s) {
  if (s == NULL) return NULL;
  int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
  if (n <= 0) return NULL;
  wchar_t *w = (wchar_t *)malloc((size_t)n * sizeof(wchar_t));
  if (w != NULL) MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
  return w;
}

static int kb_file_exists_w(const wchar_t *path) {
  DWORD attr = GetFileAttributesW(path);
  return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

static int kb_bytes_from_wide(moonbit_bytes_t *out, const wchar_t *w) {
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
  if (n <= 1 || n > 4096) return -1;
  char buf[4096];
  WideCharToMultiByte(CP_UTF8, 0, w, -1, buf, sizeof(buf), NULL, NULL);
  *out = kb_bytes_from_utf8(buf, (size_t)(n - 1));
  return 0;
}

static int kb_resolve_tool(int which, wchar_t *out, size_t cap) {
  const char *env_name = which == 0 ? "KB_AGENT" : "KB_VOICE";
  const char *env = getenv(env_name);
  if (env != NULL && env[0] != '\0') {
    wchar_t *w = kb_widen(env);
    if (w != NULL) {
      int ok = kb_file_exists_w(w);
      if (ok) {
        wcsncpy(out, w, cap - 1);
        out[cap - 1] = L'\0';
      }
      free(w);
      if (ok) return 0;
    }
  }
  wchar_t exe_dir[MAX_PATH + 4];
  if (GetModuleFileNameW(NULL, exe_dir, MAX_PATH + 1) > 0) {
    wchar_t *slash = wcsrchr(exe_dir, L'\\');
    if (slash != NULL) {
      *slash = L'\0';
      swprintf(out, cap, L"%ls\\%ls", exe_dir, which == 0 ? L"kb-agent.exe" : L"kb-voice.exe");
      if (kb_file_exists_w(out)) return 0;
    }
  }
  const wchar_t *candidates_agent[] = {
    L"..\\_build\\native\\debug\\build\\cmd\\agent\\agent.exe",
    L"..\\_build\\native\\release\\build\\cmd\\agent\\agent.exe",
    L"_build\\native\\debug\\build\\cmd\\agent\\agent.exe",
    L"_build\\native\\release\\build\\cmd\\agent\\agent.exe",
    NULL,
  };
  const wchar_t *candidates_voice[] = {
    L"..\\tools\\voice\\bin\\kb-voice.exe",
    L"tools\\voice\\bin\\kb-voice.exe",
    L"..\\..\\tools\\voice\\bin\\kb-voice.exe",
    L"kb-voice.exe",
    NULL,
  };
  const wchar_t **candidates = which == 0 ? candidates_agent : candidates_voice;
  for (int i = 0; candidates[i] != NULL; i++) {
    if (kb_file_exists_w(candidates[i])) {
      wcsncpy(out, candidates[i], cap - 1);
      out[cap - 1] = L'\0';
      return 0;
    }
  }
  return -1;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_resolve_tool(int32_t which) {
  wchar_t path[MAX_PATH + 16];
  if (kb_resolve_tool(which, path, MAX_PATH + 16) != 0) {
    return kb_bytes_from_utf8("", 0);
  }
  moonbit_bytes_t out = kb_bytes_from_utf8("", 0);
  if (kb_bytes_from_wide(&out, path) != 0) {
    return kb_bytes_from_utf8("", 0);
  }
  return out;
}

static void kb_enqueue_line(KbProc *p, const char *data, size_t len) {
  if (len == 0) return;
  char *copy = (char *)malloc(len + 1);
  if (copy == NULL) return;
  memcpy(copy, data, len);
  copy[len] = '\0';
  EnterCriticalSection(&p->queue_lock);
  if (p->q_head == p->q_tail) {
    p->q_head = 0;
    p->q_tail = 0;
  }
  if (p->q_tail >= p->q_cap) {
    if (p->q_head > 0) {
      int n = p->q_tail - p->q_head;
      for (int i = 0; i < n; i++) p->queue[i] = p->queue[p->q_head + i];
      p->q_head = 0;
      p->q_tail = n;
    }
    if (p->q_tail >= p->q_cap) {
      int ncap = p->q_cap == 0 ? 64 : p->q_cap * 2;
      char **nq = (char **)realloc(p->queue, (size_t)ncap * sizeof(char *));
      if (nq != NULL) {
        p->queue = nq;
        p->q_cap = ncap;
      }
    }
  }
  if (p->q_tail < p->q_cap) {
    p->queue[p->q_tail++] = copy;
    copy = NULL;
  }
  LeaveCriticalSection(&p->queue_lock);
  if (copy != NULL) free(copy);
}

static DWORD WINAPI kb_proc_reader(LPVOID arg) {
  KbProc *p = (KbProc *)arg;
  char chunk[4096];
  char *line = NULL;
  size_t line_len = 0, line_cap = 0;
  DWORD got = 0;
  while (ReadFile(p->stdout_read, chunk, sizeof(chunk), &got, NULL) && got > 0) {
    for (DWORD i = 0; i < got; i++) {
      char c = chunk[i];
      if (c == '\n') {
        size_t len = line_len;
        if (len > 0 && line[len - 1] == '\r') len--;
        kb_enqueue_line(p, line == NULL ? "" : line, len);
        line_len = 0;
      } else {
        if (line_len + 1 >= line_cap) {
          size_t ncap = line_cap == 0 ? 1024 : line_cap * 2;
          char *nl = (char *)realloc(line, ncap);
          if (nl == NULL) break;
          line = nl;
          line_cap = ncap;
        }
        if (line != NULL) line[line_len++] = c;
      }
    }
  }
  if (line_len > 0) {
    size_t len = line_len;
    if (len > 0 && line[len - 1] == '\r') len--;
    kb_enqueue_line(p, line, len);
  }
  free(line);
  p->running = 0;
  return 0;
}

static int kb_proc_start(int idx) {
  kb_locks_init();
  KbProc *p = &g_procs[idx];
  if (p->started) return 0;
  wchar_t exe[MAX_PATH + 16];
  if (kb_resolve_tool(idx, exe, MAX_PATH + 16) != 0) {
    return idx == 0 ? -10 : -11;
  }
  SECURITY_ATTRIBUTES sa;
  ZeroMemory(&sa, sizeof(sa));
  sa.nLength = sizeof(sa);
  sa.bInheritHandle = TRUE;
  HANDLE child_stdin_r = NULL, child_stdout_w = NULL;
  HANDLE parent_stdin_w = NULL, parent_stdout_r = NULL;
  if (!CreatePipe(&child_stdin_r, &parent_stdin_w, &sa, 0)) return -1;
  if (!CreatePipe(&parent_stdout_r, &child_stdout_w, &sa, 0)) {
    CloseHandle(child_stdin_r);
    CloseHandle(parent_stdin_w);
    return -1;
  }
  SetHandleInformation(parent_stdin_w, HANDLE_FLAG_INHERIT, 0);
  SetHandleInformation(parent_stdout_r, HANDLE_FLAG_INHERIT, 0);

  wchar_t cmd[MAX_PATH + 32];
  swprintf(cmd, MAX_PATH + 32, L"\"%ls\"", exe);
  STARTUPINFOW si;
  ZeroMemory(&si, sizeof(si));
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;
  si.hStdInput = child_stdin_r;
  si.hStdOutput = child_stdout_w;
  si.hStdError = child_stdout_w;
  PROCESS_INFORMATION pi;
  ZeroMemory(&pi, sizeof(pi));
  BOOL ok = CreateProcessW(
    NULL,
    cmd,
    NULL,
    NULL,
    TRUE,
    CREATE_NO_WINDOW,
    NULL,
    NULL,
    &si,
    &pi
  );
  CloseHandle(child_stdin_r);
  CloseHandle(child_stdout_w);
  if (!ok) {
    CloseHandle(parent_stdin_w);
    CloseHandle(parent_stdout_r);
    return -2;
  }
  p->process = pi.hProcess;
  p->thread = pi.hThread;
  p->stdin_write = parent_stdin_w;
  p->stdout_read = parent_stdout_r;
  p->queue = NULL;
  p->q_head = 0;
  p->q_tail = 0;
  p->q_cap = 0;
  p->started = 1;
  p->running = 1;
  p->reader_thread = CreateThread(NULL, 0, kb_proc_reader, p, 0, NULL);
  return 0;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_agent_start(void) {
  return kb_proc_start(0);
}

MOONBIT_FFI_EXPORT int32_t kb_ui_voice_start(void) {
  return kb_proc_start(1);
}

MOONBIT_FFI_EXPORT int32_t kb_ui_proc_send(int32_t idx, moonbit_bytes_t line_b) {
  if (idx < 0 || idx > 1) return -1;
  kb_locks_init();
  KbProc *p = &g_procs[idx];
  if (!p->started || p->stdin_write == NULL) return -2;
  const char *line = line_b == NULL ? "" : (const char *)line_b;
  size_t len = strlen(line);
  char *buf = (char *)malloc(len + 2);
  if (buf == NULL) return -1;
  memcpy(buf, line, len);
  buf[len] = '\n';
  buf[len + 1] = '\0';
  EnterCriticalSection(&p->send_lock);
  DWORD written = 0;
  BOOL ok = WriteFile(p->stdin_write, buf, (DWORD)(len + 1), &written, NULL);
  LeaveCriticalSection(&p->send_lock);
  free(buf);
  return ok ? 0 : -3;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_proc_poll(int32_t idx) {
  if (idx < 0 || idx > 1) return kb_bytes_from_utf8("", 0);
  kb_locks_init();
  KbProc *p = &g_procs[idx];
  char *line = NULL;
  EnterCriticalSection(&p->queue_lock);
  if (p->queue != NULL && p->q_head < p->q_tail) {
    line = p->queue[p->q_head];
    p->queue[p->q_head] = NULL;
    p->q_head++;
    if (p->q_head == p->q_tail) {
      p->q_head = p->q_tail = 0;
    }
  }
  LeaveCriticalSection(&p->queue_lock);
  if (line == NULL) return kb_bytes_from_utf8("", 0);
  moonbit_bytes_t out = kb_bytes_from_utf8(line, strlen(line));
  free(line);
  return out;
}

MOONBIT_FFI_EXPORT int32_t kb_ui_proc_alive(int32_t idx) {
  if (idx < 0 || idx > 1) return 0;
  KbProc *p = &g_procs[idx];
  if (!p->started) return 0;
  DWORD code = 0;
  if (GetExitCodeProcess(p->process, &code) && code == STILL_ACTIVE) return 1;
  return 0;
}

MOONBIT_FFI_EXPORT void kb_ui_runtime_shutdown(void) {
  kb_locks_init();
  const char *agent_msgs[] = { "{\"type\":\"stop\"}", "{\"type\":\"shutdown\"}" };
  const char *voice_msgs[] = { "{\"cmd\":\"stop\"}", "{\"cmd\":\"shutdown\"}" };
  for (int i = 0; i < 2; i++) {
    KbProc *p = &g_procs[i];
    if (!p->started) continue;
    const char **msgs = i == 0 ? agent_msgs : voice_msgs;
    for (int m = 0; m < 2; m++) {
      if (p->stdin_write != NULL) {
        char buf[128];
        snprintf(buf, sizeof(buf), "%s\n", msgs[m]);
        DWORD written = 0;
        WriteFile(p->stdin_write, buf, (DWORD)strlen(buf), &written, NULL);
      }
    }
  }
  Sleep(120);
  for (int i = 0; i < 2; i++) {
    KbProc *p = &g_procs[i];
    if (!p->started) continue;
    if (p->process != NULL) {
      DWORD code = 0;
      if (GetExitCodeProcess(p->process, &code) && code == STILL_ACTIVE) {
        TerminateProcess(p->process, 0);
      }
      WaitForSingleObject(p->process, 500);
    }
    if (p->stdin_write != NULL) CloseHandle(p->stdin_write);
    if (p->stdout_read != NULL) CloseHandle(p->stdout_read);
    if (p->process != NULL) CloseHandle(p->process);
    if (p->thread != NULL) CloseHandle(p->thread);
    if (p->reader_thread != NULL) CloseHandle(p->reader_thread);
    p->stdin_write = NULL;
    p->stdout_read = NULL;
    p->process = NULL;
    p->thread = NULL;
    p->reader_thread = NULL;
    p->started = 0;
    p->running = 0;
  }
}

// ---- timer queue tick (same pattern as MoUI's Windows timer host) ----

typedef void (*kb_timer_trampoline_t)(void *closure);

typedef struct KbUiTimer {
  HANDLE queue_timer;
  void *closure;
  kb_timer_trampoline_t trampoline;
} KbUiTimer;

static VOID CALLBACK kb_ui_timer_proc(PVOID context, BOOLEAN fired) {
  (void)fired;
  KbUiTimer *timer = (KbUiTimer *)context;
  if (timer == NULL || timer->trampoline == NULL || timer->closure == NULL) return;
  timer->trampoline(timer->closure);
}

MOONBIT_FFI_EXPORT void *kb_ui_timer_start(
  kb_timer_trampoline_t trampoline,
  double interval_ms,
  void *closure
) {
  if (interval_ms <= 0.0) return NULL;
  KbUiTimer *timer = (KbUiTimer *)malloc(sizeof(KbUiTimer));
  if (timer == NULL) return NULL;
  timer->trampoline = trampoline;
  timer->closure = closure;
  timer->queue_timer = NULL;
  moonbit_incref(closure);
  DWORD period_ms = (DWORD)(interval_ms + 0.5);
  if (period_ms == 0) period_ms = 1;
  BOOL ok = CreateTimerQueueTimer(
    &timer->queue_timer,
    NULL,
    kb_ui_timer_proc,
    timer,
    period_ms,
    period_ms,
    WT_EXECUTEDEFAULT
  );
  if (!ok) {
    moonbit_decref(closure);
    free(timer);
    return NULL;
  }
  return (void *)timer;
}

MOONBIT_FFI_EXPORT void kb_ui_timer_cancel(void *handle) {
  if (handle == NULL) return;
  KbUiTimer *timer = (KbUiTimer *)handle;
  if (timer->queue_timer != NULL) {
    DeleteTimerQueueTimer(NULL, timer->queue_timer, INVALID_HANDLE_VALUE);
    timer->queue_timer = NULL;
  }
  if (timer->closure != NULL) {
    moonbit_decref(timer->closure);
    timer->closure = NULL;
  }
  free(timer);
}

#else

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_resolve_tool(int32_t which) {
  (void)which;
  return kb_bytes_from_utf8("", 0);
}
MOONBIT_FFI_EXPORT int32_t kb_ui_agent_start(void) { return -100; }
MOONBIT_FFI_EXPORT int32_t kb_ui_voice_start(void) { return -100; }
MOONBIT_FFI_EXPORT int32_t kb_ui_proc_send(int32_t idx, moonbit_bytes_t line_b) {
  (void)idx; (void)line_b; return -100;
}
MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_proc_poll(int32_t idx) {
  (void)idx; return kb_bytes_from_utf8("", 0);
}
MOONBIT_FFI_EXPORT int32_t kb_ui_proc_alive(int32_t idx) { (void)idx; return 0; }
MOONBIT_FFI_EXPORT void kb_ui_runtime_shutdown(void) {}
MOONBIT_FFI_EXPORT void *kb_ui_timer_start(void *trampoline, double interval_ms, void *closure) {
  (void)trampoline; (void)interval_ms; (void)closure; return NULL;
}
MOONBIT_FFI_EXPORT void kb_ui_timer_cancel(void *handle) { (void)handle; }

#endif
