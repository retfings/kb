///|
/// Small string helpers shared by the parser, instant commands and safety rules.
pub fn is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\u{00a0}'
}

///|
pub fn trim_str(s : String) -> String {
  let cs = s.to_array()
  let mut a = 0
  let mut b = cs.length()
  while a < b && is_ws(cs[a]) {
    a += 1
  }
  while b > a && is_ws(cs[b - 1]) {
    b -= 1
  }
  let sb = StringBuilder()
  for i in a..<b {
    sb.write_char(cs[i])
  }
  sb.to_string()
}

///|
fn chars_range_string(cs : Array[Char], start : Int32, end : Int32) -> String {
  let sb = StringBuilder()
  for i in start..<end {
    sb.write_char(cs[i])
  }
  sb.to_string()
}

///|
/// Split on whitespace and commas (for coordinate command tokens).
pub fn split_tokens(s : String) -> Array[String] {
  let cs = s.to_array()
  let out : Array[String] = []
  let mut i = 0
  while i < cs.length() {
    while i < cs.length() && (is_ws(cs[i]) || cs[i] == ',') {
      i += 1
    }
    let start = i
    while i < cs.length() && !(is_ws(cs[i]) || cs[i] == ',') {
      i += 1
    }
    if i > start {
      out.push(chars_range_string(cs, start, i))
    }
  }
  out
}

///|
/// Split on whitespace only.
pub fn split_words(s : String) -> Array[String] {
  let cs = s.to_array()
  let out : Array[String] = []
  let mut i = 0
  while i < cs.length() {
    while i < cs.length() && is_ws(cs[i]) {
      i += 1
    }
    let start = i
    while i < cs.length() && !is_ws(cs[i]) {
      i += 1
    }
    if i > start {
      out.push(chars_range_string(cs, start, i))
    }
  }
  out
}

///|
/// Matches `-?\d+(\.\d+)?`.
pub fn is_num_token(s : String) -> Bool {
  let cs = s.to_array()
  if cs.length() == 0 {
    return false
  }
  let mut i = 0
  if cs[i] == '-' {
    i += 1
  }
  let digits = i
  while i < cs.length() && is_ascii_digit(cs[i]) {
    i += 1
  }
  if i == digits {
    return false
  }
  if i == cs.length() {
    return true
  }
  if cs[i] != '.' {
    return false
  }
  i += 1
  let frac = i
  while i < cs.length() && is_ascii_digit(cs[i]) {
    i += 1
  }
  i > frac && i == cs.length()
}

///|
/// Parse a number token and round to an Int, or None when invalid/out of int32 range.
pub fn parse_num_token(s : String) -> Int32? {
  if !is_num_token(s) {
    return None
  }
  let neg = s.has_prefix("-")
  let body = if neg { s.substring(start=1) } else { s }
  let (int_part, frac_part) = match body.find(".") {
    Some(i) => (body.substring(start=0, end=i), body.substring(start=i + 1))
    None => (body, "")
  }
  let mut v = 0.0
  for c in int_part.to_array() {
    v = v * 10.0 + (c.to_int() - '0'.to_int()).to_double()
  }
  let mut scale = 1.0
  for c in frac_part.to_array() {
    scale = scale * 10.0
    v = v + (c.to_int() - '0'.to_int()).to_double() / scale
  }
  if neg {
    v = -v
  }
  if v < -2147483648.0 || v > 2147483647.0 {
    return None
  }
  // Python round(): half to even. Implement it for exact .5 cases.
  let fl = v.floor()
  let frac = v - fl
  let rounded = if frac > 0.5 {
    fl + 1.0
  } else if frac < 0.5 {
    fl
  } else {
    let half = fl / 2.0
    if half == half.floor() {
      fl
    } else {
      fl + 1.0
    }
  }
  Some(rounded.to_int())
}

///|
pub fn starts_like_num(s : String) -> Bool {
  let cs = s.to_array()
  if cs.length() == 0 {
    return false
  }
  let mut i = 0
  if cs[i] == '-' {
    i += 1
  }
  i < cs.length() && is_ascii_digit(cs[i])
}

///|
/// True when `text` opens a quote (`"` or `'`) that never closes (a cut-off line).
pub fn unterminated_quote(text : String) -> Bool {
  let s = trim_str(text)
  let cs = s.to_array()
  if cs.length() == 0 || (cs[0] != '"' && cs[0] != '\'') {
    return false
  }
  let q = cs[0]
  let mut i = 1
  while i < cs.length() {
    if cs[i] == '\\' {
      i += 2
      continue
    }
    if cs[i] == q {
      return false
    }
    i += 1
  }
  true
}

///|
/// Unquote a string the way freefall's `_unquote` does.
pub fn unquote_text(text : String) -> String {
  let s = trim_str(text)
  let before = s.to_array()
  if before.length() >= 2 &&
    before[0] == before[before.length() - 1] &&
    (before[0] == '"' || before[0] == '\'') {
    let cs : Array[Char] = []
    for i in 1..<(before.length() - 1) {
      cs.push(before[i])
    }
    let out = StringBuilder()
    let mut i = 0
    while i < cs.length() {
      if cs[i] == '\\' && i + 1 < cs.length() {
        let n = cs[i + 1]
        if n == 'n' {
          out.write_char('\n')
        } else if n == 't' {
          out.write_char('\t')
        } else if n == '"' {
          out.write_char('"')
        } else if n == '\'' {
          out.write_char('\'')
        } else if n == '\\' {
          out.write_char('\\')
        } else {
          out.write_char('\\')
          out.write_char(n)
        }
        i += 2
      } else {
        out.write_char(cs[i])
        i += 1
      }
    }
    out.to_string()
  } else {
    // Remove any surrounding whitespace only.
    trim_str(s)
  }
}

///|
/// Double-quoted, with the escapes `unquote_text` reads.
pub fn quote_text(text : String) -> String {
  let out = StringBuilder()
  out.write_char('"')
  for c in text.to_array() {
    if c == '\\' {
      out.write_string("\\\\")
    } else if c == '"' {
      out.write_string("\\\"")
    } else if c == '\n' {
      out.write_string("\\n")
    } else if c == '\t' {
      out.write_string("\\t")
    } else {
      out.write_char(c)
    }
  }
  out.write_char('"')
  out.to_string()
}

///|
pub fn is_printable_str(s : String) -> Bool {
  for c in s.to_array() {
    let n = c.to_int()
    if n < 32 || n == 127 {
      return false
    }
  }
  true
}

///|
pub fn collapse_ws(s : String) -> String {
  let words = split_words(s)
  let sb = StringBuilder()
  let mut first = true
  for w in words {
    if !first {
      sb.write_char(' ')
    }
    first = false
    sb.write_string(w)
  }
  sb.to_string()
}

///|
pub fn strip_trailing_chars(s : String, chars : String) -> String {
  let cs = s.to_array()
  let set = chars.to_array()
  let mut b = cs.length()
  while b > 0 && set.contains(cs[b - 1]) {
    b -= 1
  }
  chars_range_string(cs, 0, b)
}

///|
pub fn strip_prefix_ci(s : String, prefix : String) -> String? {
  if s.length() >= prefix.length() &&
    s.substring(start=0, end=prefix.length()).to_lower() == prefix.to_lower() {
    Some(s.substring(start=prefix.length()))
  } else {
    None
  }
}

///|
pub fn strip_suffix_ci(s : String, suffix : String) -> String? {
  if s.length() >= suffix.length() &&
    s.substring(start=s.length() - suffix.length()).to_lower() ==
    suffix.to_lower() {
    Some(s.substring(start=0, end=s.length() - suffix.length()))
  } else {
    None
  }
}

///|
/// Pad `s` on the left with spaces to `width` (at least one space between columns).
pub fn pad_left(s : String, width : Int32) -> String {
  let len = s.length()
  let sb = StringBuilder()
  if len < width {
    for _ in 0..<(width - len) {
      sb.write_char(' ')
    }
  }
  sb.write_string(s)
  sb.to_string()
}

///|
pub fn pad_right(s : String, width : Int32) -> String {
  let len = s.length()
  let sb = StringBuilder()
  sb.write_string(s)
  if len < width {
    for _ in 0..<(width - len) {
      sb.write_char(' ')
    }
  }
  sb.to_string()
}

///|
pub fn round0(x : Double) -> String {
  let r = if x >= 0.0 { (x + 0.5).floor() } else { -(-x + 0.5).floor() }
  let v = r.to_int()
  v.to_string()
}

///|
pub fn fmt1(x : Double) -> String {
  let tenths = (x * 10.0 + 0.5).floor().to_int()
  "\{tenths / 10}.\{tenths % 10}"
}

///|
pub fn fmt2(x : Double) -> String {
  let hundredths = (x * 100.0 + 0.5).floor().to_int()
  let frac = hundredths % 100
  let s = frac.to_string()
  let frac_s = if frac < 10 { "0" + s } else { s }
  "\{hundredths / 100}.\{frac_s}"
}

///|
pub fn str_contains_one_of(s : String, items : Array[String]) -> Bool {
  for item in items {
    if s.contains(item) {
      return true
    }
  }
  false
}

///|
pub fn remove_prefix_ci(s : String, prefix : String) -> String {
  match strip_prefix_ci(s, prefix) {
    Some(rest) => rest
    None => s
  }
}
