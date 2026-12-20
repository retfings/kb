///|
fn base64_encode(bytes : Bytes) -> String {
  let table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  let chars = table.to_array()
  let out = StringBuilder()
  let n = bytes.length()
  let mut i = 0
  while i + 2 < n {
    let a = bytes[i].to_int()
    let b = bytes[i + 1].to_int()
    let c = bytes[i + 2].to_int()
    out.write_char(chars[a >> 2])
    out.write_char(chars[((a & 3) << 4) | (b >> 4)])
    out.write_char(chars[((b & 15) << 2) | (c >> 6)])
    out.write_char(chars[c & 63])
    i += 3
  }
  let rem = n - i
  if rem == 1 {
    let a = bytes[i].to_int()
    out.write_char(chars[a >> 2])
    out.write_char(chars[(a & 3) << 4])
    out.write_string("==")
  } else if rem == 2 {
    let a = bytes[i].to_int()
    let b = bytes[i + 1].to_int()
    out.write_char(chars[a >> 2])
    out.write_char(chars[((a & 3) << 4) | (b >> 4)])
    out.write_char(chars[(b & 15) << 2])
    out.write_char('=')
  }
  out.to_string()
}

///|
/// Redact the configured key and token-shaped strings from an error message.
fn redact_text(text : String, key : String?) -> String {
  let mut out = text
  match key {
    Some(k) =>
      if k.length() >= 4 {
        out = out.replace_all(old=k, new="[redacted]")
      }
    None => ()
  }
  // Scrub sk-... token shapes.
  let cs = out.to_array()
  let sb = StringBuilder()
  let mut i = 0
  while i < cs.length() {
    if i + 3 <= cs.length() &&
      cs[i] == 's' &&
      cs[i + 1] == 'k' &&
      cs[i + 2] == '-' {
      let mut j = i + 3
      while j < cs.length() &&
            (is_ascii_alnum(cs[j]) || cs[j] == '_' || cs[j] == '-') {
        j += 1
      }
      if j - (i + 3) >= 10 {
        sb.write_string("[redacted]")
        i = j
        continue
      }
    }
    sb.write_char(cs[i])
    i += 1
  }
  sb.to_string()
}

///|
/// Split "https://host[:port]/prefix" into (origin, path_prefix).
fn split_base_url(base_url : String) -> (String, String) {
  let b = trim_str(base_url)
  let scheme_end = match b.find("://") {
    Some(i) => i + 3
    None => 0
  }
  let cs = b.to_array()
  let mut i = scheme_end
  while i < cs.length() && cs[i] != '/' && cs[i] != '?' && cs[i] != '#' {
    i += 1
  }
  if i < cs.length() {
    let origin = b.substring(start=0, end=i)
    let mut path = trim_str(b.substring(start=i))
    while path.has_suffix("/") {
      path = trim_str(path.substring(start=0, end=path.length() - 1))
    }
    (origin, path)
  } else {
    (b, "")
  }
}

///|
fn error_text_from_body(body : String, key : String?) -> String {
  let parsed = @json.parse(body) catch { _ => Json::null() }
  let msg = match parsed {
    Json::Object(o) =>
      match o.get("error") {
        Some(Json::Object(eo)) =>
          match eo.get("message") {
            Some(Json::String(m)) => m
            _ =>
              match eo.get("type") {
                Some(Json::String(t)) => t
                _ => body
              }
          }
        Some(Json::String(s)) => s
        _ => body
      }
    _ => body
  }
  let clean = redact_text(msg, key)
  if clean.length() > 400 {
    clean.substring(start=0, end=400)
  } else {
    clean
  }
}

///|
fn parse_retry_after(v : String?) -> Double? {
  match v {
    None => None
    Some(s) =>
      try {
        let x = @string.parse_double(trim_str(s))
        if x >= 0.0 {
          Some(x)
        } else {
          None
        }
      } catch {
        _ => None
      }
  }
}

///|
fn chat_headers(key : String) -> Map[@http.CaseInsensitiveString, String] {
  {
    "content-type": "application/json",
    "authorization": "Bearer " + key,
    "user-agent": "kb/0.1",
  }
}
