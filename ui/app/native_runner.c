#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static int32_t kb_ui_last_exit = 0;

MOONBIT_FFI_EXPORT int32_t kb_ui_last_exit_code(void) {
  return kb_ui_last_exit;
}

static moonbit_bytes_t bytes_from_utf8(const char *data, size_t len) {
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

static moonbit_bytes_t kb_error_w(const wchar_t *wmsg, int32_t code) {
  kb_ui_last_exit = code;
  char buf[1024];
  int n = WideCharToMultiByte(CP_UTF8, 0, wmsg, -1, buf, sizeof(buf), NULL, NULL);
  if (n <= 0) {
    return bytes_from_utf8("kb_ui error\n", 12);
  }
  return bytes_from_utf8(buf, (size_t)(n - 1));
}

static int kb_file_exists_w(const wchar_t *path) {
  DWORD attr = GetFileAttributesW(path);
  return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_resolve_cli(void) {
  const char *env = getenv("KB_CLI");
  if (env != NULL && env[0] != '\0') {
    wchar_t *w = kb_widen(env);
    if (w != NULL) {
      int ok = kb_file_exists_w(w);
      free(w);
      if (ok) {
        return bytes_from_utf8(env, strlen(env));
      }
    }
  }
  /* Installed layout: kb.exe sits next to kb-ui.exe. */
  {
    wchar_t exe_path[MAX_PATH + 4];
    DWORD n = GetModuleFileNameW(NULL, exe_path, MAX_PATH + 1);
    if (n > 0 && n < MAX_PATH + 1) {
      wchar_t *slash = wcsrchr(exe_path, L'\\');
      if (slash != NULL) {
        wchar_t sibling[MAX_PATH + 16];
        size_t dir_len = (size_t)(slash - exe_path + 1);
        if (dir_len + 7 < MAX_PATH + 16) {
          wmemcpy(sibling, exe_path, dir_len);
          wcscpy(sibling + dir_len, L"kb.exe");
          if (kb_file_exists_w(sibling)) {
            int k = WideCharToMultiByte(CP_UTF8, 0, sibling, -1, NULL, 0, NULL, NULL);
            if (k > 0) {
              char buf[1024];
              if (k <= (int)sizeof(buf)) {
                WideCharToMultiByte(CP_UTF8, 0, sibling, -1, buf, sizeof(buf), NULL, NULL);
                return bytes_from_utf8(buf, (size_t)(k - 1));
              }
            }
          }
        }
      }
    }
  }
  const wchar_t *candidates[] = {
    L"..\\_build\\native\\release\\build\\cmd\\main\\main.exe",
    L"..\\_build\\native\\debug\\build\\cmd\\main\\main.exe",
    L"_build\\native\\release\\build\\cmd\\main\\main.exe",
    L"_build\\native\\debug\\build\\cmd\\main\\main.exe",
    L"kb.exe",
    NULL,
  };
  for (int i = 0; candidates[i] != NULL; i++) {
    if (kb_file_exists_w(candidates[i])) {
      int n = WideCharToMultiByte(CP_UTF8, 0, candidates[i], -1, NULL, 0, NULL, NULL);
      if (n > 0) {
        char buf[1024];
        if (n <= (int)sizeof(buf)) {
          WideCharToMultiByte(CP_UTF8, 0, candidates[i], -1, buf, sizeof(buf), NULL, NULL);
          return bytes_from_utf8(buf, (size_t)(n - 1));
        }
      }
    }
  }
  return bytes_from_utf8("", 0);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_run(
  moonbit_bytes_t kb_path_b,
  moonbit_bytes_t task_b,
  moonbit_bytes_t provider_b,
  moonbit_bytes_t extra_b,
  int32_t max_turns
) {
  const char *kb_path = (const char *)kb_path_b;
  const char *task = (const char *)task_b;
  const char *provider = (const char *)provider_b;
  const char *extra = (const char *)extra_b;
  if (kb_path == NULL || kb_path[0] == '\0') {
    return kb_error_w(L"kb CLI path is empty. Set KB_CLI or edit the CLI path field.", -1);
  }
  if (task == NULL) {
    task = "";
  }
  if (provider == NULL) {
    provider = "fake:demo";
  }
  if (extra == NULL) {
    extra = "";
  }
  wchar_t tmpdir[MAX_PATH + 2];
  DWORD tn = GetTempPathW(MAX_PATH + 1, tmpdir);
  if (tn == 0) {
    return kb_error_w(L"cannot get temp directory", -1);
  }
  wchar_t task_file[MAX_PATH + 96];
  swprintf(
    task_file,
    MAX_PATH + 96,
    L"%skb_ui_task_%lu_%llu.txt",
    tmpdir,
    (unsigned long)GetCurrentProcessId(),
    (unsigned long long)GetTickCount64()
  );
  FILE *f = _wfopen(task_file, L"wb");
  if (f == NULL) {
    return kb_error_w(L"cannot create temporary task file", -1);
  }
  size_t task_len = strlen(task);
  if (task_len > 0) {
    fwrite(task, 1, task_len, f);
  }
  fclose(f);

  wchar_t *wexe = kb_widen(kb_path);
  wchar_t *wprov = kb_widen(provider);
  wchar_t *wextra = kb_widen(extra);
  if (wexe == NULL || wprov == NULL || wextra == NULL) {
    free(wexe);
    free(wprov);
    free(wextra);
    DeleteFileW(task_file);
    return kb_error_w(L"invalid argument encoding", -1);
  }
  size_t cmd_cap = 16384;
  wchar_t *cmd = (wchar_t *)malloc(cmd_cap * sizeof(wchar_t));
  if (cmd == NULL) {
    free(wexe);
    free(wprov);
    free(wextra);
    DeleteFileW(task_file);
    return kb_error_w(L"out of memory", -1);
  }
  swprintf(
    cmd,
    cmd_cap,
    L"\"%ls\" run --provider \"%ls\" --text-file \"%ls\" --max-turns %d --quiet %ls",
    wexe,
    wprov,
    task_file,
    (int)max_turns,
    wextra
  );

  SECURITY_ATTRIBUTES sa;
  ZeroMemory(&sa, sizeof(sa));
  sa.nLength = sizeof(sa);
  sa.bInheritHandle = TRUE;
  HANDLE rd = NULL;
  HANDLE wr = NULL;
  if (!CreatePipe(&rd, &wr, &sa, 0)) {
    free(wexe);
    free(wprov);
    free(wextra);
    free(cmd);
    DeleteFileW(task_file);
    return kb_error_w(L"CreatePipe failed", -1);
  }
  SetHandleInformation(rd, HANDLE_FLAG_INHERIT, 0);
  STARTUPINFOW si;
  ZeroMemory(&si, sizeof(si));
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESTDHANDLES;
  si.hStdOutput = wr;
  si.hStdError = wr;
  si.hStdInput = NULL;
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
  CloseHandle(wr);
  free(wexe);
  free(wprov);
  free(wextra);
  free(cmd);
  if (!ok) {
    DWORD err = GetLastError();
    CloseHandle(rd);
    DeleteFileW(task_file);
    wchar_t msg[512];
    swprintf(
      msg,
      512,
      L"cannot start kb CLI: Windows error %lu. Build kb first or set KB_CLI / the CLI path field.",
      (unsigned long)err
    );
    return kb_error_w(msg, -1);
  }
  char *buf = NULL;
  size_t len = 0;
  size_t cap = 0;
  char chunk[8192];
  DWORD got = 0;
  for (;;) {
    BOOL r = ReadFile(rd, chunk, sizeof(chunk), &got, NULL);
    if (!r || got == 0) {
      break;
    }
    if (len + got + 1 > cap) {
      size_t ncap = cap == 0 ? 8192 : cap * 2;
      while (ncap < len + got + 1) {
        ncap *= 2;
      }
      char *nb = (char *)realloc(buf, ncap);
      if (nb == NULL) {
        break;
      }
      buf = nb;
      cap = ncap;
    }
    memcpy(buf + len, chunk, got);
    len += got;
  }
  CloseHandle(rd);
  WaitForSingleObject(pi.hProcess, INFINITE);
  DWORD code = 0;
  GetExitCodeProcess(pi.hProcess, &code);
  CloseHandle(pi.hProcess);
  CloseHandle(pi.hThread);
  DeleteFileW(task_file);
  kb_ui_last_exit = (int32_t)code;
  moonbit_bytes_t out = bytes_from_utf8(buf == NULL ? "" : buf, len);
  free(buf);
  return out;
}

#else

#include <sys/wait.h>
#include <unistd.h>
#include <time.h>

static int kb_file_exists(const char *path) {
  return access(path, F_OK) == 0;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_resolve_cli(void) {
  const char *env = getenv("KB_CLI");
  if (env != NULL && env[0] != '\0' && kb_file_exists(env)) {
    return bytes_from_utf8(env, strlen(env));
  }
  /* Installed layout: kb sits next to the UI executable. */
  {
    char exe_path[1024];
    long n = -1;
#if defined(__APPLE__)
    extern int _NSGetExecutablePath(char *buf, unsigned int *bufsize);
    unsigned int cap = sizeof(exe_path);
    if (_NSGetExecutablePath(exe_path, &cap) == 0) {
      n = (long)strlen(exe_path);
    }
#else
    n = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
#endif
    if (n > 0 && n < (long)sizeof(exe_path)) {
      exe_path[n] = '\0';
      char *slash = strrchr(exe_path, '/');
      if (slash != NULL) {
        *slash = '\0';
        char sibling[1200];
        snprintf(sibling, sizeof(sibling), "%s/kb", exe_path);
        if (kb_file_exists(sibling)) {
          return bytes_from_utf8(sibling, strlen(sibling));
        }
      }
    }
  }
  const char *candidates[] = {
    "../_build/native/release/build/cmd/main/main",
    "../_build/native/debug/build/cmd/main/main",
    "_build/native/release/build/cmd/main/main",
    "_build/native/debug/build/cmd/main/main",
    "kb",
    NULL,
  };
  for (int i = 0; candidates[i] != NULL; i++) {
    if (kb_file_exists(candidates[i])) {
      return bytes_from_utf8(candidates[i], strlen(candidates[i]));
    }
  }
  return bytes_from_utf8("", 0);
}

static void shell_quote(const char *in, char *out, size_t cap) {
  size_t o = 0;
  if (cap < 3) {
    return;
  }
  out[o++] = '\'';
  for (size_t i = 0; in[i] != '\0' && o + 5 < cap; i++) {
    if (in[i] == '\'') {
      out[o++] = '\'';
      out[o++] = '\\';
      out[o++] = '\'';
      out[o++] = '\'';
    } else {
      out[o++] = in[i];
    }
  }
  out[o++] = '\'';
  out[o] = '\0';
}

MOONBIT_FFI_EXPORT moonbit_bytes_t kb_ui_run(
  moonbit_bytes_t kb_path_b,
  moonbit_bytes_t task_b,
  moonbit_bytes_t provider_b,
  moonbit_bytes_t extra_b,
  int32_t max_turns
) {
  const char *kb_path = (const char *)kb_path_b;
  const char *task = (const char *)task_b;
  const char *provider = (const char *)provider_b;
  const char *extra = (const char *)extra_b;
  if (kb_path == NULL || kb_path[0] == '\0') {
    kb_ui_last_exit = -1;
    const char *msg = "kb CLI path is empty. Set KB_CLI or edit the CLI path field.";
    return bytes_from_utf8(msg, strlen(msg));
  }
  if (task == NULL) task = "";
  if (provider == NULL) provider = "fake:demo";
  if (extra == NULL) extra = "";
  char task_file[256];
  snprintf(
    task_file,
    sizeof(task_file),
    "/tmp/kb_ui_task_%ld_%llu.txt",
    (long)getpid(),
    (unsigned long long)time(NULL)
  );
  FILE *f = fopen(task_file, "wb");
  if (f == NULL) {
    kb_ui_last_exit = -1;
    const char *msg = "cannot create temporary task file";
    return bytes_from_utf8(msg, strlen(msg));
  }
  fwrite(task, 1, strlen(task), f);
  fclose(f);
  char qexe[1024], qprov[256], qtask[512], qextra[512];
  shell_quote(kb_path, qexe, sizeof(qexe));
  shell_quote(provider, qprov, sizeof(qprov));
  shell_quote(task_file, qtask, sizeof(qtask));
  shell_quote(extra, qextra, sizeof(qextra));
  char cmd[4096];
  snprintf(
    cmd,
    sizeof(cmd),
    "%s run --provider %s --text-file %s --max-turns %d --quiet %s 2>&1",
    qexe,
    qprov,
    qtask,
    (int)max_turns,
    qextra
  );
  FILE *pipe = popen(cmd, "r");
  if (pipe == NULL) {
    unlink(task_file);
    kb_ui_last_exit = -1;
    const char *msg = "cannot start kb CLI. Build it first or set KB_CLI.";
    return bytes_from_utf8(msg, strlen(msg));
  }
  char *buf = NULL;
  size_t len = 0;
  size_t cap = 0;
  char chunk[8192];
  size_t got;
  while ((got = fread(chunk, 1, sizeof(chunk), pipe)) > 0) {
    if (len + got + 1 > cap) {
      size_t ncap = cap == 0 ? 8192 : cap * 2;
      while (ncap < len + got + 1) ncap *= 2;
      char *nb = (char *)realloc(buf, ncap);
      if (nb == NULL) break;
      buf = nb;
      cap = ncap;
    }
    memcpy(buf + len, chunk, got);
    len += got;
  }
  int status = pclose(pipe);
  unlink(task_file);
  if (WIFEXITED(status)) {
    kb_ui_last_exit = WEXITSTATUS(status);
  } else {
    kb_ui_last_exit = -1;
  }
  moonbit_bytes_t out = bytes_from_utf8(buf == NULL ? "" : buf, len);
  free(buf);
  return out;
}

#endif
