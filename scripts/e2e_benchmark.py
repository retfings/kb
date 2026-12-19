#!/usr/bin/env python3
"""kb offline E2E benchmark and RSI (recursive self-improvement) driver.

Runs a deterministic, no-paid-API benchmark suite and scores it out of 100:

  CLI / contract group (40 points, all platforms)
    1. cli_unit_tests        `moon test` (root module)
    2. ui_unit_tests         `moon test app --target native` (in ui/)
    3. agent_smoke           `python scripts/agent_smoke.py`
    4. realtime_smoke        `python scripts/realtime_smoke.py` (local mock WS)
    5. cli_offline_contract  kb version + `fake:demo` dry-run + instant command

  UI E2E group (60 points, Windows only - drives the real kb-ui window)
    6. ui_launch_idle              clean idle launch, responsive, overlay hidden
    7. ui_model_switch_fake        Model field -> fake:demo -> Apply model
    8. ui_greeting_roundtrip       type "你好" + Send -> transcript/say/done + overlay
    9. ui_state_use                state card Use buttons Paused/Done/Idle + overlay sync
   10. ui_run_dryrun               Clear output + Run dry-run -> exit 0 output + state=done
   11. ui_error_diagnostics        invalid vendor -> Error panel -> Copy diagnostics/Dismiss
   12. ui_close_tray_exit          WM_CLOSE hides to tray, tray menu Exit quits all helpers
   13. ui_nonidle_startup          persisted state=working starts responsive, overlay same thread

The benchmark never calls a paid model: the UI is switched to `fake:demo`
before any text is sent (the initial config handshake makes no network call)
and all CLI checks use the offline fake provider.  Existing kb-ui/kb-agent/
kb-voice processes are stopped first and `%LOCALAPPDATA%/kb/ui-settings.txt`
is backed up and restored afterwards.

Outputs (default `runs/e2e-benchmark/`, gitignored):
  <UTC stamp>/report.json   machine-readable results
  <UTC stamp>/report.md     human report + RSI next-iteration hints
  <UTC stamp>/shots/*.png   screenshot evidence for every UI step
  latest.json / latest.md   copy of the newest run
  history.jsonl             appended one line per run (score over time)

Usage:
  python scripts/e2e_benchmark.py                # full benchmark (UI on Windows)
  python scripts/e2e_benchmark.py --suite cli    # only the offline CLI group
  python scripts/e2e_benchmark.py --suite ui     # only the UI E2E group (fast RSI loop)
  python scripts/e2e_benchmark.py --ui-exe path/to/kb-ui.exe --kb-exe path/to/kb.exe
Exit code is 0 only when every executed check passes (score 100).
"""
from __future__ import annotations

import argparse
import ctypes
import datetime
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "runs" / "e2e-benchmark"
IS_WINDOWS = sys.platform == "win32"

WIN_ORIGIN = (40, 40)
WIN_SIZE = (1120, 880)

# ---------------------------------------------------------------------------
# Win32 helpers (Windows only)
# ---------------------------------------------------------------------------
if IS_WINDOWS:
    from ctypes import wintypes

    user32 = ctypes.WinDLL("user32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    WNDENUMPROC = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    class RECT(ctypes.Structure):
        _fields_ = [
            ("left", wintypes.LONG),
            ("top", wintypes.LONG),
            ("right", wintypes.LONG),
            ("bottom", wintypes.LONG),
        ]

    user32.SetProcessDPIAware.restype = wintypes.BOOL
    user32.EnumWindows.argtypes = [WNDENUMPROC, wintypes.LPARAM]
    user32.EnumWindows.restype = wintypes.BOOL
    user32.GetWindowThreadProcessId.argtypes = [
        wintypes.HWND,
        ctypes.POINTER(wintypes.DWORD),
    ]
    user32.GetWindowThreadProcessId.restype = wintypes.DWORD
    user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetClassNameW.restype = ctypes.c_int
    user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetWindowTextW.restype = ctypes.c_int
    user32.IsWindowVisible.argtypes = [wintypes.HWND]
    user32.IsWindowVisible.restype = wintypes.BOOL
    user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(RECT)]
    user32.GetWindowRect.restype = wintypes.BOOL
    user32.FindWindowW.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR]
    user32.FindWindowW.restype = wintypes.HWND
    user32.PostMessageW.argtypes = [
        wintypes.HWND,
        wintypes.UINT,
        wintypes.WPARAM,
        wintypes.LPARAM,
    ]
    user32.PostMessageW.restype = wintypes.BOOL
    user32.SendMessageTimeoutW.argtypes = [
        wintypes.HWND,
        wintypes.UINT,
        wintypes.WPARAM,
        wintypes.LPARAM,
        wintypes.UINT,
        wintypes.UINT,
        ctypes.POINTER(ctypes.c_size_t),
    ]
    user32.SendMessageTimeoutW.restype = ctypes.c_size_t
    user32.SetWindowPos.argtypes = [
        wintypes.HWND,
        wintypes.HWND,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        wintypes.UINT,
    ]
    user32.SetWindowPos.restype = wintypes.BOOL
    user32.MoveWindow.argtypes = [
        wintypes.HWND,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        wintypes.BOOL,
    ]
    user32.MoveWindow.restype = wintypes.BOOL
    user32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
    user32.ShowWindow.restype = wintypes.BOOL
    user32.SetForegroundWindow.argtypes = [wintypes.HWND]
    user32.SetForegroundWindow.restype = wintypes.BOOL
    user32.BringWindowToTop.argtypes = [wintypes.HWND]
    user32.BringWindowToTop.restype = wintypes.BOOL
    user32.SwitchToThisWindow.argtypes = [wintypes.HWND, wintypes.BOOL]
    user32.SwitchToThisWindow.restype = None
    user32.AttachThreadInput.argtypes = [
        wintypes.DWORD,
        wintypes.DWORD,
        wintypes.BOOL,
    ]
    user32.AttachThreadInput.restype = wintypes.BOOL
    user32.GetForegroundWindow.restype = wintypes.HWND
    user32.SetCursorPos.argtypes = [ctypes.c_int, ctypes.c_int]
    user32.SetCursorPos.restype = wintypes.BOOL
    user32.mouse_event.argtypes = [
        wintypes.DWORD,
        wintypes.DWORD,
        wintypes.DWORD,
        wintypes.DWORD,
        ctypes.c_size_t,
    ]
    user32.mouse_event.restype = None
    user32.keybd_event.argtypes = [
        wintypes.BYTE,
        wintypes.BYTE,
        wintypes.DWORD,
        ctypes.c_size_t,
    ]
    user32.keybd_event.restype = None
    user32.OpenClipboard.argtypes = [wintypes.HWND]
    user32.OpenClipboard.restype = wintypes.BOOL
    user32.EmptyClipboard.restype = wintypes.BOOL
    user32.SetClipboardData.argtypes = [wintypes.UINT, wintypes.HANDLE]
    user32.SetClipboardData.restype = wintypes.HANDLE
    user32.GetClipboardData.argtypes = [wintypes.UINT]
    user32.GetClipboardData.restype = wintypes.HANDLE
    user32.CloseClipboard.restype = wintypes.BOOL

    kernel32.GetCurrentThreadId.restype = wintypes.DWORD
    kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.GetExitCodeProcess.argtypes = [
        wintypes.HANDLE,
        ctypes.POINTER(wintypes.DWORD),
    ]
    kernel32.GetExitCodeProcess.restype = wintypes.BOOL
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = wintypes.BOOL
    kernel32.GlobalAlloc.argtypes = [wintypes.UINT, ctypes.c_size_t]
    kernel32.GlobalAlloc.restype = wintypes.HGLOBAL
    kernel32.GlobalLock.argtypes = [wintypes.HGLOBAL]
    kernel32.GlobalLock.restype = ctypes.c_void_p
    kernel32.GlobalUnlock.argtypes = [wintypes.HGLOBAL]
    kernel32.GlobalUnlock.restype = wintypes.BOOL

    HWND_TOPMOST = wintypes.HWND(-1 & ((1 << (ctypes.sizeof(ctypes.c_void_p) * 8)) - 1))


def _window_text(hwnd):
    buf = ctypes.create_unicode_buffer(256)
    user32.GetWindowTextW(hwnd, buf, 256)
    return buf.value


def _window_class(hwnd):
    buf = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(hwnd, buf, 256)
    return buf.value


def enum_windows():
    """Yield (hwnd, pid, tid, class, title, visible, rect) for top-level windows."""
    rows = []

    def cb(hwnd, _lparam):
        pid = wintypes.DWORD(0)
        tid = user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        rect = RECT()
        user32.GetWindowRect(hwnd, ctypes.byref(rect))
        rows.append(
            {
                "hwnd": hwnd,
                "pid": int(pid.value),
                "tid": int(tid),
                "cls": _window_class(hwnd),
                "title": _window_text(hwnd),
                "visible": bool(user32.IsWindowVisible(hwnd)),
                "rect": (rect.left, rect.top, rect.right, rect.bottom),
            }
        )
        return True

    cb_ref = WNDENUMPROC(cb)
    user32.EnumWindows(cb_ref, 0)
    return rows


def find_window_by_class(pid, cls_name):
    for row in enum_windows():
        if row["pid"] == pid and row["cls"] == cls_name:
            return row
    return None


def window_responding(hwnd, timeout_ms=900):
    if not hwnd:
        return False
    result = ctypes.c_size_t(0)
    ok = user32.SendMessageTimeoutW(
        hwnd, 0, 0, 0, 0x0002, timeout_ms, ctypes.byref(result)
    )
    return bool(ok)


def process_alive(pid):
    handle = kernel32.OpenProcess(0x1000, False, int(pid))
    if not handle:
        return False
    try:
        code = wintypes.DWORD(0)
        if not kernel32.GetExitCodeProcess(handle, ctypes.byref(code)):
            return False
        return code.value == 259  # STILL_ACTIVE
    finally:
        kernel32.CloseHandle(handle)


def tasklist_running(name):
    try:
        out = subprocess.run(
            ["tasklist", "/FO", "CSV", "/NH", "/FI", f"IMAGENAME eq {name}"],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=15,
        ).stdout
    except Exception:
        return False
    prefix = '"' + name.lower() + '"'
    for line in out.splitlines():
        if line.strip().lower().startswith(prefix):
            return True
    return False


KB_PROCESS_NAMES = ("kb-ui.exe", "kb-agent.exe", "kb-voice.exe")


def kb_processes_alive():
    alive = [n for n in KB_PROCESS_NAMES if tasklist_running(n)]
    return alive


def kill_kb_processes():
    for name in KB_PROCESS_NAMES:
        subprocess.run(
            ["taskkill", "/F", "/IM", name],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    deadline = time.time() + 4.0
    while time.time() < deadline:
        if not kb_processes_alive():
            return True
        time.sleep(0.15)
    return not kb_processes_alive()


def set_clipboard_text(text):
    data = (text + "\0").encode("utf-16-le")
    handle = kernel32.GlobalAlloc(0x0002, len(data))  # GMEM_MOVEABLE
    if not handle:
        return False
    ptr = kernel32.GlobalLock(handle)
    if not ptr:
        return False
    ctypes.memmove(ptr, data, len(data))
    kernel32.GlobalUnlock(handle)
    for _ in range(20):
        if user32.OpenClipboard(None):
            break
        time.sleep(0.05)
    else:
        return False
    try:
        user32.EmptyClipboard()
        user32.SetClipboardData(13, handle)  # CF_UNICODETEXT
    finally:
        user32.CloseClipboard()
    return True


def get_clipboard_text():
    for _ in range(20):
        if user32.OpenClipboard(None):
            break
        time.sleep(0.05)
    else:
        return None
    try:
        handle = user32.GetClipboardData(13)
        if not handle:
            return None
        ptr = kernel32.GlobalLock(handle)
        if not ptr:
            return None
        try:
            return ctypes.wstring_at(ptr)
        finally:
            kernel32.GlobalUnlock(handle)
    finally:
        user32.CloseClipboard()


# ---------------------------------------------------------------------------
# Path helpers
# ---------------------------------------------------------------------------
def local_kb_dir():
    base = os.environ.get("LOCALAPPDATA") or str(pathlib.Path.home())
    return pathlib.Path(base) / "kb"


def resolve_kb_exe(explicit=None):
    if explicit:
        p = pathlib.Path(explicit)
        return p if p.exists() else None
    installed = pathlib.Path(
        os.environ.get("LOCALAPPDATA", str(pathlib.Path.home()))
    ) / "Programs" / "kb" / "kb.exe"
    candidates = [
        installed,
        ROOT / "_build" / "native" / "release" / "build" / "cmd" / "main" / "main.exe",
        ROOT / "_build" / "native" / "debug" / "build" / "cmd" / "main" / "main.exe",
    ]
    for p in candidates:
        if p.exists():
            return p
    return None


def resolve_ui_exe(explicit=None):
    if explicit:
        p = pathlib.Path(explicit)
        return p if p.exists() else None
    installed = pathlib.Path(
        os.environ.get("LOCALAPPDATA", str(pathlib.Path.home()))
    ) / "Programs" / "kb" / "kb-ui.exe"
    candidates = [
        installed,
        ROOT / "ui" / "_build" / "native" / "release" / "build" / "windows_skia" / "windows_skia.exe",
        ROOT / "ui" / "_build" / "native" / "debug" / "build" / "windows_skia" / "windows_skia.exe",
    ]
    for p in candidates:
        if p.exists():
            return p
    return None


def ui_env_extra(ui_exe):
    """Point kb-ui at dev-build helpers when not running from an install dir."""
    extra = {}
    folder = ui_exe.parent
    agent = folder / "kb-agent.exe"
    voice = folder / "kb-voice.exe"
    if not agent.exists():
        dev_agent = ROOT / "_build" / "native" / "release" / "build" / "cmd" / "agent" / "agent.exe"
        if not dev_agent.exists():
            dev_agent = ROOT / "_build" / "native" / "debug" / "build" / "cmd" / "agent" / "agent.exe"
        if dev_agent.exists():
            extra["KB_AGENT"] = str(dev_agent)
    if not voice.exists():
        dev_voice = ROOT / "tools" / "voice" / "bin" / "kb-voice.exe"
        if dev_voice.exists():
            extra["KB_VOICE"] = str(dev_voice)
    return extra


def read_jsonl(path):
    rows = []
    if not path:
        return rows
    try:
        text = pathlib.Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return rows
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rows.append(json.loads(line))
        except Exception:
            pass
    return rows


def wait_until(predicate, timeout=5.0, interval=0.12):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            value = predicate()
        except Exception as exc:  # noqa: BLE001
            value = None
            last = str(exc)
        if value:
            return value
        time.sleep(interval)
    return None


# ---------------------------------------------------------------------------
# UI driver
# ---------------------------------------------------------------------------
class UiDriver:
    def __init__(self, ui_exe, artifacts):
        self.ui_exe = pathlib.Path(ui_exe)
        self.artifacts = pathlib.Path(artifacts)
        self.shots = self.artifacts / "shots"
        self.shots.mkdir(parents=True, exist_ok=True)
        self.kb_dir = local_kb_dir()
        self.settings_path = self.kb_dir / "ui-settings.txt"
        self.logs_dir = self.kb_dir / "logs"
        self.proc = None
        self.agent_log = None
        self.env = os.environ.copy()
        self.env.update(ui_env_extra(self.ui_exe))

    # -- lifecycle ---------------------------------------------------------
    def launch(self, timeout=12.0):
        self.logs_dir.mkdir(parents=True, exist_ok=True)
        before_logs = {p.name for p in self.logs_dir.glob("agent-*.jsonl")}
        self.proc = subprocess.Popen(
            [str(self.ui_exe)],
            cwd=str(self.ui_exe.parent),
            env=self.env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        hwnd = wait_until(self._poll_main_ready, timeout=timeout)
        if not hwnd:
            return None
        new_logs = [
            p for p in self.logs_dir.glob("agent-*.jsonl") if p.name not in before_logs
        ]
        if not new_logs:
            deadline = time.time() + 5.0
            while time.time() < deadline and not new_logs:
                new_logs = [
                    p
                    for p in self.logs_dir.glob("agent-*.jsonl")
                    if p.name not in before_logs
                ]
                if not new_logs:
                    time.sleep(0.15)
        if new_logs:
            self.agent_log = max(new_logs, key=lambda p: p.stat().st_mtime)
        return hwnd

    def _poll_main_ready(self):
        if self.proc is not None and self.proc.poll() is not None:
            return None
        hwnd = user32.FindWindowW("MBWWindowClass", None)
        if not hwnd or not user32.IsWindowVisible(hwnd):
            return None
        if not window_responding(hwnd, timeout_ms=700):
            return None
        return hwnd

    def kill_children(self):
        if self.proc is not None:
            try:
                self.proc.kill()
            except Exception:
                pass
            self.proc = None
        kill_kb_processes()
        self.agent_log = None

    def main_hwnd(self):
        return user32.FindWindowW("MBWWindowClass", None)

    def overlay_window(self):
        if self.proc is None:
            return None
        return find_window_by_class(self.proc.pid, "KbCompanionOverlayClass")

    def tray_window(self):
        if self.proc is None:
            return None
        return find_window_by_class(self.proc.pid, "KbTrayHostWindowClass")

    def pid(self):
        return self.proc.pid if self.proc else 0

    def ui_process_alive(self):
        return process_alive(self.pid()) if self.pid() else False

    # -- input -------------------------------------------------------------
    def focus(self):
        hwnd = self.main_hwnd()
        if not hwnd:
            raise RuntimeError("main window not found")
        fg = user32.GetForegroundWindow()
        fg_pid = wintypes.DWORD(0)
        fg_tid = user32.GetWindowThreadProcessId(fg, ctypes.byref(fg_pid))
        cur_tid = kernel32.GetCurrentThreadId()
        user32.AttachThreadInput(cur_tid, fg_tid, True)
        user32.ShowWindow(hwnd, 9)  # SW_RESTORE
        user32.MoveWindow(hwnd, WIN_ORIGIN[0], WIN_ORIGIN[1], WIN_SIZE[0], WIN_SIZE[1], True)
        user32.SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, 0x43)
        user32.BringWindowToTop(hwnd)
        user32.SetForegroundWindow(hwnd)
        user32.SwitchToThisWindow(hwnd, False)
        user32.AttachThreadInput(cur_tid, fg_tid, False)
        time.sleep(0.25)

    def click_screen(self, x, y, focus_first=True):
        if focus_first:
            self.focus()
        user32.SetCursorPos(int(x), int(y))
        time.sleep(0.09)
        user32.mouse_event(0x0002, 0, 0, 0, 0)
        time.sleep(0.05)
        user32.mouse_event(0x0004, 0, 0, 0, 0)
        time.sleep(0.28)

    def click_rel(self, rx, ry):
        self.click_screen(WIN_ORIGIN[0] + rx, WIN_ORIGIN[1] + ry)

    def scroll(self, delta, at=(600, 500), times=1, settle=0.25):
        self.focus()
        user32.SetCursorPos(int(at[0]), int(at[1]))
        time.sleep(0.08)
        for _ in range(times):
            user32.mouse_event(0x0800, 0, 0, int(delta) & 0xFFFFFFFF, 0)
            time.sleep(0.06)
        time.sleep(settle)

    def wheel_to_top(self):
        self.scroll(1200, times=10, settle=0.35)

    def wheel_to_bottom(self):
        self.scroll(-1200, times=10, settle=0.35)

    def key_combo(self, keys):
        for key in keys:
            user32.keybd_event(key, 0, 0, 0)
            time.sleep(0.03)
        for key in reversed(keys):
            user32.keybd_event(key, 0, 2, 0)
            time.sleep(0.03)

    def replace_text(self, text):
        self.focus()
        set_clipboard_text(text)
        time.sleep(0.12)
        self.key_combo([0x11, 0x41])  # Ctrl+A
        time.sleep(0.08)
        self.key_combo([0x11, 0x56])  # Ctrl+V
        time.sleep(0.3)

    def post_chars(self, text):
        hwnd = self.main_hwnd()
        for ch in text:
            user32.PostMessageW(hwnd, 0x0102, ord(ch), 1)  # WM_CHAR
            time.sleep(0.03)
        time.sleep(0.22)

    def post_wm_close(self):
        hwnd = self.main_hwnd()
        user32.PostMessageW(hwnd, 0x0010, 0, 0)

    def tray_menu(self, cursor=(700, 420)):
        tray = self.tray_window()
        if not tray:
            return False
        user32.SetCursorPos(cursor[0], cursor[1])
        time.sleep(0.15)
        # WM_APP+0x41 = kb tray callback; wParam = KB_TRAY_ID (1); lParam = WM_RBUTTONUP
        user32.PostMessageW(tray["hwnd"], 0x8041, 1, 0x0205)
        time.sleep(0.75)
        return True

    def tray_click_exit(self):
        # Native popup menu appears with Exit at this screen position for
        # cursor (700,420) at 100%-125% DPI (verified on 1920x1080 @125%).
        user32.SetCursorPos(755, 557)
        time.sleep(0.12)
        user32.mouse_event(0x0002, 0, 0, 0, 0)
        time.sleep(0.06)
        user32.mouse_event(0x0004, 0, 0, 0, 0)
        time.sleep(0.3)

    # -- evidence / state --------------------------------------------------
    def screenshot(self, name):
        from PIL import ImageGrab

        hwnd = self.main_hwnd()
        rect = RECT()
        if not hwnd or not user32.GetWindowRect(hwnd, ctypes.byref(rect)):
            return None
        path = self.shots / name
        try:
            img = ImageGrab.grab(
                bbox=(rect.left, rect.top, rect.right, rect.bottom)
            )
            img.save(path)
            return path
        except Exception:
            return None

    def read_settings(self):
        try:
            return self.settings_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return ""

    def wait_settings(self, needle, timeout=2.5):
        return wait_until(
            lambda: needle in self.read_settings(), timeout=timeout, interval=0.08
        )

    def log_events(self):
        return read_jsonl(self.agent_log)

    def wait_log(self, predicate, timeout=5.0, interval=0.12):
        deadline = time.time() + timeout
        while time.time() < deadline:
            events = self.log_events()
            if predicate(events):
                return events
            time.sleep(interval)
        return None


def image_diff_fraction(path_a, path_b, box):
    from PIL import Image, ImageChops

    a = Image.open(path_a).convert("RGB").crop(box)
    b = Image.open(path_b).convert("RGB").crop(box)
    diff = ImageChops.difference(a, b)
    changed = 0
    for px in diff.getdata():
        if px[0] > 24 or px[1] > 24 or px[2] > 24:
            changed += 1
    total = a.width * a.height
    return changed / float(total) if total else 0.0


# ---------------------------------------------------------------------------
# Check runner
# ---------------------------------------------------------------------------
def run_cmd(cmd, cwd=ROOT, timeout=300, env=None):
    start = time.time()
    try:
        proc = subprocess.run(
            cmd,
            cwd=str(cwd),
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
        )
        return proc.returncode, proc.stdout + "\n" + proc.stderr, time.time() - start
    except subprocess.TimeoutExpired as exc:
        out = ""
        if exc.stdout:
            out += exc.stdout if isinstance(exc.stdout, str) else exc.stdout.decode("utf-8", "replace")
        return 124, out + f"\n[timeout after {timeout}s]", time.time() - start
    except Exception as exc:  # noqa: BLE001
        return 125, f"[launch error: {exc}]", time.time() - start


TEST_TOTAL_RE = re.compile(
    r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)"
)


def parse_moon_tests(output):
    matches = TEST_TOTAL_RE.findall(output)
    if not matches:
        return None
    total, passed, failed = (int(x) for x in matches[-1])
    return total, passed, failed


class Benchmark:
    def __init__(self, args):
        self.args = args
        self.checks = []
        self.driver = None
        self.shots = []

    def record(self, cid, name, weight, group, fn, hint):
        start = time.time()
        try:
            ok, detail, evidence = fn()
        except Exception as exc:  # noqa: BLE001
            ok = False
            detail = f"exception: {exc}"
            evidence = []
        ms = int((time.time() - start) * 1000)
        item = {
            "id": cid,
            "name": name,
            "group": group,
            "weight": weight,
            "status": "pass" if ok else "fail",
            "detail": detail,
            "evidence": [str(p) for p in evidence if p],
            "hint": "" if ok else hint,
            "duration_ms": ms,
        }
        self.checks.append(item)
        mark = "PASS" if ok else "FAIL"
        print(f"[{mark}] {cid} ({weight}) {detail} [{ms} ms]")
        return ok

    # -- CLI group ---------------------------------------------------------
    def run_cli_group(self):
        kb_exe = resolve_kb_exe(self.args.kb_exe)

        def check_moon_root():
            rc, out, _ = run_cmd(["moon", "test"], cwd=ROOT, timeout=420)
            parsed = parse_moon_tests(out)
            if parsed and rc == 0 and parsed[2] == 0 and parsed[1] == parsed[0] > 0:
                return True, f"{parsed[1]}/{parsed[0]} tests passed", []
            tail = " | ".join(line.strip() for line in out.strip().splitlines()[-4:])
            return False, f"rc={rc} tail={tail[:300]}", []

        def check_moon_ui():
            rc, out, _ = run_cmd(
                ["moon", "test", "app", "--target", "native"],
                cwd=ROOT / "ui",
                timeout=420,
            )
            parsed = parse_moon_tests(out)
            if parsed and rc == 0 and parsed[2] == 0 and parsed[1] == parsed[0] > 0:
                return True, f"{parsed[1]}/{parsed[0]} tests passed", []
            tail = " | ".join(line.strip() for line in out.strip().splitlines()[-4:])
            return False, f"rc={rc} tail={tail[:300]}", []

        def count_ok_lines(out):
            return sum(1 for line in out.splitlines() if line.strip().startswith("OK:"))

        def check_agent_smoke():
            rc, out, _ = run_cmd(
                [sys.executable, str(ROOT / "scripts" / "agent_smoke.py")],
                cwd=ROOT,
                timeout=180,
            )
            ok_count = count_ok_lines(out)
            ok = rc == 0 and ok_count >= 1 and "agent smoke test passed" in out
            return ok, f"rc={rc}, {ok_count} OK markers", []

        def check_realtime_smoke():
            rc, out, _ = run_cmd(
                [sys.executable, str(ROOT / "scripts" / "realtime_smoke.py")],
                cwd=ROOT,
                timeout=240,
            )
            ok_count = count_ok_lines(out)
            ok = rc == 0 and ok_count >= 10
            return ok, f"rc={rc}, {ok_count} protocol paths OK", []

        def check_cli_contract():
            if not kb_exe:
                return False, "kb CLI executable not found", []
            env = os.environ.copy()
            rc1, out1, _ = run_cmd([str(kb_exe), "version"], env=env, timeout=30)
            if rc1 != 0 or "0.4.0" not in out1:
                return False, f"version rc={rc1} out={out1.strip()[:120]}", []
            rc2, out2, _ = run_cmd(
                [str(kb_exe), "run", "--provider", "fake:demo", "--text", "hi", "--max-turns", "1"],
                env=env,
                timeout=60,
            )
            if rc2 != 0 or "result: done" not in out2 or "provider=fake:demo" not in out2:
                return False, f"fake dry-run rc={rc2} out_tail={out2.strip()[-200:]}", []
            rc3, out3, _ = run_cmd(
                [str(kb_exe), "instant", "scroll down 2"],
                env=env,
                timeout=30,
            )
            ok3 = rc3 == 0 and ("scroll" in out3.lower())
            detail = "version=0.4.0, fake dry-run result: done, instant scroll ok"
            if not ok3:
                return False, f"instant rc={rc3} out={out3.strip()[:120]}", []
            return True, detail, []

        self.record(
            "cli_unit_tests",
            "root moon test suite",
            8,
            "cli",
            check_moon_root,
            "Run `moon test` in repo root and fix failing specs.",
        )
        self.record(
            "ui_unit_tests",
            "UI moon test app suite",
            8,
            "cli",
            check_moon_ui,
            "Run `cd ui && moon test app --target native`; check app_wbtest.mbt and native_runner.c.",
        )
        self.record(
            "agent_smoke",
            "kb-agent offline smoke",
            8,
            "cli",
            check_agent_smoke,
            "Run `python scripts/agent_smoke.py`; inspect agent protocol / event logs.",
        )
        self.record(
            "realtime_smoke",
            "realtime provider mock smoke",
            8,
            "cli",
            check_realtime_smoke,
            "Run `python scripts/realtime_smoke.py`; inspect realtime adapters and mock server.",
        )
        self.record(
            "cli_offline_contract",
            "kb CLI offline contract",
            8,
            "cli",
            check_cli_contract,
            "Check kb CLI resolution (`--kb-exe`), version string and fake:demo dry-run output.",
        )

    # -- UI group ----------------------------------------------------------
    def run_ui_group(self):
        ui_exe = resolve_ui_exe(self.args.ui_exe)
        if not IS_WINDOWS:
            for cid, name, weight in [
                ("ui_launch_idle", "UI idle launch responsiveness", 5),
                ("ui_model_switch_fake", "UI model switch to fake:demo", 8),
                ("ui_greeting_roundtrip", "UI greeting roundtrip", 8),
                ("ui_state_use", "UI state card Use buttons", 8),
                ("ui_run_dryrun", "UI legacy Run dry-run", 8),
                ("ui_error_diagnostics", "UI error panel + diagnostics", 8),
                ("ui_close_tray_exit", "UI close-to-tray + tray Exit", 8),
                ("ui_nonidle_startup", "UI persisted non-idle startup", 7),
            ]:
                self.checks.append(
                    {
                        "id": cid,
                        "name": name,
                        "group": "ui",
                        "weight": weight,
                        "status": "skip",
                        "detail": "Windows-only UI E2E (skipped on this platform)",
                        "evidence": [],
                        "hint": "",
                        "duration_ms": 0,
                    }
                )
            return

        if not ui_exe:
            self.record(
                "ui_launch_idle",
                "UI idle launch responsiveness",
                5,
                "ui",
                lambda: (False, "kb-ui.exe not found; build UI or pass --ui-exe", []),
                "Build `ui/` release or install the MSI, or pass --ui-exe.",
            )
            return

        artifacts = pathlib.Path(self.args.artifacts_dir)
        self.driver = driver = UiDriver(ui_exe, artifacts)
        kb_dir = driver.kb_dir
        kb_dir.mkdir(parents=True, exist_ok=True)
        backup_path = artifacts / "ui-settings.backup.txt"
        had_settings = driver.settings_path.exists()
        if had_settings:
            shutil.copy2(driver.settings_path, backup_path)

        # --- clean idle launch -------------------------------------------
        def setup_idle():
            driver.kill_children()
            time.sleep(0.3)
            try:
                driver.settings_path.unlink()
            except OSError:
                pass
            hwnd = driver.launch()
            if not hwnd:
                return False, [], None
            return True, [], hwnd

        state = {"hwnd": None}

        def check_launch_idle():
            ok, _, hwnd = setup_idle()
            if not ok:
                return False, "kb-ui window did not appear/respond within 12s", []
            state["hwnd"] = hwnd
            time.sleep(1.2)
            driver.focus()
            time.sleep(0.2)
            main = driver.main_hwnd()
            main_tid = next((r["tid"] for r in enum_windows() if r["hwnd"] == main), 0)
            overlay = driver.overlay_window()
            tray = driver.tray_window()
            probe_reasons = []
            if not window_responding(main):
                probe_reasons.append("main not responding")
            if overlay and overlay["visible"]:
                probe_reasons.append("overlay visible at idle")
            if tray is None:
                probe_reasons.append("tray host missing")
            elif tray["tid"] != main_tid:
                probe_reasons.append("tray host not on main thread")
            events = driver.log_events()
            types = {e.get("msg", {}).get("type") for e in events if e.get("dir") == "out"}
            if not {"ready", "config"} <= types:
                probe_reasons.append(f"agent handshake incomplete: {sorted(types)}")
            shot = driver.screenshot("01-launch-idle.png")
            if shot:
                self.shots.append(shot)
            if probe_reasons:
                return False, "; ".join(probe_reasons), [shot]
            return True, "window responsive, overlay hidden, tray+agent ready", [shot]

        self.record(
            "ui_launch_idle",
            "UI idle launch responsiveness",
            5,
            "ui",
            check_launch_idle,
            "Launch kb-ui manually; check native_agent.c / native_tray.c main-thread startup.",
        )

        # --- model switch to fake:demo ------------------------------------
        def check_model_switch():
            if not state["hwnd"]:
                return False, "skipped: UI not launched", []
            driver.click_rel(300, 530)  # Model text field
            driver.replace_text("fake:demo")
            driver.click_rel(977, 530)  # Apply model
            events = driver.wait_log(
                lambda evs: any(
                    e.get("dir") == "out"
                    and e.get("msg", {}).get("type") == "config"
                    and e.get("msg", {}).get("ok") is True
                    and e.get("msg", {}).get("provider") == "fake:demo"
                    for e in evs
                ),
                timeout=4.0,
            )
            shot = driver.screenshot("02-model-fake.png")
            if shot:
                self.shots.append(shot)
            if not events:
                seen = [
                    e.get("msg", {})
                    for e in driver.log_events()
                    if e.get("msg", {}).get("type") == "config"
                ]
                return False, f"no config ok for fake:demo; configs={seen[-2:]}", [shot]
            if not window_responding(driver.main_hwnd()):
                return False, "main window hung after Apply model", [shot]
            return True, "agent config ok provider=fake:demo", [shot]

        self.record(
            "ui_model_switch_fake",
            "UI model switch to fake:demo",
            8,
            "ui",
            check_model_switch,
            "Inspect Model field coords (300,530)/(977,530), ApplyProvider handler and kb-agent config reply.",
        )

        # --- greeting roundtrip -------------------------------------------
        def check_greeting():
            if not state["hwnd"]:
                return False, "skipped: UI not launched", []
            driver.click_rel(360, 647)  # realtime input field
            driver.post_chars("你好")
            time.sleep(0.15)
            driver.click_rel(917, 647)  # Send
            events = driver.wait_log(
                lambda evs: (
                    any(
                        e.get("dir") == "in"
                        and e.get("msg", {}).get("type") == "text"
                        and e.get("msg", {}).get("text") == "你好"
                        for e in evs
                    )
                    and any(
                        e.get("dir") == "out"
                        and e.get("msg", {}).get("type") == "transcript"
                        and e.get("msg", {}).get("final") == "你好"
                        for e in evs
                    )
                    and any(
                        e.get("dir") == "out"
                        and e.get("msg", {}).get("type") == "say"
                        and e.get("msg", {}).get("text")
                        for e in evs
                    )
                    and any(
                        e.get("dir") == "out"
                        and e.get("msg", {}).get("type") == "done"
                        for e in evs
                    )
                ),
                timeout=8.0,
            )
            time.sleep(0.5)
            reasons = []
            if not events:
                reasons.append("agent transcript/say/done not observed")
            main = driver.main_hwnd()
            overlay = driver.overlay_window()
            if not window_responding(main):
                reasons.append("main window hung after greeting")
            main_tid = next((r["tid"] for r in enum_windows() if r["hwnd"] == main), 0)
            if not overlay or not overlay["visible"]:
                reasons.append("overlay not visible in done state")
            else:
                if not window_responding(overlay["hwnd"]):
                    reasons.append("overlay window hung")
                if overlay["tid"] != main_tid:
                    reasons.append(
                        f"overlay thread {overlay['tid']} != main thread {main_tid}"
                    )
            if "state=done" not in driver.read_settings():
                reasons.append("ui-settings did not persist state=done")
            shot = driver.screenshot("03-greeting-done.png")
            if shot:
                self.shots.append(shot)
            if reasons:
                return False, "; ".join(reasons), [shot]
            return True, "transcript/say/done ok, overlay responsive on main thread", [shot]

        self.record(
            "ui_greeting_roundtrip",
            "UI greeting roundtrip (你好)",
            8,
            "ui",
            check_greeting,
            "Check realtime input/send coords (360,647)/(917,647), poll_runtime and overlay_sync thread affinity.",
        )

        # --- state card Use buttons ---------------------------------------
        def check_state_use():
            if not state["hwnd"]:
                return False, "skipped: UI not launched", []
            driver.wheel_to_top()
            driver.scroll(-3600, settle=0.35)
            shot_states = driver.screenshot("06-states.png")
            if shot_states:
                self.shots.append(shot_states)
            reasons = []
            # Paused
            driver.click_screen(715, 425)
            if not driver.wait_settings("state=paused"):
                reasons.append("Paused Use did not set state=paused")
            time.sleep(0.4)
            overlay = driver.overlay_window()
            if not overlay or not overlay["visible"] or not window_responding(overlay["hwnd"]):
                reasons.append("overlay not responsive/visible in Paused")
            shot_paused = driver.screenshot("07-paused.png")
            if shot_paused:
                self.shots.append(shot_paused)
            # Done
            driver.click_screen(995, 446)
            if not driver.wait_settings("state=done"):
                reasons.append("Done Use did not set state=done")
            time.sleep(0.3)
            # Idle
            driver.click_screen(154, 446)
            if not driver.wait_settings("state=idle"):
                reasons.append("Idle Use did not set state=idle")
            time.sleep(0.6)
            overlay = driver.overlay_window()
            if overlay and overlay["visible"]:
                reasons.append("overlay still visible after Idle")
            if not window_responding(driver.main_hwnd()):
                reasons.append("main window hung after state switching")
            shot_idle = driver.screenshot("08-idle.png")
            if shot_idle:
                self.shots.append(shot_idle)
            if reasons:
                return False, "; ".join(reasons), [shot_states, shot_paused, shot_idle]
            return True, "Paused->Done->Idle persisted, overlay shown/hidden cleanly", [
                shot_states,
                shot_paused,
                shot_idle,
            ]

        self.record(
            "ui_state_use",
            "UI state card Use buttons",
            8,
            "ui",
            check_state_use,
            "Check state card scroll offset (top -3600) and Use button coords (715,425)/(995,446)/(154,446).",
        )

        # --- legacy Run dry-run -------------------------------------------
        def check_run_dryrun():
            if not state["hwnd"]:
                return False, "skipped: UI not launched", []
            driver.wheel_to_bottom()
            driver.click_rel(905, 160)  # Clear output
            time.sleep(0.4)
            before = driver.screenshot("04-output-cleared.png")
            if before:
                self.shots.append(before)
            driver.click_rel(1020, 160)  # Run dry-run
            set_ok = driver.wait_settings("state=done", timeout=6.0)
            time.sleep(1.2)
            after = driver.screenshot("05-output-dryrun.png")
            if after:
                self.shots.append(after)
            reasons = []
            if not set_ok:
                reasons.append("Run dry-run did not persist state=done")
            if not window_responding(driver.main_hwnd()):
                reasons.append("main window hung after Run dry-run")
            diff_frac = 0.0
            if before and after:
                try:
                    diff_frac = image_diff_fraction(before, after, (20, 240, 1080, 800))
                except Exception as exc:  # noqa: BLE001
                    reasons.append(f"screenshot diff failed: {exc}")
                if diff_frac < 0.004:
                    reasons.append(f"output region barely changed ({diff_frac:.4f})")
            else:
                reasons.append("missing before/after screenshot")
            if reasons:
                return False, "; ".join(reasons), [before, after]
            return (
                True,
                f"state=done + output region changed {diff_frac * 100:.1f}% (exit 0 render)",
                [before, after],
            )

        self.record(
            "ui_run_dryrun",
            "UI legacy Run dry-run",
            8,
            "ui",
            check_run_dryrun,
            "Check bottom scroll, Clear/Run button coords (905,160)/(1020,160), and run_task provider/exit handling.",
        )

        # --- error diagnostics --------------------------------------------
        def check_error_diagnostics():
            if not state["hwnd"]:
                return False, "skipped: UI not launched", []
            driver.wheel_to_top()
            driver.click_rel(300, 530)
            driver.replace_text("bogus:model")
            driver.click_rel(977, 530)
            events = driver.wait_log(
                lambda evs: any(
                    e.get("dir") == "out"
                    and e.get("msg", {}).get("type") == "config"
                    and e.get("msg", {}).get("ok") is False
                    and "unknown provider" in str(e.get("msg", {}).get("error", ""))
                    for e in evs
                ),
                timeout=4.0,
            )
            shot_top = driver.screenshot("09-error-top.png")
            if shot_top:
                self.shots.append(shot_top)
            driver.scroll(-500, settle=0.3)
            driver.scroll(-200, settle=0.3)
            shot_panel = driver.screenshot("10-error-panel.png")
            if shot_panel:
                self.shots.append(shot_panel)
            reasons = []
            if not events:
                reasons.append("agent config error for bogus:model not observed")
            # Copy diagnostics
            set_clipboard_text("__kb_benchmark_clear__")
            driver.click_screen(185, 819)

            def clipboard_ready():
                text = get_clipboard_text() or ""
                return text if "provider_input=bogus:model" in text else None

            clip = wait_until(clipboard_ready, timeout=2.0, interval=0.15)
            if not clip:
                clip_text = get_clipboard_text() or ""
                reasons.append(f"clipboard diagnostics missing (got {len(clip_text)} chars)")
            else:
                if "kb-ui v0.4.0" not in clip:
                    reasons.append("diagnostics missing version header")
                if "unknown provider" not in clip:
                    reasons.append("diagnostics missing agent_error text")
            # Dismiss
            driver.click_screen(341, 819)
            time.sleep(0.5)
            shot_after = driver.screenshot("11-dismissed.png")
            if shot_after:
                self.shots.append(shot_after)
            if not window_responding(driver.main_hwnd()):
                reasons.append("main window hung after Dismiss")
            if reasons:
                return False, "; ".join(reasons), [shot_top, shot_panel, shot_after]
            return True, "Error panel shown, diagnostics copied, Dismiss ok", [
                shot_top,
                shot_panel,
                shot_after,
            ]

        self.record(
            "ui_error_diagnostics",
            "UI error panel + diagnostics",
            8,
            "ui",
            check_error_diagnostics,
            "Check error panel scroll (-500,-200), Copy diagnostics (185,819)/Dismiss (341,819), clipboard FFI.",
        )

        # --- close to tray + tray Exit ------------------------------------
        def check_close_tray_exit():
            if not state["hwnd"]:
                return False, "skipped: UI not launched", []
            reasons = []
            driver.post_wm_close()
            hidden = wait_until(
                lambda: not user32.IsWindowVisible(driver.main_hwnd()),
                timeout=2.5,
                interval=0.1,
            )
            if not hidden:
                reasons.append("main window still visible after WM_CLOSE")
            if not driver.ui_process_alive():
                reasons.append("kb-ui exited on WM_CLOSE instead of hiding to tray")
            if hidden and driver.ui_process_alive():
                # Tray menu -> Exit (retry once if the popup click missed)
                exited = False
                for _ in range(2):
                    if not driver.tray_menu():
                        break
                    driver.tray_click_exit()
                    exited = bool(
                        wait_until(
                            lambda: not driver.ui_process_alive()
                            and not kb_processes_alive(),
                            timeout=3.0,
                            interval=0.15,
                        )
                    )
                    if exited:
                        break
                if not exited:
                    alive = kb_processes_alive()
                    reasons.append(f"processes still alive after tray Exit: {alive}")
            if reasons:
                return False, "; ".join(reasons), []
            return True, "WM_CLOSE hid to tray; tray Exit stopped kb-ui/agent/voice", []

        self.record(
            "ui_close_tray_exit",
            "UI close-to-tray + tray Exit",
            8,
            "ui",
            check_close_tray_exit,
            "Check native_tray.c WM_CLOSE handling, pending_exit bit 16 and kb_tray_proc2 menu command.",
        )

        # --- persisted non-idle startup -----------------------------------
        def check_nonidle_startup():
            driver.kill_children()
            time.sleep(0.3)
            driver.settings_path.write_bytes(b"state=working\ntray=state\n")
            hwnd = driver.launch(timeout=10.0)
            if not hwnd:
                return False, "window did not appear/respond with persisted state=working", []
            time.sleep(1.5)
            main = driver.main_hwnd()
            main_tid = next((r["tid"] for r in enum_windows() if r["hwnd"] == main), 0)

            def visible_overlay():
                w = driver.overlay_window()
                return w if w and w["visible"] else None

            overlay = wait_until(visible_overlay, timeout=3.0, interval=0.1)
            reasons = []
            if not window_responding(main):
                reasons.append("main window hung")
            if not overlay:
                reasons.append("overlay not visible for persisted working state")
            else:
                if overlay["tid"] != main_tid:
                    reasons.append(
                        f"overlay thread {overlay['tid']} != main {main_tid}"
                    )
                if not window_responding(overlay["hwnd"]):
                    reasons.append("overlay window hung")
            tray = driver.tray_window()
            if tray and tray["tid"] != main_tid:
                reasons.append(f"tray host thread {tray['tid']} != main {main_tid}")
            driver.focus()
            time.sleep(0.2)
            shot = driver.screenshot("12-nonidle-startup.png")
            if shot:
                self.shots.append(shot)
            settings_now = driver.read_settings().replace("\n", ",")
            if "state=working" not in settings_now:
                reasons.append(f"settings drifted to [{settings_now}]")
            # Cleanup: tray exit (best effort, then taskkill in finally)
            if driver.ui_process_alive():
                for _ in range(2):
                    if driver.tray_menu():
                        driver.tray_click_exit()
                        if wait_until(
                            lambda: not kb_processes_alive(), timeout=2.5, interval=0.15
                        ):
                            break
            if reasons:
                return False, "; ".join(reasons), [shot]
            return True, "state=working startup responsive; overlay on main thread", [shot]

        # Overlay cleanup must run even if a previous check threw.
        try:
            self.record(
                "ui_nonidle_startup",
                "UI persisted non-idle startup",
                7,
                "ui",
                check_nonidle_startup,
                "Persisted non-idle state used to create overlay from a timer-queue thread; "
                "verify kb_tray_poll_timer_start (main-thread SetTimer) in native_tray.c.",
            )
        finally:
            try:
                driver.kill_children()
            except Exception:
                pass
            try:
                if had_settings and backup_path.exists():
                    shutil.copy2(backup_path, driver.settings_path)
                elif not had_settings and driver.settings_path.exists():
                    driver.settings_path.unlink()
            except OSError:
                pass
            if backup_path.exists():
                try:
                    backup_path.unlink()
                except OSError:
                    pass

    # -- reporting ---------------------------------------------------------
    def summarize(self):
        executed = [c for c in self.checks if c["status"] != "skip"]
        passed = [c for c in executed if c["status"] == "pass"]
        possible = sum(c["weight"] for c in executed)
        earned = sum(c["weight"] for c in passed)
        score = round(100.0 * earned / possible, 1) if possible else 0.0
        failed = [c for c in executed if c["status"] == "fail"]
        return {
            "score": score,
            "earned": earned,
            "possible": possible,
            "passed": len(passed),
            "executed": len(executed),
            "failed": len(failed),
            "failed_ids": [c["id"] for c in failed],
        }

    def write_reports(self, args, elapsed_ms):
        out_root = pathlib.Path(args.out)
        out_root.mkdir(parents=True, exist_ok=True)
        stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%SZ")
        run_dir = out_root / stamp
        suffix = 1
        while run_dir.exists():
            suffix += 1
            run_dir = out_root / f"{stamp}-{suffix}"
        run_dir.mkdir(parents=True)

        # move artifacts into run_dir
        artifact_src = pathlib.Path(args.artifacts_dir)
        if artifact_src.exists() and artifact_src != run_dir:
            shots_src = artifact_src / "shots"
            if shots_src.exists():
                shutil.move(str(shots_src), str(run_dir / "shots"))
            else:
                artifact_src.rename(run_dir / "shots")
            for leftover in list(artifact_src.glob("*")) if artifact_src.exists() else []:
                try:
                    if leftover.is_file():
                        shutil.move(str(leftover), str(run_dir / leftover.name))
                    elif leftover.is_dir():
                        shutil.move(str(leftover), str(run_dir / leftover.name))
                except Exception:
                    pass
            try:
                artifact_src.rmdir()
            except OSError:
                pass

        # rewrite evidence paths to the final run dir
        run_dir_resolved = run_dir.resolve()

        def remap_evidence(ev):
            p = pathlib.Path(ev)
            try:
                return run_dir_resolved / p.relative_to(artifact_src)
            except ValueError:
                return p

        for c in self.checks:
            c["evidence"] = [str(remap_evidence(ev)) for ev in c["evidence"]]
        self.shots = [remap_evidence(s) for s in self.shots if s]

        summary = self.summarize()

        def git(*a):
            try:
                r = subprocess.run(
                    ["git", *a], cwd=str(ROOT), capture_output=True, text=True, timeout=20
                )
                return r.stdout.strip()
            except Exception:
                return ""

        meta = {
            "timestamp_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "platform": sys.platform,
            "suite": args.suite,
            "commit": git("rev-parse", "--short", "HEAD"),
            "dirty": bool(git("status", "--porcelain")),
            "ui_exe": str(resolve_ui_exe(args.ui_exe)) if IS_WINDOWS else None,
            "kb_exe": str(resolve_kb_exe(args.kb_exe)),
            "elapsed_ms": elapsed_ms,
        }
        report = {**meta, **summary, "checks": self.checks}
        (run_dir / "report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
        )

        # Markdown report
        lines = []
        lines.append("# kb offline E2E/RSI benchmark report")
        lines.append("")
        lines.append(f"- time (UTC): {meta['timestamp_utc']}")
        lines.append(f"- commit: `{meta['commit']}`" + (" (dirty)" if meta["dirty"] else ""))
        lines.append(f"- suite: `{meta['suite']}` | platform: `{meta['platform']}`")
        lines.append(f"- kb exe: `{meta['kb_exe']}`")
        if meta["ui_exe"]:
            lines.append(f"- ui exe: `{meta['ui_exe']}`")
        lines.append(
            f"- **score: {summary['score']} / 100** "
            f"({summary['passed']}/{summary['executed']} checks, "
            f"{summary['earned']}/{summary['possible']} points, {elapsed_ms} ms)"
        )
        lines.append("")
        lines.append("| result | check | group | weight | detail |")
        lines.append("|---|---|---|---|---|")
        for c in self.checks:
            detail = c["detail"].replace("|", "/").replace("\n", " ")[:220]
            lines.append(
                f"| {c['status'].upper()} | `{c['id']}` {c['name']} | {c['group']} | "
                f"{c['weight']} | {detail} |"
            )
        lines.append("")
        failed = [c for c in self.checks if c["status"] == "fail"]
        lines.append("## RSI: next iteration")
        if failed:
            for c in failed:
                lines.append(f"- `{c['id']}`: {c['hint'] or 'inspect failure detail and evidence'}")
                for ev in c["evidence"]:
                    try:
                        rel_ev = pathlib.Path(ev).relative_to(run_dir_resolved)
                    except ValueError:
                        rel_ev = ev
                    lines.append(f"  - evidence: `{rel_ev}`")
            lines.append("")
            lines.append("Loop: reproduce with `--suite ui` -> fix root cause -> add a regression "
                         "test -> re-run full `python scripts/e2e_benchmark.py` -> compare "
                         "`history.jsonl` until the score returns to 100.")
        else:
            lines.append("- No failed checks. Keep the score at 100 while iterating on new "
                         "product changes; add new checks when new UI flows are introduced.")
        lines.append("")
        lines.append("## Evidence")
        if self.shots:
            for shot in self.shots:
                try:
                    rel_shot = pathlib.Path(shot).relative_to(run_dir_resolved)
                except ValueError:
                    rel_shot = shot
                lines.append(f"- `{rel_shot}`")
        else:
            lines.append("- (no UI screenshots in this suite)")
        lines.append("")
        md = "\n".join(lines) + "\n"
        (run_dir / "report.md").write_text(md, encoding="utf-8")
        (out_root / "latest.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        (out_root / "latest.md").write_text(md, encoding="utf-8")
        if not args.no_history:
            hist = {
                "timestamp_utc": meta["timestamp_utc"],
                "commit": meta["commit"],
                "dirty": meta["dirty"],
                "suite": args.suite,
                "score": summary["score"],
                "passed": summary["passed"],
                "executed": summary["executed"],
                "failed_ids": summary["failed_ids"],
                "elapsed_ms": elapsed_ms,
                "run_dir": str(run_dir),
            }
            with open(out_root / "history.jsonl", "a", encoding="utf-8") as fh:
                fh.write(json.dumps(hist, ensure_ascii=False) + "\n")
        return run_dir, report


def parse_args(argv=None):
    ap = argparse.ArgumentParser(description="kb offline E2E benchmark / RSI driver")
    ap.add_argument("--suite", choices=("all", "cli", "ui"), default="all")
    ap.add_argument("--out", default=str(DEFAULT_OUT), help="report output root")
    ap.add_argument("--ui-exe", default=None, help="path to kb-ui.exe")
    ap.add_argument("--kb-exe", default=None, help="path to kb.exe")
    ap.add_argument("--no-history", action="store_true", help="do not append history.jsonl")
    return ap.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    if IS_WINDOWS:
        user32.SetProcessDPIAware()
    start = time.time()
    args.out = pathlib.Path(args.out)
    args.out = args.out if args.out.is_absolute() else ROOT / args.out
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S")
    args.artifacts_dir = str(args.out / f".work-{stamp}-{os.getpid()}")
    bench = Benchmark(args)
    try:
        if args.suite in ("all", "cli"):
            bench.run_cli_group()
        if args.suite in ("all", "ui"):
            bench.run_ui_group()
    finally:
        if bench.driver is not None:
            try:
                bench.driver.kill_children()
            except Exception:
                pass
        # cleanup leftover work dir if UI group never moved it
        work = pathlib.Path(args.artifacts_dir)
        if work.exists() and args.suite == "cli":
            shutil.rmtree(work, ignore_errors=True)
    elapsed_ms = int((time.time() - start) * 1000)
    run_dir, report = bench.write_reports(args, elapsed_ms)
    print("")
    print(
        f"score: {report['score']} / 100 "
        f"({report['passed']}/{report['executed']} checks, {elapsed_ms} ms)"
    )
    print(f"report: {run_dir / 'report.md'}")
    if report["failed_ids"]:
        print("failed: " + ", ".join(report["failed_ids"]))
    return 0 if not report["failed_ids"] else 1


if __name__ == "__main__":
    sys.exit(main())
