///|
/// URL rules for `open`. No DNS, network calls or application lookup.
/// Ported from freefall/open_links.py (uses the full IANA TLD list).
pub let link_refused : String = "open_scheme_refused: use an HTTP or HTTPS link or a mailto draft"

///|
pub let link_invalid : String = "open_invalid_url: check the address and encode spaces as %20"

///|
fn is_ascii_alpha(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
fn is_ascii_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_ascii_alnum(c : Char) -> Bool {
  is_ascii_alpha(c) || is_ascii_digit(c)
}

///|
fn has_scheme(name : String) -> Bool {
  let chars = name.to_array()
  if chars.length() == 0 || !is_ascii_alpha(chars[0]) {
    return false
  }
  let mut i = 1
  while i < chars.length() {
    let c = chars[i]
    if c == ':' {
      return true
    }
    if !(is_ascii_alnum(c) || c == '+' || c == '.' || c == '-') {
      return false
    }
    i += 1
  }
  false
}

///|
fn scheme_of(name : String) -> String {
  let chars = name.to_array()
  let sb = StringBuilder()
  let mut i = 0
  while i < chars.length() && chars[i] != ':' {
    sb.write_char(chars[i])
    i += 1
  }
  sb.to_string().to_lower()
}

///|
fn valid_domain(domain : String) -> Bool {
  if domain.length() == 0 || domain.length() > 253 {
    return false
  }
  let parts = domain.split(".").to_array()
  if parts.length() < 2 {
    return false
  }
  for p in parts {
    let s = p.to_owned()
    if s.length() == 0 || s.length() > 63 {
      return false
    }
    let cs = s.to_array()
    if !is_ascii_alnum(cs[0]) || !is_ascii_alnum(cs[cs.length() - 1]) {
      return false
    }
    for c in cs {
      if !(is_ascii_alnum(c) || c == '-') {
        return false
      }
    }
  }
  let tld = parts[parts.length() - 1].to_owned().to_lower()
  if tld.length() < 2 || tld.length() > 63 {
    return false
  }
  for c in tld.to_array() {
    if !(c >= 'a' && c <= 'z') {
      return false
    }
  }
  true
}

///|
fn all_digits(s : String) -> Bool {
  if s.is_empty() {
    return false
  }
  for c in s.to_array() {
    if !is_ascii_digit(c) {
      return false
    }
  }
  true
}

///|
/// Recognize explicit schemes even when invalid, so the planner never retries them.
/// A bare name becomes an https link only when it parses as a host whose
/// top-level domain is real (IANA root zone): "budget.csv" or "Notes" stay
/// names for the client to resolve as an app or folder.
pub fn instant_link(name : String) -> String? {
  let host = match name.find_by(c => c == '/' || c == '#' || c == '?') {
    Some(i) => name.substring(start=0, end=i)
    None => name
  }
  let (domain, port) = match host.find(":") {
    Some(i) => (host.substring(start=0, end=i), host.substring(start=i + 1))
    None => (host, "")
  }
  let dl = domain.to_lower()
  let mut dot_count = 0
  for c in domain.to_array() {
    if c == '.' {
      dot_count += 1
    }
  }
  let mut local = (
      dl.has_prefix("com.") ||
      dl.has_prefix("org.") ||
      dl.has_prefix("net.") ||
      dl.has_prefix("io.")
    ) &&
    dot_count >= 2
  if !local {
    for suffix in [".app", ".exe", ".txt", ".md", ".pdf", ".docx", ".xlsx"] {
      if dl.has_suffix(suffix) {
        local = true
      }
    }
  }
  let tld = match domain.rev_find(".") {
    Some(i) => domain.substring(start=i + 1).to_lower()
    None => ""
  }
  let real = is_tld(tld)
  if !local &&
    real &&
    valid_domain(domain) &&
    (port.is_empty() || all_digits(port)) {
    return Some("https://" + name)
  }
  if has_scheme(name) {
    Some(name)
  } else {
    None
  }
}

///|
fn is_printable_text(s : String) -> Bool {
  for c in s.to_array() {
    let n = c.to_int()
    if n < 32 || n == 127 {
      return false
    }
  }
  true
}

///|
fn valid_percent_encoding(s : String) -> Bool {
  let cs = s.to_array()
  let mut i = 0
  while i < cs.length() {
    if cs[i] == '%' {
      if i + 2 >= cs.length() {
        return false
      }
      let a = cs[i + 1]
      let b = cs[i + 2]
      let hex = c => {
        is_ascii_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
      }
      if !(hex(a) && hex(b)) {
        return false
      }
      i += 3
    } else {
      i += 1
    }
  }
  true
}

///|
fn percent_decode(s : String) -> String {
  let cs = s.to_array()
  let out = StringBuilder()
  let hex_val = c => {
    if c >= '0' && c <= '9' {
      c.to_int() - '0'.to_int()
    } else if c >= 'a' && c <= 'f' {
      c.to_int() - 'a'.to_int() + 10
    } else {
      c.to_int() - 'A'.to_int() + 10
    }
  }
  let mut i = 0
  while i < cs.length() {
    if cs[i] == '%' && i + 2 < cs.length() {
      let v = hex_val(cs[i + 1]) * 16 + hex_val(cs[i + 2])
      out.write_char(Char::from_int(v))
      i += 3
    } else {
      out.write_char(cs[i])
      i += 1
    }
  }
  out.to_string()
}

///|
fn valid_mail_addr(addr : String) -> Bool {
  let at = match addr.find("@") {
    Some(i) => i
    None => return false
  }
  let local = addr.substring(start=0, end=at)
  let domain = addr.substring(start=at + 1)
  if local.is_empty() || domain.is_empty() {
    return false
  }
  for c in local.to_array() {
    if c == '@' ||
      c == '/' ||
      c == ':' ||
      c == ',' ||
      c == ';' ||
      c == '?' ||
      c == '&' ||
      c == '%' ||
      c == ' ' {
      return false
    }
  }
  for c in domain.to_array() {
    if !(is_ascii_alnum(c) || c == '.' || c == '-' || c == '_') {
      return false
    }
  }
  true
}

///|
fn valid_mailto(name : String) -> Bool {
  let rest = name.substring(start=7)
  if rest.has_prefix("//") || rest.contains("#") {
    return false
  }
  let (path, query) = match rest.find("?") {
    Some(i) => (rest.substring(start=0, end=i), rest.substring(start=i + 1))
    None => (rest, "")
  }
  if !valid_mail_addr(path) {
    return false
  }
  if !query.is_empty() {
    for field in query.split("&").to_array() {
      let f = field.to_owned()
      let eq = match f.find("=") {
        Some(i) => i
        None => return false
      }
      let key = f.substring(start=0, end=eq).to_lower()
      if key != "subject" && key != "body" {
        return false
      }
    }
  }
  true
}

///|
fn valid_http(name : String) -> Bool {
  let colon = name.find("://")
  let rest = match colon {
    Some(i) => name.substring(start=i + 3)
    None => return false
  }
  let slash = match rest.find_by(c => c == '/' || c == '?' || c == '#') {
    Some(i) => i
    None => rest.length()
  }
  let netloc = rest.substring(start=0, end=slash)
  if netloc.is_empty() || netloc.contains("@") || netloc.contains("%") {
    return false
  }
  let (host, port) = match netloc.find(":") {
    Some(i) => (netloc.substring(start=0, end=i), netloc.substring(start=i + 1))
    None => (netloc, "")
  }
  if host.is_empty() {
    return false
  }
  if netloc.find(":") is Some(_) {
    if port.is_empty() || !all_digits(port) {
      return false
    }
    let p = @string.parse_int(port) catch { _ => -1 }
    if p <= 0 {
      return false
    }
  }
  true
}

///|
/// Plain app and folder names are resolved by the client as before.
pub fn link_error(name : String) -> String? {
  let n = name.trim().to_owned()
  if !has_scheme(n) {
    return None
  }
  let scheme = scheme_of(n)
  if scheme != "http" && scheme != "https" && scheme != "mailto" {
    return Some(link_refused)
  }
  if n.contains_any(chars=" \t\r\n\\\"<>") || !valid_percent_encoding(n) {
    return Some(link_invalid)
  }
  if !is_printable_text(percent_decode(n)) {
    return Some(link_invalid)
  }
  if scheme == "mailto" {
    if !valid_mailto(n) {
      return Some(link_invalid)
    }
  } else if !valid_http(n) {
    return Some(link_invalid)
  }
  None
}
