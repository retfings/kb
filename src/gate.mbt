///|
/// Safety gate (ported from freefall/safety/gate.py): rules + offline risk
/// heuristic + confirmation state. No remote safety checker is called.
let safe_keys : Array[String] = [
  "up", "down", "left", "right", "tab", "escape", "pageup", "pagedown", "home", "end",
]

///|
let modifier_keys : Array[String] = ["cmd", "control", "option", "shift", "fn"]

///|
let check_verbs : Array[String] = [
  "click", "double", "drag", "type", "press", "open",
]

///|
let typed_line_cap : Int32 = 4000

///|
let typed_line_note : String = " (the whole typed line)"

///|
pub struct SafetyGate {
  mut held : Array[String]
  mut mouse_down : Bool
  mut typed_line : String
  mut typed_overflow : Bool
  confirmations : Bool
  live : Bool
  platform : String
  threshold : Double
  mode : String
}

///|
/// Verdict action: "allow" | "confirm" | "deny".
pub fn verdict_action(v : Verdict) -> String {
  v.action
}

///|
/// Human-readable reason for a verdict.
pub fn verdict_reason(v : Verdict) -> String {
  v.reason
}

///|
pub fn SafetyGate::new(
  live : Bool,
  confirmations : Bool,
  platform : String,
  threshold : Double,
  mode : String,
) -> SafetyGate {
  {
    held: [],
    mouse_down: false,
    typed_line: "",
    typed_overflow: false,
    confirmations,
    live,
    platform,
    threshold,
    mode,
  }
}

///|
fn unique_keys(keys : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for k in keys {
    if k != "mouse" && !out.contains(k) {
      out.push(k)
    }
  }
  out
}

///|
fn combo_subset(combo : Array[String], keys : Array[String]) -> Bool {
  for c in combo {
    if !keys.contains(c) {
      return false
    }
  }
  true
}

///|
fn combo_equal(combo : Array[String], keys : Array[String]) -> Bool {
  if combo.length() != keys.length() {
    return false
  }
  combo_subset(combo, keys)
}

///|
fn is_chord_modifier(k : String) -> Bool {
  k == "cmd" || k == "control" || k == "option"
}

///|
fn typed_key(ch : Char) -> String {
  if ch == '\n' || ch == '\r' {
    return "return"
  }
  if ch == '\t' {
    return "tab"
  }
  if ch == ' ' {
    return "space"
  }
  if ch == '\u{1b}' {
    return "escape"
  }
  let s = ch.to_string().to_lower()
  if is_key_name(s) {
    s
  } else {
    s
  }
}

///|
fn SafetyGate::held_keys(self : SafetyGate) -> Array[String] {
  unique_keys(self.held)
}

///|
fn SafetyGate::chords(self : SafetyGate) -> Bool {
  for k in self.held_keys() {
    if is_chord_modifier(k) {
      return true
    }
  }
  false
}

///|
fn SafetyGate::enters_line(self : SafetyGate, cmd : Command) -> Bool {
  let held = self.held_keys()
  if cmd.verb == "press" {
    if cmd.keys.contains("return") {
      return true
    }
    let keys = unique_keys(cmd.keys + held)
    return (keys.contains("control") && keys.contains("m")) ||
      (keys.contains("control") && keys.contains("j"))
  }
  if cmd.verb == "hold" {
    if cmd.key == "return" {
      return true
    }
    let keys = unique_keys([cmd.key] + held)
    return (keys.contains("control") && keys.contains("m")) ||
      (keys.contains("control") && keys.contains("j"))
  }
  if cmd.verb == "type" {
    if held.contains("control") {
      for c in cmd.text.to_array() {
        let k = typed_key(c)
        if k == "m" || k == "j" || k == "return" {
          return true
        }
      }
      return false
    }
    return has_line_break_text(cmd.text)
  }
  false
}

///|
fn SafetyGate::keys_down(self : SafetyGate, cmd : Command) -> Array[String] {
  let keys : Array[String] = []
  if cmd.verb == "press" {
    for k in cmd.keys {
      keys.push(k)
    }
  } else if cmd.verb == "hold" && cmd.key != "mouse" {
    keys.push(cmd.key)
  } else {
    return []
  }
  for k in self.held {
    keys.push(k)
  }
  unique_keys(keys)
}

///|
fn SafetyGate::confirm_combos(self : SafetyGate) -> Array[Array[String]] {
  let out : Array[Array[String]] = [
    ["cmd", "delete"],
    ["cmd", "shift", "delete"],
    ["cmd", "option", "delete"],
  ]
  if self.platform != "macos" {
    out.push(["shift", "forwarddelete"])
  }
  out
}

///|
fn SafetyGate::close_combos(self : SafetyGate) -> Array[Array[String]] {
  let out : Array[Array[String]] = [["cmd", "q"], ["cmd", "w"]]
  if self.platform != "macos" {
    out.push(["option", "f4"])
    out.push(["control", "f4"])
    out.push(["control", "w"])
    out.push(["control", "q"])
  }
  out
}

///|
fn SafetyGate::send_combos(self : SafetyGate) -> Array[Array[String]] {
  if self.platform == "macos" {
    [["cmd", "return"], ["cmd", "shift", "d"]]
  } else {
    [["control", "return"], ["option", "s"]]
  }
}

///|
fn SafetyGate::system_combos(self : SafetyGate) -> Array[Array[String]] {
  if self.platform == "windows" {
    [["cmd", "r"], ["cmd", "l"]]
  } else {
    []
  }
}

///|
fn SafetyGate::safe_combos(self : SafetyGate) -> Array[Array[String]] {
  if self.platform == "macos" {
    []
  } else {
    [
      ["control", "l"],
      ["control", "t"],
      ["control", "f"],
      ["control", "c"],
      ["control", "a"],
      ["control", "z"],
      ["control", "r"],
      ["control", "tab"],
      ["control", "="],
      ["control", "+"],
      ["control", "-"],
      ["shift", "tab"],
      ["option", "tab"],
      ["control", "shift", "tab"],
      ["control", "shift", "t"],
    ]
  }
}

///|
fn sorted_join(keys : Array[String]) -> String {
  let sorted : Array[String] = []
  for k in keys {
    if k != "mouse" && !sorted.contains(k) {
      sorted.push(k)
    }
  }
  // simple insertion sort
  let mut i = 1
  while i < sorted.length() {
    let x = sorted[i]
    let mut j = i
    while j > 0 && sorted[j - 1] > x {
      sorted[j] = sorted[j - 1]
      j -= 1
    }
    sorted[j] = x
    i += 1
  }
  let sb = StringBuilder()
  let mut first = true
  for k in sorted {
    if !first {
      sb.write_char('+')
    }
    first = false
    sb.write_string(k)
  }
  sb.to_string()
}

///|
fn SafetyGate::combo_verdict(
  self : SafetyGate,
  keys : Array[String],
) -> Verdict? {
  let combo = sorted_join(keys)
  for c in self.confirm_combos() {
    if combo_subset(c, keys) {
      return Some(Verdict::confirm("deletes: \{combo}"))
    }
  }
  for c in self.close_combos() {
    if combo_subset(c, keys) {
      return Some(Verdict::confirm("quits or closes: \{combo}"))
    }
  }
  for c in self.send_combos() {
    if combo_subset(c, keys) {
      return Some(Verdict::confirm("sends: \{combo}"))
    }
  }
  for c in self.system_combos() {
    if combo_subset(c, keys) {
      return Some(Verdict::confirm("opens Run or locks the PC: \{combo}"))
    }
  }
  None
}
