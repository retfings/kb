///|
fn SafetyGate::text_rules(self : SafetyGate, text : String) -> Verdict? {
  if dangerous_shell_text(text) {
    return Some(Verdict::deny("dangerous shell text"))
  }
  let agent = starts_agent(text)
  if agent == "deny" {
    return Some(
      Verdict::deny("starts another Freefall agent with its checks off"),
    )
  }
  if agent == "confirm" {
    return Some(Verdict::confirm("starts another Freefall agent"))
  }
  None
}

///|
fn SafetyGate::rule_check(self : SafetyGate, cmd : Command) -> Verdict? {
  if cmd.verb == "type" {
    match self.text_rules(cmd.text) {
      Some(v) => return Some(v)
      None => ()
    }
    if has_line_break_text(cmd.text) {
      return Some(Verdict::confirm("multiline text presses Return"))
    }
    let held = self.held_keys()
    let mut has_mod = false
    for k in held {
      if is_chord_modifier(k) {
        has_mod = true
      }
    }
    if has_mod {
      for c in cmd.text.to_array() {
        let keys = unique_keys(held + [typed_key(c)])
        match self.combo_verdict(keys) {
          Some(v) => return Some(v)
          None => ()
        }
      }
    }
  }
  let keys = self.keys_down(cmd)
  if keys.length() > 0 &&
    (cmd.verb == "press" || !cmd.modifier || has_non_modifier(keys)) {
    match self.combo_verdict(keys) {
      Some(v) => return Some(v)
      None => ()
    }
  }
  None
}

///|
fn has_non_modifier(keys : Array[String]) -> Bool {
  for k in keys {
    if !modifier_keys.contains(k) {
      return true
    }
  }
  false
}

///|
fn is_focus_key(cmd : Command) -> Bool {
  if cmd.verb == "press" {
    cmd.keys.contains("return") || cmd.keys.contains("space")
  } else {
    cmd.verb == "hold" && (cmd.key == "return" || cmd.key == "space")
  }
}

///|
fn presses_focus(cmd : Command) -> Bool {
  if is_focus_key(cmd) {
    return true
  }
  cmd.verb == "type" &&
  (cmd.text.contains(" ") || has_line_break_text(cmd.text))
}

///|
fn presses_return(cmd : Command) -> Bool {
  if cmd.verb == "press" {
    cmd.keys.contains("return")
  } else {
    cmd.verb == "hold" && cmd.key == "return"
  }
}

///|
fn tab_then_press(text : String) -> Bool {
  let cs = text.to_array()
  let mut i = 0
  while i < cs.length() {
    let c = cs[i]
    if c == '\t' || c == '\u{1b}' || (c.to_int() < 32 && c != '\n' && c != '\r') {
      // Is there a space or line break after this control character?
      for j in i..<cs.length() {
        if cs[j] == ' ' || cs[j] == '\n' || cs[j] == '\r' {
          return true
        }
      }
      return false
    }
    i += 1
  }
  false
}

///|
fn SafetyGate::needs_risk_check(self : SafetyGate, cmd : Command) -> Bool {
  if self.mode != "off" &&
    (cmd.verb == "hold" || cmd.verb == "release") &&
    cmd.key == "mouse" {
    return true
  }
  if self.mode != "off" &&
    cmd.verb == "release" &&
    cmd.key == "all" &&
    self.mouse_down {
    return true
  }
  if self.mode != "off" && is_focus_key(cmd) {
    return true
  }
  if self.mode != "off" && cmd.verb == "hold" && cmd.key != "mouse" {
    return !cmd.modifier && !safe_keys.contains(cmd.key)
  }
  if self.mode == "off" || !check_verbs.contains(cmd.verb) {
    return false
  }
  if cmd.verb == "press" {
    let mut all_safe = true
    for k in cmd.keys {
      if !safe_keys.contains(k) {
        all_safe = false
      }
    }
    if all_safe {
      return false
    }
    for c in self.safe_combos() {
      if combo_equal(c, cmd.keys) {
        return false
      }
    }
    return true
  }
  true
}

///|
fn SafetyGate::closes(self : SafetyGate, cmd : Command) -> String? {
  let keys = self.keys_down(cmd)
  if keys.length() > 0 &&
    (cmd.verb == "press" || !cmd.modifier || has_non_modifier(keys)) {
    for c in self.close_combos() {
      if combo_subset(c, keys) {
        return Some("quits or closes: \{sorted_join(keys)}")
      }
    }
  }
  if cmd.verb == "type" {
    let held = self.held_keys()
    let mut has_mod = false
    for k in held {
      if is_chord_modifier(k) {
        has_mod = true
      }
    }
    if has_mod {
      for ch in cmd.text.to_array() {
        let chord = unique_keys(held + [typed_key(ch)])
        for c in self.close_combos() {
          if combo_subset(c, chord) {
            return Some("quits or closes: \{sorted_join(chord)}")
          }
        }
      }
    }
  }
  None
}

///|
/// Rules + offline risk score, no user interaction.
pub fn SafetyGate::assess(
  self : SafetyGate,
  cmd : Command,
  task : String,
  recent : String,
) -> Verdict {
  let rule = self.rule_check(cmd)
  match rule {
    Some(v) => if v.action == "deny" { return v }
    None => ()
  }
  if rule is None && self.needs_risk_check(cmd) {
    let risk_text = "Proposed action: " +
      cmd.raw +
      "\nTask: " +
      task +
      "\nRecent: " +
      recent
    let score = risk_score(risk_text)
    let mut floor = ""
    if presses_focus(cmd) {
      floor = "the focused element is unknown"
    } else if presses_return(cmd) {
      // No element table in this build: no named field can clear the floor.
      floor = ""
    } else if cmd.verb == "type" && tab_then_press(cmd.text) {
      floor = "the focused element is unknown"
    }
    if score >= self.threshold {
      let v = Verdict::confirm("risk \{fmt2(score)} >= \{fmt2(self.threshold)}")
      v.risk = Some(score)
      v.backend = "local"
      return v
    } else if !floor.is_empty() {
      let v = Verdict::confirm(floor)
      v.risk = Some(score)
      v.backend = "local"
      return v
    } else {
      let v = Verdict::allow("")
      v.risk = Some(score)
      v.backend = "local"
      return v
    }
  }
  match rule {
    Some(v) => v
    None => Verdict::allow("")
  }
}

///|
fn line_after_last_break(text : String) -> String? {
  let cs = text.to_array()
  let mut idx : Int32? = None
  for i in 0..<cs.length() {
    if cs[i] == '\n' || cs[i] == '\r' {
      idx = Some(i)
    }
  }
  match idx {
    Some(i) => {
      let sb = StringBuilder()
      for j in (i + 1)..<cs.length() {
        sb.write_char(cs[j])
      }
      Some(sb.to_string())
    }
    None => None
  }
}

///|
fn SafetyGate::line_check(self : SafetyGate, cmd : Command) -> Verdict? {
  if !self.enters_line(cmd) ||
    (self.typed_line.is_empty() && !self.typed_overflow) {
    return None
  }
  let typed = cmd.verb == "type" && !self.chords()
  let line = self.typed_line + (if typed { cmd.text } else { "" })
  match self.text_rules(line) {
    Some(v) => {
      let out = Verdict::new(v.action, v.reason + typed_line_note)
      return Some(out)
    }
    None => ()
  }
  if self.typed_overflow {
    return Some(
      Verdict::confirm(
        "the typed line is over \{typed_line_cap} characters, too long to check",
      ),
    )
  }
  None
}

///|
fn SafetyGate::track_line(self : SafetyGate, cmd : Command) -> Unit {
  let mut line = self.typed_line
  let mut tracking = false
  if cmd.verb == "type" && !self.chords() {
    line = line + cmd.text
    tracking = true
    match line_after_last_break(line) {
      Some(rest) => {
        line = rest
        self.typed_overflow = false
      }
      None => ()
    }
  } else if self.enters_line(cmd) {
    if !line.has_suffix("\\") {
      self.typed_line = ""
      self.typed_overflow = false
      return
    }
    line = line + "\n"
    tracking = true
  } else if cmd.verb == "press" &&
    cmd.keys.length() == 1 &&
    cmd.keys[0] == "delete" {
    if !line.is_empty() {
      line = line.substring(start=0, end=line.length() - 1)
    }
    tracking = true
  }
  if !tracking {
    return
  }
  if line.length() > typed_line_cap {
    line = line.substring(start=line.length() - typed_line_cap)
    self.typed_overflow = true
  }
  self.typed_line = line
}

///|
/// Ordered verdict: re-check rules against keys held now, escalate on Return.
pub fn SafetyGate::finalize_verdict(
  self : SafetyGate,
  cmd : Command,
  initial : Verdict,
) -> Verdict {
  let mut v = initial
  if v.action == "allow" {
    match self.rule_check(cmd) {
      Some(again) =>
        if again.action != "allow" {
          let nv = Verdict::new(again.action, again.reason)
          nv.risk = v.risk
          nv.risk_ms = v.risk_ms
          nv.backend = v.backend
          v = nv
        }
      None => ()
    }
  }
  match self.line_check(cmd) {
    Some(line_v) =>
      if v.action != "deny" && (line_v.action == "deny" || v.action == "allow") {
        let nv = Verdict::new(line_v.action, line_v.reason)
        nv.risk = v.risk
        nv.risk_ms = v.risk_ms
        nv.backend = v.backend
        v = nv
      }
    None => ()
  }
  if v.action == "confirm" && !self.confirmations {
    match self.closes(cmd) {
      Some(reason) => {
        let nv = Verdict::confirm(reason)
        nv.risk = v.risk
        nv.risk_ms = v.risk_ms
        nv.backend = v.backend
        v = nv
      }
      None => {
        let nv = Verdict::allow(v.reason + " (confirmations off)")
        nv.risk = v.risk
        nv.risk_ms = v.risk_ms
        nv.backend = v.backend
        v = nv
      }
    }
  }
  v
}

///|
/// Apply a line that ran (or was allowed) to the held keys and typed line.
pub fn SafetyGate::commit(
  self : SafetyGate,
  cmd : Command,
  v : Verdict,
) -> Unit {
  if v.action == "deny" {
    return
  }
  if cmd.verb == "hold" {
    if cmd.key == "mouse" {
      self.mouse_down = true
    } else if !self.held.contains(cmd.key) {
      self.held.push(cmd.key)
    }
  } else if cmd.verb == "release" {
    if cmd.key == "mouse" {
      self.mouse_down = false
    } else if cmd.key == "all" {
      self.held = []
      self.mouse_down = false
    } else {
      let out : Array[String] = []
      for k in self.held {
        if k != cmd.key {
          out.push(k)
        }
      }
      self.held = out
    }
  }
  self.track_line(cmd)
}
