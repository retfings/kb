///|
/// Key names, aliases and combos (ported from freefall/act/keys.py).
let key_names : Array[String] = [
  "a", "s", "d", "f", "h", "g", "z", "x", "c", "v", "b", "q", "w", "e", "r", "y",
  "t", "o", "u", "i", "p", "l", "j", "k", "n", "m", "1", "2", "3", "4", "6", "5",
  "9", "7", "8", "0", "=", "+", "-", "]", "[", "'", ";", "\\", ",", "/", ".", "`",
  "return", "tab", "space", "delete", "escape", "forwarddelete", "home", "end", "pageup",
  "pagedown", "left", "right", "down", "up", "help", "capslock", "f1", "f2", "f3",
  "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12", "volumeup", "volumedown",
  "mute", "cmd", "shift", "option", "control", "fn", "rightcmd", "rightshift", "rightoption",
  "rightcontrol",
]

///|
pub fn is_modifier(key : String) -> Bool {
  match key {
    "cmd"
    | "shift"
    | "option"
    | "control"
    | "fn"
    | "rightcmd"
    | "rightshift"
    | "rightoption"
    | "rightcontrol" => true
    _ => false
  }
}

///|
pub fn is_key_name(k : String) -> Bool {
  key_names.contains(k)
}

///|
fn key_alias(k : String) -> String {
  match k {
    "command" | "meta" | "super" | "win" | "⌘" => "cmd"
    "rightwin" => "rightcmd"
    "rightalt" => "rightoption"
    "rightctrl" => "rightcontrol"
    "alt" | "opt" | "⌥" => "option"
    "ctrl" | "ctl" | "⌃" => "control"
    "⇧" => "shift"
    "enter" | "ret" | "↩" => "return"
    "esc" => "escape"
    "backspace" | "bksp" => "delete"
    "del" => "forwarddelete"
    "pgup" => "pageup"
    "pgdn" => "pagedown"
    "page_up" => "pageup"
    "page_down" => "pagedown"
    "arrowleft" => "left"
    "arrowright" => "right"
    "arrowup" => "up"
    "arrowdown" => "down"
    "spacebar" => "space"
    "minus" => "-"
    "equal" | "equals" => "="
    "comma" => ","
    "period" => "."
    "slash" => "/"
    "backslash" => "\\"
    "semicolon" => ";"
    "quote" => "'"
    "backtick" | "grave" => "`"
    "plus" => "+"
    other => other
  }
}

///|
/// Canonical key name, or None when unknown.
pub fn normalize_key(name : String) -> String? {
  let k = name.trim().to_lower().to_owned()
  if k.is_empty() {
    return None
  }
  if k.length() == 1 && is_key_name(k) {
    return Some(k)
  }
  let a = key_alias(k)
  if is_key_name(a) {
    Some(a)
  } else {
    None
  }
}

///|
/// "cmd+shift+t" -> ["cmd", "shift", "t"]; None if any key is unknown.
pub fn parse_combo(combo : String) -> Array[String]? {
  let text = combo.trim().to_owned()
  if text == "+" {
    return None
  }
  let compact = text.replace_all(old=" ", new="")
  let raw_parts = compact.split("+").to_array()
  let mut parts : Array[String] = []
  for p in raw_parts {
    parts.push(p.to_owned())
  }
  if parts.length() >= 2 &&
    parts[parts.length() - 1] == "" &&
    compact.has_suffix("++") {
    let trimmed : Array[String] = []
    for i in 0..<(parts.length() - 2) {
      trimmed.push(parts[i])
    }
    trimmed.push("+")
    parts = trimmed
  }
  let keys : Array[String] = []
  for p in parts {
    if p.is_empty() {
      return None
    }
    match normalize_key(p) {
      Some(n) => keys.push(n)
      None => return None
    }
  }
  if keys.is_empty() {
    None
  } else {
    Some(keys)
  }
}
