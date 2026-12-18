#include <moonbit.h>
#include <stdint.h>

#if defined(_WIN32) || defined(_WIN64)
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>

#pragma comment(lib, "shell32.lib")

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

MOONBIT_FFI_EXPORT int32_t kb_agent_shell_open(moonbit_bytes_t target_b) {
  (void)target_b;
  return -100;
}

#endif
