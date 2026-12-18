///|
/// Command -> list of OS input events (pure, so dry-run and tests see exactly
/// what live mode would post). Ported from freefall/act/events.py.
pub struct OSEvent {
  kind : String
  mut x : Int32
  mut y : Int32
  mut button : String
  mut click_state : Int32
  mut key : String
  mut text : String
  mut dx : Int32
  mut dy : Int32
  mut ms : Int32
}

///|
fn osevent(kind : String) -> OSEvent {
  {
    kind,
    x: 0,
    y: 0,
    button: "left",
    click_state: 1,
    key: "",
    text: "",
    dx: 0,
    dy: 0,
    ms: 0,
  }
}

///|
pub fn OSEvent::describe(self : OSEvent) -> String {
  match self.kind {
    "mouse_move" | "mouse_drag" => "\{self.kind}(\{self.x},\{self.y}) flag=none"
    "mouse_down" | "mouse_up" => {
      let cs = if self.click_state > 1 { " n=\{self.click_state}" } else { "" }
      "\{self.kind}(\{self.x},\{self.y}) \{self.button}\{cs}"
    }
    "key_down" | "key_up" => "\{self.kind}(\{self.key})"
    "scroll" => "scroll(\{self.x},\{self.y} dx=\{self.dx} dy=\{self.dy})"
    "unicode" => {
      let t = self.text
      let shown = if t.length() > 40 {
        t.substring(start=0, end=40) + "..."
      } else {
        t
      }
      "unicode(\"\{shown}\")"
    }
    "sleep" => "sleep(\{self.ms}ms)"
    other => other
  }
}

///|
pub struct HeldState {
  mut keys : Array[String]
  mut button : String?
}

///|
pub fn HeldState::new() -> HeldState {
  { keys: [], button: None, }
}

///|
pub fn HeldState::describe(self : HeldState) -> String {
  let parts : Array[String] = []
  for k in self.keys {
    parts.push(k)
  }
  match self.button {
    Some(b) => parts.push("mouse:" + b)
    None => ()
  }
  if parts.is_empty() {
    return "none"
  }
  let sb = StringBuilder()
  let mut first = true
  for p in parts {
    if !first {
      sb.write_string(", ")
    }
    first = false
    sb.write_string(p)
  }
  sb.to_string()
}

///|
pub let scroll_px_per_line : Int32 = 40

///|
pub let type_chunk : Int32 = 20

///|
fn round_div(a : Int32, b : Int32) -> Int32 {
  let x = a.to_double() / b.to_double()
  let fl = x.floor()
  let frac = x - fl
  let r = if frac > 0.5 {
    fl + 1.0
  } else if frac < 0.5 {
    fl
  } else if fl / 2.0 == (fl / 2.0).floor() {
    fl
  } else {
    fl + 1.0
  }
  r.to_int()
}

///|
/// Translate one command into OS events. Mutates `held` for hold/release.
pub fn plan_events(cmd : Command, held : HeldState) -> Array[OSEvent] {
  let evs : Array[OSEvent] = []
  let v = cmd.verb
  if v == "move" {
    let e = osevent(
      if held.button is Some(_) {
        "mouse_drag"
      } else {
        "mouse_move"
      },
    )
    e.x = cmd.x
    e.y = cmd.y
    match held.button {
      Some(b) => e.button = b
      None => ()
    }
    evs.push(e)
  } else if v == "click" || v == "double" {
    let mv = osevent("mouse_move")
    mv.x = cmd.x
    mv.y = cmd.y
    evs.push(mv)
    let button = if v == "double" { "left" } else { cmd.button }
    let count = if v == "double" { 2 } else { cmd.count }
    let mut n = 1
    while n <= count {
      let down = osevent("mouse_down")
      down.x = cmd.x
      down.y = cmd.y
      down.button = button
      down.click_state = n
      evs.push(down)
      let up = osevent("mouse_up")
      up.x = cmd.x
      up.y = cmd.y
      up.button = button
      up.click_state = n
      evs.push(up)
      n += 1
    }
  } else if v == "drag" {
    let mv = osevent("mouse_move")
    mv.x = cmd.x1
    mv.y = cmd.y1
    evs.push(mv)
    let down = osevent("mouse_down")
    down.x = cmd.x1
    down.y = cmd.y1
    evs.push(down)
    let sl = osevent("sleep")
    sl.ms = 50
    evs.push(sl)
    let steps = 8
    let mut i = 1
    while i <= steps {
      let x = cmd.x1 +
        ((cmd.x2 - cmd.x1).to_double() * i.to_double() / steps.to_double())
        .round()
        .to_int()
      let y = cmd.y1 +
        ((cmd.y2 - cmd.y1).to_double() * i.to_double() / steps.to_double())
        .round()
        .to_int()
      let drag = osevent("mouse_drag")
      drag.x = x
      drag.y = y
      evs.push(drag)
      let s2 = osevent("sleep")
      s2.ms = 12
      evs.push(s2)
      i += 1
    }
    let up = osevent("mouse_up")
    up.x = cmd.x2
    up.y = cmd.y2
    evs.push(up)
  } else if v == "scroll" {
    let mv = osevent("mouse_move")
    mv.x = cmd.x
    mv.y = cmd.y
    evs.push(mv)
    let mut lines_y = if cmd.dy != 0 {
      -round_div(cmd.dy, scroll_px_per_line)
    } else {
      0
    }
    let mut lines_x = if cmd.dx != 0 {
      -round_div(cmd.dx, scroll_px_per_line)
    } else {
      0
    }
    if cmd.dy != 0 && lines_y == 0 {
      lines_y = if cmd.dy > 0 { -1 } else { 1 }
    }
    if cmd.dx != 0 && lines_x == 0 {
      lines_x = if cmd.dx > 0 { -1 } else { 1 }
    }
    let sc = osevent("scroll")
    sc.x = cmd.x
    sc.y = cmd.y
    sc.dx = lines_x
    sc.dy = lines_y
    evs.push(sc)
  } else if v == "type" {
    let cs = cmd.text.to_array()
    let mut i = 0
    while i < cs.length() {
      let e = osevent("unicode")
      let sb = StringBuilder()
      let end = if i + type_chunk < cs.length() {
        i + type_chunk
      } else {
        cs.length()
      }
      for j in i..<end {
        sb.write_char(cs[j])
      }
      e.text = sb.to_string()
      evs.push(e)
      i += type_chunk
    }
  } else if v == "press" {
    let mods : Array[String] = []
    let mains : Array[String] = []
    for k in cmd.keys {
      if is_modifier(k) {
        mods.push(k)
      } else {
        mains.push(k)
      }
    }
    for m in mods {
      let e = osevent("key_down")
      e.key = m
      evs.push(e)
    }
    for k in mains {
      let d = osevent("key_down")
      d.key = k
      evs.push(d)
      let u = osevent("key_up")
      u.key = k
      evs.push(u)
    }
    let mut i = mods.length()
    while i > 0 {
      i -= 1
      let e = osevent("key_up")
      e.key = mods[i]
      evs.push(e)
    }
  } else if v == "hold" && cmd.key == "mouse" {
    match held.button {
      Some(_) => ()
      None => {
        let b = if cmd.button.is_empty() { "left" } else { cmd.button }
        held.button = Some(b)
        let e = osevent("mouse_down")
        e.button = b
        evs.push(e)
      }
    }
  } else if v == "release" && cmd.key == "mouse" {
    match held.button {
      Some(b) => {
        held.button = None
        let e = osevent("mouse_up")
        e.button = b
        evs.push(e)
      }
      None => ()
    }
  } else if v == "hold" {
    if !held.keys.contains(cmd.key) {
      held.keys.push(cmd.key)
      let e = osevent("key_down")
      e.key = cmd.key
      evs.push(e)
    }
  } else if v == "release" {
    if cmd.key == "all" {
      return release_all(held)
    }
    if held.keys.contains(cmd.key) {
      let rest : Array[String] = []
      for k in held.keys {
        if k != cmd.key {
          rest.push(k)
        }
      }
      held.keys = rest
      let e = osevent("key_up")
      e.key = cmd.key
      evs.push(e)
    }
  } else if v == "wait" {
    let e = osevent("sleep")
    e.ms = cmd.ms
    evs.push(e)
  }
  // say, done, note, task, inspect, point, open, copy: no OS input events.
  evs
}

///|
pub fn release_all(held : HeldState) -> Array[OSEvent] {
  let evs : Array[OSEvent] = []
  match held.button {
    Some(b) => {
      let e = osevent("mouse_up")
      e.button = b
      evs.push(e)
      held.button = None
    }
    None => ()
  }
  let mut i = held.keys.length()
  while i > 0 {
    i -= 1
    let e = osevent("key_up")
    e.key = held.keys[i]
    evs.push(e)
  }
  held.keys = []
  evs
}
