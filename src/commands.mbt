///|
/// Line-command grammar, incremental parser and validation.
/// Ported from freefall/commands.py (text/pointer commands; no accessibility
/// element table and no drawing verbs in this build).
pub let max_type_chars : Int32 = 2000

///|
pub let max_point_chars : Int32 = 200

///|
pub let max_open_chars : Int32 = 200

///|
pub let max_label_chars : Int32 = 120

///|
pub let max_wait_ms : Int32 = 10000

///|
pub let min_copy_px : Int32 = 8

///|
pub let max_element_id : Int32 = 100000

///|
pub let grid_size : Int32 = 1000

///|
pub let pixels_space : String = "pixels"

///|
pub let norm1000_space : String = "norm1000"

///|
let verb_set : Array[String] = [
  "move", "click", "double", "drag", "scroll", "type", "press", "hold", "release",
  "wait", "inspect", "say", "done", "task", "note", "point", "focus", "open", "copy",
]

///|
pub fn is_known_verb(verb : String) -> Bool {
  verb_set.contains(verb)
}

///|
fn alias_verb(v : String) -> String {
  match v {
    "doubleclick" | "double_click" | "dblclick" => "double"
    "rightclick" | "right_click" => "click"
    "mouse_move" | "hover" => "move"
    "key" | "hotkey" | "keypress" => "press"
    "sleep" => "wait"
    "finish" => "done"
    "write" => "type"
    other => other
  }
}

///|
pub fn is_mutating(verb : String) -> Bool {
  match verb {
    "click"
    | "double"
    | "drag"
    | "type"
    | "press"
    | "hold"
    | "scroll"
    | "open"
    | "copy" => true
    _ => false
  }
}

///|
fn map_smart_quotes(s : String) -> String {
  let sb = StringBuilder()
  for c in s.to_array() {
    if c == '“' || c == '”' || c == '„' {
      sb.write_char('"')
    } else if c == '‘' || c == '’' {
      sb.write_char('\'')
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn clean_line(line : String) -> String {
  let mut raw_line = line
  if raw_line.has_prefix("\u{feff}") {
    raw_line = raw_line.substring(start=1)
  }
  let mut s = trim_str(map_smart_quotes(raw_line))
  let cs = s.to_array()
  let mut i = 0
  if i < cs.length() &&
    (cs[i] == '-' || cs[i] == '*' || cs[i] == '•' || cs[i] == '>') {
    while i < cs.length() &&
          (cs[i] == '-' || cs[i] == '*' || cs[i] == '•' || cs[i] == '>') {
      i += 1
    }
    while i < cs.length() && is_ws(cs[i]) {
      i += 1
    }
  } else {
    let d0 = i
    while i < cs.length() && is_ascii_digit(cs[i]) {
      i += 1
    }
    if i > d0 && i < cs.length() && (cs[i] == '.' || cs[i] == ')') {
      i += 1
      while i < cs.length() && is_ws(cs[i]) {
        i += 1
      }
    } else {
      i = 0
    }
  }
  while i < cs.length() && cs[i] == '`' {
    i += 1
  }
  if i > 0 {
    let sb = StringBuilder()
    for j in i..<cs.length() {
      sb.write_char(cs[j])
    }
    s = sb.to_string()
  }
  s = trim_str(s)
  s = trim_str(strip_trailing_chars(s, "`"))
  // click(10, 20) / click 10,20 -> click 10 20
  if s.has_suffix(")") {
    if s.find("(") is Some(open_i) {
      let prefix = s.substring(start=0, end=open_i)
      let mut ok = !prefix.is_empty()
      for c in prefix.to_array() {
        if !(is_ascii_alpha(c) || c == '_') {
          ok = false
        }
      }
      if ok {
        let inner = s.substring(start=open_i + 1, end=s.length() - 1)
        return trim_str(prefix + " " + inner)
      }
    }
  }
  s
}

///|
fn parse_label(tail : String) -> String? {
  let mut t = trim_str(tail)
  if t.has_prefix(":") {
    t = trim_str(t.substring(start=1))
  }
  if t.is_empty() {
    return Some("")
  }
  let cs = t.to_array()
  if cs.length() < 2 ||
    (cs[0] != '"' && cs[0] != '\'') ||
    cs[cs.length() - 1] != cs[0] {
    return None
  }
  let text = collapse_ws(unquote_text(t))
  if text.length() > max_label_chars || !is_printable_str(text) {
    return None
  }
  Some(text)
}

///|
fn parse_nums(tokens : Array[String], n : Int32) -> Array[Int32]? {
  if tokens.length() < n {
    return None
  }
  let out : Array[Int32] = []
  for i in 0..<n {
    match parse_num_token(tokens[i]) {
      Some(v) => out.push(v)
      None => return None
    }
  }
  Some(out)
}

///|
fn in_bounds(x : Int32, y : Int32, width : Int32, height : Int32) -> Bool {
  if width <= 0 || height <= 0 {
    x >= 0 && y >= 0
  } else {
    x >= 0 && x < width && y >= 0 && y < height
  }
}

///|
fn rejected(raw : String, reason : String, index : Int32) -> Parsed {
  Rej({ raw, reason, index, })
}

///|
fn parse_element_line(
  verb : String,
  verb_raw : String,
  verb_word : String,
  rest : String,
  raw : String,
  index : Int32,
) -> Parsed? {
  let cs = rest.to_array()
  let looks_element = cs.length() >= 2 && cs[0] == '#' && is_ascii_digit(cs[1])
  if !looks_element {
    if verb_word.length() > 0 &&
      verb_word.get_char(0) is Some(c) &&
      c >= 'A' &&
      c <= 'Z' {
      return None
    }
    if verb == "focus" {
      return Some(
        rejected(raw, "focus needs #N (an element id from the table)", index),
      )
    }
    return Some(
      rejected(raw, "\{verb} needs #N (an element id from the table)", index),
    )
  }
  let mut i = 1
  while i < cs.length() && i <= 6 && is_ascii_digit(cs[i]) {
    i += 1
  }
  let digits = rest.substring(start=1, end=i)
  let n = @string.parse_int(digits) catch { _ => 0 }
  let sb = StringBuilder()
  for j in i..<cs.length() {
    sb.write_char(cs[j])
  }
  let tail = trim_str(sb.to_string())
  if n < 1 || n > max_element_id {
    return Some(rejected(raw, "no element #\{n} in the table", index))
  }
  if verb == "point" {
    if parse_label(tail) is None {
      return Some(
        rejected(
          raw, "point #N takes an optional quoted label: point #N \"label\"", index,
        ),
      )
    }
  } else if verb == "press" || verb == "click" {
    if verb_raw == "rightclick" || verb_raw == "right_click" || !tail.is_empty() {
      return Some(
        rejected(
          raw, "press #N takes no options; use coordinates for right or multiple clicks",
          index,
        ),
      )
    }
  } else if verb == "focus" {
    if !tail.is_empty() {
      return Some(rejected(raw, "focus #N takes no options", index))
    }
  } else {
    let mut t = tail
    if t.has_prefix(":") {
      t = trim_str(t.substring(start=1))
    }
    let tc = t.to_array()
    if tc.length() < 2 ||
      (tc[0] != '"' && tc[0] != '\'') ||
      tc[tc.length() - 1] != tc[0] {
      return Some(
        rejected(raw, "type #N needs quoted text: type #N \"text\"", index),
      )
    }
    let text = unquote_text(t)
    if text.is_empty() {
      return Some(rejected(raw, "type needs text", index))
    }
    if text.length() > max_type_chars {
      return Some(
        rejected(raw, "type text longer than \{max_type_chars} chars", index),
      )
    }
  }
  Some(rejected(raw, "no element table this turn; use coordinates", index))
}

///|
fn parse_num_at(
  rest : String,
  cs : Array[Char],
  start : Int32,
) -> (Int32, Int32)? {
  let mut j = start
  if j < cs.length() && cs[j] == '-' {
    j += 1
  }
  let d0 = j
  while j < cs.length() && is_ascii_digit(cs[j]) {
    j += 1
  }
  if j == d0 {
    return None
  }
  if j < cs.length() && cs[j] == '.' {
    let k0 = j + 1
    let mut k = k0
    while k < cs.length() && is_ascii_digit(cs[k]) {
      k += 1
    }
    if k > k0 {
      j = k
    }
  }
  let tok = rest.substring(start~, end=j)
  match parse_num_token(tok) {
    Some(v) => Some((v, j))
    None => None
  }
}

///|
fn parse_point_coords(
  rest : String,
  raw : String,
  index : Int32,
  width : Int32,
  height : Int32,
) -> Parsed? {
  let cs = rest.to_array()
  let mut i = 0
  let first = parse_num_at(rest, cs, i)
  match first {
    None => Some(rejected(raw, "point needs X Y: point X Y \"label\"", index))
    Some((x, after_x)) => {
      i = after_x
      let sep = i
      while i < cs.length() && (is_ws(cs[i]) || cs[i] == ',') {
        i += 1
      }
      if i == sep {
        return Some(
          rejected(raw, "point needs X Y: point X Y \"label\"", index),
        )
      }
      match parse_num_at(rest, cs, i) {
        None =>
          Some(rejected(raw, "point needs X Y: point X Y \"label\"", index))
        Some((y, after_y)) => {
          let tail = rest.substring(start=after_y)
          if !in_bounds(x, y, width, height) {
            return Some(
              rejected(raw, "point \{x},\{y} outside screenshot", index),
            )
          }
          match parse_label(tail) {
            None =>
              Some(
                rejected(
                  raw, "point X Y takes an optional quoted label: point X Y \"label\"",
                  index,
                ),
              )
            Some(label) => {
              let cmd = Command::new("point_at", raw, index)
              cmd.x = x
              cmd.y = y
              cmd.label = label
              Some(Cmd(cmd))
            }
          }
        }
      }
    }
  }
}

///|
/// Parse one line. Returns None for blank lines and prose.
pub fn parse_line(
  line : String,
  width : Int32,
  height : Int32,
  index : Int32,
  has_elements : Bool,
) -> Parsed? {
  let s = clean_line(line)
  if s.is_empty() || s.has_prefix("#") || s.has_prefix("//") {
    return None
  }
  // Leading [A-Za-z_]+ word.
  let cs = s.to_array()
  let mut w_end = 0
  while w_end < cs.length() && (is_ascii_alpha(cs[w_end]) || cs[w_end] == '_') {
    w_end += 1
  }
  if w_end == 0 {
    return None
  }
  let verb_word = s.substring(start=0, end=w_end)
  let verb_raw = verb_word.to_lower()
  let mut rest = trim_str(s.substring(start=w_end))
  let verb = alias_verb(verb_raw)
  if !is_known_verb(verb) {
    return None
  }
  let raw = s
  if verb == "focus" ||
    (
      (verb == "press" || verb == "click" || verb == "type" || verb == "point") &&
      rest.has_prefix("#")
    ) {
    let r = parse_element_line(verb, verb_raw, verb_word, rest, raw, index)
    // `has_elements` is accepted for interface parity; this build has no element table.
    let _ = has_elements
    return r
  }
  if verb == "point" && starts_like_num(rest) {
    return parse_point_coords(rest, raw, index, width, height)
  }
  let string_verb = match verb {
    "type" | "say" | "done" | "note" | "point" | "open" => true
    _ => false
  }
  if string_verb {
    let rest_cs = rest.to_array()
    let quoted = rest_cs.length() >= 2 &&
      (rest_cs[0] == '"' || rest_cs[0] == '\'') &&
      rest_cs[rest_cs.length() - 1] == rest_cs[0]
    let word0 = verb_word.get_char(0)
    let capital = match word0 {
      Some(c) => c >= 'A' && c <= 'Z'
      None => false
    }
    if !quoted && capital {
      return None
    }
    if rest.has_prefix(":") {
      rest = trim_str(rest.substring(start=1))
    }
    if unterminated_quote(rest) {
      return Some(rejected(raw, "unterminated quoted string", index))
    }
    let text = unquote_text(rest)
    if verb == "type" && text.is_empty() {
      return Some(rejected(raw, "type needs text", index))
    }
    if verb == "type" && text.length() > max_type_chars {
      return Some(
        rejected(raw, "type text longer than \{max_type_chars} chars", index),
      )
    }
    if verb == "point" {
      let t = trim_str(text)
      if t.is_empty() ||
        text.length() > max_point_chars ||
        !is_printable_str(text) {
        return Some(
          rejected(
            raw,
            "point needs one short instruction (1-\{max_point_chars} printable chars)",
            index,
          ),
        )
      }
    }
    if verb == "open" {
      let t = trim_str(text)
      if t.is_empty() ||
        text.length() > max_open_chars ||
        !is_printable_str(text) {
        return Some(
          rejected(
            raw,
            "open needs an app, folder or link (1-\{max_open_chars} printable chars)",
            index,
          ),
        )
      }
      match link_error(text) {
        Some(err) => return Some(rejected(raw, err, index))
        None => ()
      }
    }
    let cmd = Command::new(verb, raw, index)
    cmd.text = text
    return Some(Cmd(cmd))
  }
  let tokens = split_tokens(rest)
  if verb == "move" || verb == "double" {
    match parse_nums(tokens, 2) {
      None =>
        if tokens.length() > 0 && starts_like_num(tokens[0]) {
          Some(rejected(raw, "\{verb} needs X Y", index))
        } else {
          None
        }
      Some(xy) => {
        if !in_bounds(xy[0], xy[1], width, height) {
          return Some(
            rejected(raw, "point \{xy[0]},\{xy[1]} outside screenshot", index),
          )
        }
        let cmd = Command::new(verb, raw, index)
        cmd.x = xy[0]
        cmd.y = xy[1]
        Some(Cmd(cmd))
      }
    }
  } else if verb == "click" {
    match parse_nums(tokens, 2) {
      None =>
        if tokens.length() > 0 && starts_like_num(tokens[0]) {
          Some(rejected(raw, "click needs X Y", index))
        } else {
          None
        }
      Some(xy) => {
        if !in_bounds(xy[0], xy[1], width, height) {
          return Some(
            rejected(raw, "point \{xy[0]},\{xy[1]} outside screenshot", index),
          )
        }
        let mut button = if verb_raw == "rightclick" ||
          verb_raw == "right_click" {
          "right"
        } else {
          "left"
        }
        let mut count = 1
        for t in tokens[2:] {
          let tl = t.to_lower()
          if tl == "left" || tl == "right" || tl == "middle" {
            button = tl
          } else if tl == "x1" || tl == "x2" || tl == "x3" {
            count = match tl.substring(start=1) {
              "1" => 1
              "2" => 2
              _ => 3
            }
          } else {
            return Some(rejected(raw, "unknown click option '\{t}'", index))
          }
        }
        if count < 1 || count > 3 {
          return Some(rejected(raw, "click count must be 1-3", index))
        }
        let cmd = Command::new("click", raw, index)
        cmd.x = xy[0]
        cmd.y = xy[1]
        cmd.button = button
        cmd.count = count
        Some(Cmd(cmd))
      }
    }
  } else if verb == "drag" {
    match parse_nums(tokens, 4) {
      None => Some(rejected(raw, "drag needs X1 Y1 X2 Y2", index))
      Some(v) => {
        if !in_bounds(v[0], v[1], width, height) ||
          !in_bounds(v[2], v[3], width, height) {
          return Some(rejected(raw, "drag point outside screenshot", index))
        }
        let cmd = Command::new("drag", raw, index)
        cmd.x1 = v[0]
        cmd.y1 = v[1]
        cmd.x2 = v[2]
        cmd.y2 = v[3]
        Some(Cmd(cmd))
      }
    }
  } else if verb == "scroll" {
    match parse_nums(tokens, 4) {
      None => Some(rejected(raw, "scroll needs X Y DX DY", index))
      Some(v) => {
        if !in_bounds(v[0], v[1], width, height) {
          return Some(rejected(raw, "scroll point outside screenshot", index))
        }
        let cmd = Command::new("scroll", raw, index)
        cmd.x = v[0]
        cmd.y = v[1]
        cmd.dx = v[2]
        cmd.dy = v[3]
        Some(Cmd(cmd))
      }
    }
  } else if verb == "inspect" {
    match parse_nums(tokens, 4) {
      None => Some(rejected(raw, "inspect needs X Y W H", index))
      Some(v) => {
        if v[2] <= 0 || v[3] <= 0 {
          return Some(rejected(raw, "inspect needs positive W H", index))
        }
        let cmd = Command::new("inspect", raw, index)
        cmd.x = v[0]
        cmd.y = v[1]
        cmd.w = v[2]
        cmd.h = v[3]
        Some(Cmd(cmd))
      }
    }
  } else if verb == "copy" {
    match parse_nums(tokens, 4) {
      None => Some(rejected(raw, "copy needs X Y W H", index))
      Some(v) => {
        if v[2] < min_copy_px || v[3] < min_copy_px {
          return Some(
            rejected(
              raw,
              "copy needs W and H of at least \{min_copy_px}",
              index,
            ),
          )
        }
        if !in_bounds(v[0], v[1], width, height) {
          return Some(
            rejected(raw, "copy region starts outside screenshot", index),
          )
        }
        let cmd = Command::new("copy", raw, index)
        cmd.x = v[0]
        cmd.y = v[1]
        cmd.w = v[2]
        cmd.h = v[3]
        Some(Cmd(cmd))
      }
    }
  } else if verb == "press" {
    if tokens.length() == 0 {
      Some(rejected(raw, "press needs KEY[+KEY]", index))
    } else {
      let combo = if rest.contains("+") {
        parse_combo(rest.replace_all(old=" ", new=""))
      } else {
        parse_combo(tokens[0])
      }
      match combo {
        None => Some(rejected(raw, "unknown key in '\{rest}'", index))
        Some(keys) => {
          let cmd = Command::new("press", raw, index)
          cmd.keys = keys
          Some(Cmd(cmd))
        }
      }
    }
  } else if verb == "hold" || verb == "release" {
    if tokens.length() == 0 {
      Some(rejected(raw, "\{verb} needs KEY", index))
    } else if tokens[0].to_lower() == "mouse" {
      let button = if tokens.length() > 1 {
        tokens[1].to_lower()
      } else {
        "left"
      }
      if button != "left" && button != "right" && button != "middle" {
        return Some(rejected(raw, "unknown mouse button '\{tokens[1]}'", index))
      }
      let cmd = Command::new(verb, raw, index)
      cmd.key = "mouse"
      cmd.button = button
      cmd.modifier = false
      Some(Cmd(cmd))
    } else {
      match normalize_key(tokens[0]) {
        None =>
          if verb == "release" && tokens[0].to_lower() == "all" {
            let cmd = Command::new("release", raw, index)
            cmd.key = "all"
            Some(Cmd(cmd))
          } else {
            Some(rejected(raw, "unknown key '\{tokens[0]}'", index))
          }
        Some(key) => {
          let cmd = Command::new(verb, raw, index)
          cmd.key = key
          cmd.modifier = is_modifier(key)
          Some(Cmd(cmd))
        }
      }
    }
  } else if verb == "wait" {
    match parse_nums(tokens, 1) {
      None => Some(rejected(raw, "wait needs MS", index))
      Some(v) => {
        if v[0] < 0 || v[0] > max_wait_ms {
          return Some(rejected(raw, "wait must be 0-\{max_wait_ms} ms", index))
        }
        let cmd = Command::new("wait", raw, index)
        cmd.ms = v[0]
        Some(Cmd(cmd))
      }
    }
  } else if verb == "task" {
    let words = split_words(rest)
    let sub = if words.length() > 0 { words[0].to_lower() } else { "" }
    // Everything after the subcommand word (spaces preserved).
    let sub_end = match rest.find_by(is_ws) {
      Some(i) => i
      None => rest.length()
    }
    let tail = if sub_end < rest.length() {
      trim_str(rest.substring(start=sub_end))
    } else {
      ""
    }
    if sub == "add" {
      if unterminated_quote(tail) {
        return Some(rejected(raw, "unterminated quoted string", index))
      }
      let text = unquote_text(tail)
      if trim_str(text).is_empty() {
        return Some(rejected(raw, "task add needs text", index))
      }
      let cmd = Command::new("task", raw, index)
      cmd.op = "add"
      cmd.text = text
      Some(Cmd(cmd))
    } else if sub == "activate" || sub == "done" {
      let tid = strip_trailing_chars(
        trim_str(strip_trailing_chars(tail, "\"")),
        "\"",
      )
      let tid_clean = trim_str(tid.to_string())
      let tchars = tid_clean.to_array()
      let mut digits_ok = tchars.length() >= 1 && tchars.length() <= 18
      for c in tchars {
        if !is_ascii_digit(c) {
          digits_ok = false
        }
      }
      if !digits_ok {
        return Some(rejected(raw, "task \{sub} needs a numeric ID", index))
      }
      let id = @string.parse_int(tid_clean) catch { _ => 0 }
      let cmd = Command::new("task", raw, index)
      cmd.op = sub
      cmd.id = id
      Some(Cmd(cmd))
    } else {
      Some(rejected(raw, "task needs add|activate|done", index))
    }
  } else {
    None
  }
}

///|
pub fn grid_to_px(value : Int32, size : Int32) -> Int32 {
  let v = if value < 0 {
    0
  } else if value > grid_size - 1 {
    grid_size - 1
  } else {
    value
  }
  let px = (v.to_double() / grid_size.to_double() * size.to_double()).to_int()
  if px < 0 {
    0
  } else if px > size - 1 {
    size - 1
  } else {
    px
  }
}

///|
pub fn grid_len_to_px(value : Int32, size : Int32) -> Int32 {
  let v = if value < 0 {
    0
  } else if value > grid_size {
    grid_size
  } else {
    value
  }
  let px = (v.to_double() / grid_size.to_double() * size.to_double())
    .round()
    .to_int()
  if px < 1 {
    1
  } else {
    px
  }
}

///|
pub fn format_command(cmd : Command) -> String {
  match cmd.verb {
    "move" | "double" => "\{cmd.verb} \{cmd.x} \{cmd.y}"
    "click" => {
      let tail = if cmd.count > 1 {
        " \{cmd.button} x\{cmd.count}"
      } else {
        " \{cmd.button}"
      }
      "click \{cmd.x} \{cmd.y}\{tail}"
    }
    "drag" => "drag \{cmd.x1} \{cmd.y1} \{cmd.x2} \{cmd.y2}"
    "scroll" => "scroll \{cmd.x} \{cmd.y} \{cmd.dx} \{cmd.dy}"
    "inspect" | "copy" | "highlight" =>
      "\{cmd.verb} \{cmd.x} \{cmd.y} \{cmd.w} \{cmd.h}"
    "point_at" => {
      let label = if cmd.label.is_empty() {
        ""
      } else {
        " " + quote_text(cmd.label)
      }
      "point \{cmd.x} \{cmd.y}\{label}"
    }
    _ => cmd.raw
  }
}

///|
/// Convert a command written on the 0-1000 grid to frame pixels.
pub fn grid_to_frame(cmd : Command, width : Int32, height : Int32) -> Parsed {
  let out = Command::new(cmd.verb, cmd.raw, cmd.index)
  out.text = cmd.text
  out.w = cmd.w
  out.h = cmd.h
  out.x1 = cmd.x1
  out.y1 = cmd.y1
  out.x2 = cmd.x2
  out.y2 = cmd.y2
  out.dx = cmd.dx
  out.dy = cmd.dy
  out.button = cmd.button
  out.count = cmd.count
  out.key = cmd.key
  out.keys = cmd.keys
  out.modifier = cmd.modifier
  out.ms = cmd.ms
  out.id = cmd.id
  out.label = cmd.label
  out.op = cmd.op
  match cmd.verb {
    "move"
    | "double"
    | "click"
    | "scroll"
    | "point_at"
    | "inspect"
    | "copy"
    | "highlight" => {
      out.x = grid_to_px(cmd.x, width)
      out.y = grid_to_px(cmd.y, height)
      if cmd.verb == "inspect" || cmd.verb == "copy" || cmd.verb == "highlight" {
        out.w = grid_len_to_px(cmd.w, width)
        out.h = grid_len_to_px(cmd.h, height)
      }
      out.raw = format_command(out)
      Cmd(out)
    }
    "drag" => {
      out.x1 = grid_to_px(cmd.x1, width)
      out.y1 = grid_to_px(cmd.y1, height)
      out.x2 = grid_to_px(cmd.x2, width)
      out.y2 = grid_to_px(cmd.y2, height)
      out.raw = format_command(out)
      Cmd(out)
    }
    _ => Cmd(out)
  }
}

///|
/// Model id convention: DeepSeek Flash plans on the 0-1000 grid.
pub fn model_space(model : String) -> String {
  let m = model.to_lower()
  if m.contains("gemini") ||
    m.starts_with("qwen3-vl") ||
    m.starts_with("qwen3.5") ||
    m.starts_with("holo") ||
    m.contains("/qwen3-vl") ||
    m.contains("/qwen3.5") ||
    m.contains("/holo") {
    norm1000_space
  } else if m.contains("deepseek") {
    norm1000_space
  } else {
    pixels_space
  }
}

///|
pub fn coordinate_space(provider_space : String, override : String) -> String {
  if !override.is_empty() && override != "auto" {
    override
  } else if provider_space == norm1000_space {
    norm1000_space
  } else {
    pixels_space
  }
}

///|
/// Feed streamed text; get complete, validated commands back immediately.
pub struct LineParser {
  width : Int32
  height : Int32
  mut buffer : String
  mut count : Int32
  mut in_fence : Bool
  prose : Array[String]
  space : String
}

///|
pub fn LineParser::new(
  width : Int32,
  height : Int32,
  space : String,
) -> LineParser? {
  if space != pixels_space && space != norm1000_space {
    return None
  }
  if space == norm1000_space && !(width > 0 && height > 0) {
    return None
  }
  Some({
    width,
    height,
    buffer: "",
    count: 0,
    in_fence: false,
    prose: [],
    space,
  })
}

///|
fn LineParser::process_line(self : LineParser, line : String) -> Array[Parsed] {
  let stripped = trim_str(line)
  let mut effective = line
  if stripped.has_prefix("```") {
    self.in_fence = !self.in_fence
    let mut k = 0
    let cs = stripped.to_array()
    while k < cs.length() && cs[k] == '`' {
      k += 1
    }
    let sb = StringBuilder()
    for j in k..<cs.length() {
      sb.write_char(cs[j])
    }
    let rest = trim_str(sb.to_string())
    if rest.is_empty() {
      return []
    }
    // ```text -> language tag, ignore; ```click 1 2``` -> command
    let mut tag_like = true
    for c in rest.to_array() {
      if !(is_ascii_alnum(c) || c == '_' || c == '-') {
        tag_like = false
      }
    }
    if tag_like && !is_known_verb(rest.to_lower()) {
      return []
    }
    effective = rest
  }
  let p = if self.space == norm1000_space {
    match
      parse_line(effective, grid_size + 1, grid_size + 1, self.count, false) {
      Some(Cmd(c)) => Some(grid_to_frame(c, self.width, self.height))
      Some(Rej(r)) => Some(Rej(r))
      None => None
    }
  } else {
    parse_line(effective, self.width, self.height, self.count, false)
  }
  match p {
    None => {
      if !stripped.is_empty() {
        self.prose.push(stripped)
      }
      []
    }
    Some(parsed) => {
      self.count += 1
      [parsed]
    }
  }
}

///|
pub fn LineParser::feed(self : LineParser, chunk : String) -> Array[Parsed] {
  self.buffer = self.buffer + chunk
  let out : Array[Parsed] = []
  while self.buffer.find("\n") is Some(i) {
    let line = self.buffer.substring(start=0, end=i)
    self.buffer = self.buffer.substring(start=i + 1)
    for p in self.process_line(line) {
      out.push(p)
    }
  }
  out
}

///|
pub fn LineParser::flush(self : LineParser) -> Array[Parsed] {
  let line = self.buffer
  self.buffer = ""
  if trim_str(line).is_empty() {
    []
  } else {
    self.process_line(line)
  }
}

///|
pub fn parse_all(
  text : String,
  width : Int32,
  height : Int32,
  space : String,
) -> Array[Parsed] {
  match LineParser::new(width, height, space) {
    None => []
    Some(p) => {
      let out = p.feed(text)
      for x in p.flush() {
        out.push(x)
      }
      out
    }
  }
}

///|
pub fn describe_command(cmd : Command) -> String {
  cmd.raw
}

///|
/// Raw source line of a parsed command (for host integrations such as kb-agent).
pub fn command_raw(cmd : Command) -> String {
  cmd.raw
}

///|
/// Command verb, e.g. "scroll", "click", "type", "done".
pub fn command_verb(cmd : Command) -> String {
  cmd.verb
}

///|
/// Text payload of commands that carry text (type, say, done, note, open).
pub fn command_text(cmd : Command) -> String {
  cmd.text
}
