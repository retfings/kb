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
