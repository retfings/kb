///|
/// Live input backend. No MoonBit community package was found that injects
/// global mouse/keyboard input on Windows, so this is our own minimal C FFI
/// (native_live.c) using user32 SetCursorPos/SendInput/GetAsyncKeyState.
/// On non-Windows targets the stubs return an error (live input is refused).
#borrow(wide)
extern "C" fn kb_live_text_ffi(wide : Bytes) -> Int32 = "kb_live_text"

///|
extern "C" fn kb_live_mouse_move_ffi(
  x : Int32,
  y : Int32,
  frame_w : Int32,
  frame_h : Int32,
) -> Int32 = "kb_live_mouse_move"

///|
extern "C" fn kb_live_mouse_button_ffi(button : Int32, down : Int32) -> Int32 = "kb_live_mouse_button"

///|
extern "C" fn kb_live_scroll_ffi(dx_lines : Int32, dy_lines : Int32) -> Int32 = "kb_live_scroll"

///|
extern "C" fn kb_live_key_ffi(
  vk : Int32,
  extended : Int32,
  down : Int32,
) -> Int32 = "kb_live_key"

///|
extern "C" fn kb_live_double_escape_ffi() -> Int32 = "kb_live_double_escape"

///|
extern "C" fn kb_live_screen_width_ffi() -> Int32 = "kb_live_screen_width"

///|
extern "C" fn kb_live_screen_height_ffi() -> Int32 = "kb_live_screen_height"

///|
pub enum LiveOutcome {
  LiveOk
  LiveKilled
  LiveError(String)
}

///|
/// Virtual screen size (Win32 SM_CXVIRTUALSCREEN/SM_CYVIRTUALSCREEN), or (0, 0).
pub fn live_screen_size() -> (Int32, Int32) {
  (kb_live_screen_width_ffi(), kb_live_screen_height_ffi())
}

///|
/// Best-effort Esc-twice kill switch: returns true when Esc was pressed twice
/// within one second (Windows GetAsyncKeyState edge detection).
pub fn live_double_escape() -> Bool {
  kb_live_double_escape_ffi() != 0
}

///|
/// Map a canonical key name from keys.mbt to (Windows virtual-key code,
/// extended-key flag). Unknown keys return (0, false).
pub fn windows_vk(key : String) -> (Int32, Bool) {
  let k = key.to_lower()
  let cs = k.to_array()
  if cs.length() == 1 {
    let c = cs[0]
    if c >= 'a' && c <= 'z' {
      return (c.to_int() - 'a'.to_int() + 0x41, false)
    }
    if c >= '0' && c <= '9' {
      return (c.to_int() - '0'.to_int() + 0x30, false)
    }
  }
  match k {
    "return" => (0x0D, false)
    "tab" => (0x09, false)
    "space" => (0x20, false)
    "escape" => (0x1B, false)
    "delete" => (0x08, false)
    "forwarddelete" => (0x2E, true)
    "home" => (0x24, true)
    "end" => (0x23, true)
    "pageup" => (0x21, true)
    "pagedown" => (0x22, true)
    "left" => (0x25, true)
    "up" => (0x26, true)
    "right" => (0x27, true)
    "down" => (0x28, true)
    "help" => (0x2F, true)
    "capslock" => (0x14, false)
    "f1" => (0x70, false)
    "f2" => (0x71, false)
    "f3" => (0x72, false)
    "f4" => (0x73, false)
    "f5" => (0x74, false)
    "f6" => (0x75, false)
    "f7" => (0x76, false)
    "f8" => (0x77, false)
    "f9" => (0x78, false)
    "f10" => (0x79, false)
    "f11" => (0x7A, false)
    "f12" => (0x7B, false)
    "volumeup" => (0xAF, true)
    "volumedown" => (0xAE, true)
    "mute" => (0xAD, true)
    "cmd" => (0x5B, true)
    "shift" => (0xA0, false)
    "option" => (0xA4, false)
    "control" => (0xA2, false)
    "fn" => (0, false)
    "rightcmd" => (0x5C, true)
    "rightshift" => (0xA1, false)
    "rightoption" => (0xA5, true)
    "rightcontrol" => (0xA3, true)
    "=" | "+" => (0xBB, false)
    "-" => (0xBD, false)
    "]" => (0xDD, false)
    "[" => (0xDB, false)
    "'" => (0xDE, false)
    ";" => (0xBA, false)
    "\\" => (0xDC, false)
    "," => (0xBC, false)
    "/" => (0xBF, true)
    "." => (0xBE, false)
    "`" => (0xC0, false)
    _ => (0, false)
  }
}

///|
fn button_index(button : String) -> Int32 {
  match button {
    "left" => 0
    "right" => 1
    "middle" => 2
    _ => 0
  }
}

///|
fn live_error_text(code : Int32) -> String {
  if code == -100 {
    "live input backend is only implemented on Windows in this build"
  } else if code == -1 {
    "live input rejected an invalid argument (unknown key, button or frame size)"
  } else {
    "live input call failed (code \{code})"
  }
}

///|
/// Post planned OS events as real input. With `check_kill`, the Esc-twice
/// kill switch is polled before every event and every 50 ms of sleep.
pub async fn post_live_events(
  events : Array[OSEvent],
  frame : Frame,
  check_kill : Bool,
) -> LiveOutcome {
  for ev in events {
    if check_kill && live_double_escape() {
      return LiveKilled
    }
    match ev.kind {
      "mouse_move" | "mouse_drag" => {
        let rc = kb_live_mouse_move_ffi(ev.x, ev.y, frame.width, frame.height)
        if rc != 0 {
          return LiveError(live_error_text(rc))
        }
      }
      "mouse_down" => {
        let rc = kb_live_mouse_button_ffi(button_index(ev.button), 1)
        if rc != 0 {
          return LiveError(live_error_text(rc))
        }
      }
      "mouse_up" => {
        let rc = kb_live_mouse_button_ffi(button_index(ev.button), 0)
        if rc != 0 {
          return LiveError(live_error_text(rc))
        }
      }
      "scroll" => {
        let rc = kb_live_scroll_ffi(ev.dx, ev.dy)
        if rc != 0 {
          return LiveError(live_error_text(rc))
        }
      }
      "key_down" | "key_up" => {
        let (vk, extended) = windows_vk(ev.key)
        if vk == 0 {
          return LiveError("unknown key for live backend: '\{ev.key}'")
        }
        let rc = kb_live_key_ffi(
          vk,
          if extended {
            1
          } else {
            0
          },
          if ev.kind == "key_down" {
            1
          } else {
            0
          },
        )
        if rc != 0 {
          return LiveError(live_error_text(rc))
        }
      }
      "unicode" => {
        let wide = @ffi.to_wstr(ev.text)
        let rc = kb_live_text_ffi(wide)
        if rc != 0 {
          return LiveError(live_error_text(rc))
        }
      }
      "sleep" => {
        let mut remaining = ev.ms
        while remaining > 0 {
          let step = if remaining > 50 { 50 } else { remaining }
          @async.sleep(step)
          remaining -= step
          if check_kill && live_double_escape() {
            return LiveKilled
          }
        }
      }
      _ => ()
    }
  }
  if check_kill && live_double_escape() {
    return LiveKilled
  }
  LiveOk
}
