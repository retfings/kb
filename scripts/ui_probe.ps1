# ui_probe.ps1 - manual Win32 UI automation helper for kb-ui E2E debugging.
#
# DPI-aware PowerShell + Win32 P/Invoke; finds the main window via
# FindWindowW("MBWWindowClass", null) (Get-Process MainWindowHandle may pick
# the overlay "kb Companion"), moves it to (40,40) 1120x880, and exposes:
#   focus | info | click -X -Y | chars -Text "..." | replace -Text "..."
#   | type -Text "..." | key -X <vk> | drag -X -Y -X2 -Y2 | scroll -X -Y -Delta N
#   | screenshot -Out file.png
# Screen coordinates = window-relative screenshot coordinates + (40,40).
# The repeatable benchmark lives in scripts/e2e_benchmark.py; this helper is
# for ad-hoc exploration when adding/tuning benchmark steps.
param(
  [Parameter(Mandatory = $true)] [string] $Action,
  [int] $X = 0,
  [int] $Y = 0,
  [int] $W = 0,
  [int] $H = 0,
  [int] $X2 = 0,
  [int] $Y2 = 0,
  [int] $Delta = 0,
  [string] $Text = "",
  [string] $Out = ""
)

Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class KbWin {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, int data, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int h2, bool repaint);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, uint x, uint y, uint cx, uint cy, uint flags);
  [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr h, bool altTab);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int max);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
  public static IntPtr FindMainWindow() { return FindWindowW("MBWWindowClass", null); }
  public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
[KbWin]::SetProcessDPIAware() | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Get-KbWindow {
  $p = Get-Process kb-ui -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $p) { throw "kb-ui process not found" }
  $h = [KbWin]::FindMainWindow()
  if ($h -eq [IntPtr]::Zero) { throw "kb-ui main window not found" }
  return $h
}

function Get-Rect($h) {
  $r = New-Object KbWin+RECT
  [KbWin]::GetWindowRect($h, [ref]$r) | Out-Null
  return $r
}

function Focus-Kb {
  $h = Get-KbWindow
  $fg = [KbWin]::GetForegroundWindow()
  $fgPid = 0
  $fgThread = [KbWin]::GetWindowThreadProcessId($fg, [ref]$fgPid)
  $curThread = [KbWin]::GetCurrentThreadId()
  [KbWin]::AttachThreadInput($curThread, $fgThread, $true) | Out-Null
  [KbWin]::ShowWindow($h, 9) | Out-Null
  # Fixed automation position/size + keep kb-ui above other windows so synthetic clicks land.
  [KbWin]::MoveWindow($h, 40, 40, 1120, 880, $true) | Out-Null
  [KbWin]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x43) | Out-Null
  [KbWin]::BringWindowToTop($h) | Out-Null
  [KbWin]::SetForegroundWindow($h) | Out-Null
  [KbWin]::SwitchToThisWindow($h, $false)
  [KbWin]::AttachThreadInput($curThread, $fgThread, $false) | Out-Null
  Start-Sleep -Milliseconds 250
}

function Click-At([int]$x, [int]$y) {
  Focus-Kb
  [KbWin]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 100
  [KbWin]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 50
  [KbWin]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 200
}

function Key-Combo([byte[]]$keys) {
  foreach ($k in $keys) { [KbWin]::keybd_event($k, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30 }
  [array]::Reverse($keys)
  foreach ($k in $keys) { [KbWin]::keybd_event($k, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30 }
}

function Save-Screenshot([string]$path) {
  $h = Get-KbWindow
  $r = Get-Rect $h
  $w = $r.Right - $r.Left
  $hh = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap $w, $hh
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  $ok = [KbWin]::PrintWindow($h, $hdc, 2)
  $g.ReleaseHdc($hdc)
  if (-not $ok) {
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size $w, $hh))
  }
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  return "saved $path ($w x $hh)"
}

switch ($Action) {
  "info" {
    $h = Get-KbWindow
    $r = Get-Rect $h
    $fg = [KbWin]::GetForegroundWindow()
    $sb = New-Object System.Text.StringBuilder 256
    [KbWin]::GetWindowText($fg, $sb, 256) | Out-Null
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    "screen=$($b.Width)x$($b.Height) window=$($r.Left),$($r.Top) - $($r.Right),$($r.Bottom) size=$($r.Right-$r.Left)x$($r.Bottom-$r.Top) foreground='$($sb.ToString())'"
  }
  "focus" { Focus-Kb; "focused" }
  "click" { Click-At $X $Y; "clicked $X,$Y" }
  "screenshot" { Save-Screenshot $Out }
  "type" {
    Focus-Kb
    Set-Clipboard -Value $Text
    Start-Sleep -Milliseconds 120
    Key-Combo @(0x11, 0x56)
    Start-Sleep -Milliseconds 250
    "typed"
  }
  "replace" {
    Focus-Kb
    Set-Clipboard -Value $Text
    Start-Sleep -Milliseconds 120
    Key-Combo @(0x11, 0x41)
    Start-Sleep -Milliseconds 80
    Key-Combo @(0x11, 0x56)
    Start-Sleep -Milliseconds 250
    "replaced"
  }
  "chars" {
    $h = Get-KbWindow
    foreach ($ch in $Text.ToCharArray()) {
      $code = [int]$ch
      [KbWin]::PostMessageW($h, 0x0102, [IntPtr]$code, [IntPtr]1) | Out-Null
      Start-Sleep -Milliseconds 25
    }
    Start-Sleep -Milliseconds 200
    "chars sent"
  }
  "key" {
    Focus-Kb
    [KbWin]::keybd_event([byte]$X, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40
    [KbWin]::keybd_event([byte]$X, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150
    "key $X"
  }
  "drag" {
    Focus-Kb
    [KbWin]::SetCursorPos($X, $Y) | Out-Null
    Start-Sleep -Milliseconds 100
    [KbWin]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 100
    for ($i = 1; $i -le 12; $i++) {
      $nx = [int]($X + ($X2 - $X) * $i / 12)
      $ny = [int]($Y + ($Y2 - $Y) * $i / 12)
      [KbWin]::SetCursorPos($nx, $ny) | Out-Null
      Start-Sleep -Milliseconds 25
    }
    Start-Sleep -Milliseconds 100
    [KbWin]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 300
    "dragged $X,$Y -> $X2,$Y2"
  }
  "scroll" {
    Focus-Kb
    [KbWin]::SetCursorPos($X, $Y) | Out-Null
    Start-Sleep -Milliseconds 100
    [KbWin]::mouse_event(0x0800, 0, 0, $Delta, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 250
    "scrolled $Delta at $X,$Y"
  }
  default { throw "unknown action $Action" }
}
