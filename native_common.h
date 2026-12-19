#ifndef KB_NATIVE_COMMON_H
#define KB_NATIVE_COMMON_H

// Shared helpers for the small C FFI stubs in src/ and ui/app/.
// Keep this header free of FFI exports: it only holds static inline utilities.

#include <moonbit.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// Copy a UTF-8 byte buffer into a MoonBit `Bytes` value.
static inline moonbit_bytes_t kb_bytes_from_utf8(const char *data, size_t len) {
  moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)len);
  if (len > 0 && data != NULL) {
    memcpy(out, data, len);
  }
  return out;
}

#if defined(_WIN32) || defined(_WIN64)

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <wchar.h>

// Allocate a NUL-terminated UTF-16 copy of a UTF-8 string (caller frees).
static inline wchar_t *kb_widen(const char *s) {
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

// Return non-zero when `path` exists and is not a directory.
static inline int kb_file_exists_w(const wchar_t *path) {
  DWORD attr = GetFileAttributesW(path);
  return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

// Return 0 and write the directory of the running executable (no trailing slash).
static inline int kb_exe_dir_w(wchar_t *out, size_t cap) {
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

// Convert a UTF-16 string to MoonBit Bytes (empty bytes on failure).
static inline moonbit_bytes_t kb_utf8_bytes_from_wide(const wchar_t *w) {
  if (w == NULL) {
    return kb_bytes_from_utf8("", 0);
  }
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
  if (n <= 1) {
    return kb_bytes_from_utf8("", 0);
  }
  char *buf = (char *)malloc((size_t)n);
  if (buf == NULL) {
    return kb_bytes_from_utf8("", 0);
  }
  WideCharToMultiByte(CP_UTF8, 0, w, -1, buf, n, NULL, NULL);
  moonbit_bytes_t out = kb_bytes_from_utf8(buf, (size_t)(n - 1));
  free(buf);
  return out;
}

#endif

#endif
