///|
fn is_browser_name(app : String) -> Bool {
  let mut name = trim_str(app).to_lower()
  if name.has_suffix(".exe") {
    name = name.substring(start=0, end=name.length() - 4)
  }
  name = trim_str(name)
  for
    n in [
      "chrome", "msedge", "edge", "arc", "orion", "zen", "zen browser", "duckduckgo",
      "librewolf", "tor browser", "mullvad browser", "waterfox", "floorp", "vivaldi",
      "sigmaos", "dia", "comet", "thorium", "yandex", "whale", "naver whale", "epiphany",
      "gnome web", "konqueror",
    ] {
    if name == n {
      return true
    }
  }
  for
    fam in [
      "google chrome", "chromium", "microsoft edge", "mozilla firefox", "firefox",
      "safari", "brave", "opera",
    ] {
    if name == fam || name.has_prefix(fam + " ") {
      return true
    }
  }
  false
}

///|
fn shortcut_keys(name : String, platform : String) -> Array[String] {
  let mac = platform != "windows" && platform != "linux"
  if name == "back" {
    if mac {
      ["cmd", "["]
    } else {
      ["alt", "left"]
    }
  } else if name == "forward" {
    if mac {
      ["cmd", "]"]
    } else {
      ["alt", "right"]
    }
  } else {
    let key = match name {
      "find" => "f"
      "reload" => "r"
      "new_tab" => "t"
      _ => "z"
    }
    if mac {
      ["cmd", key]
    } else {
      ["control", key]
    }
  }
}

///|
fn shortcut_phrase(low : String) -> String? {
  match low {
    "find"
    | "find on page"
    | "find in page"
    | "find on this page"
    | "find in this page"
    | "find the page"
    | "open find"
    | "open find bar"
    | "show find"
    | "show find bar"
    | "open the find"
    | "open the find bar"
    | "show the find"
    | "show the find bar"
    | "search on page"
    | "search the page"
    | "search this page"
    | "buscar en la página"
    | "buscar en esta página"
    | "abre la barra de búsqueda"
    | "abre barra de búsqueda" => Some("find")
    "back"
    | "go back"
    | "go back a page"
    | "atrás"
    | "ir atrás"
    | "vuelve atrás"
    | "volver"
    | "volver atrás"
    | "regresar" => Some("back")
    "go forward" | "forward" | "adelante" | "ir adelante" | "avanzar" =>
      Some("forward")
    "reload"
    | "refresh"
    | "reload the page"
    | "reload this page"
    | "refresh the page"
    | "refresh this page"
    | "recarga"
    | "recargar"
    | "recarga la página"
    | "recargar la página"
    | "actualiza"
    | "actualizar"
    | "actualiza esta página"
    | "actualizar la página" => Some("reload")
    "new tab"
    | "new tab"
    | "open new tab"
    | "open a new tab"
    | "nueva pestaña"
    | "abre nueva pestaña"
    | "abre una nueva pestaña" => Some("new_tab")
    "undo"
    | "undo that"
    | "undo it"
    | "undo this"
    | "deshacer"
    | "deshace"
    | "deshacer eso" => Some("undo")
    _ => None
  }
}

///|
fn is_browser_only(name : String) -> Bool {
  name == "find" ||
  name == "back" ||
  name == "forward" ||
  name == "reload" ||
  name == "new_tab"
}

///|
fn quoted_inner(s : String) -> String? {
  let t = trim_str(s)
  let cs = t.to_array()
  if cs.length() >= 2 {
    if cs[0] == '"' && cs[cs.length() - 1] == '"' {
      return Some(t.substring(start=1, end=t.length() - 1))
    }
    if cs[0] == '\'' && cs[cs.length() - 1] == '\'' {
      return Some(t.substring(start=1, end=t.length() - 1))
    }
    if cs[0] == '“' && cs[cs.length() - 1] == '”' {
      return Some(t.substring(start=1, end=t.length() - 1))
    }
  }
  None
}

///|
fn starts_with_ci(s : String, prefix : String) -> Bool {
  s.length() >= prefix.length() &&
  s.substring(start=0, end=prefix.length()).to_lower() == prefix.to_lower()
}

///|
fn strip_polite(text : String) -> String {
  let mut s = trim_str(text)
  let mut changed = true
  while changed {
    changed = false
    for
      p in [
        "please ", "hey freefall, ", "hey freefall ", "freefall, ", "freefall ",
        "can you ", "could you ",
      ] {
      if starts_with_ci(s, p) {
        s = trim_str(s.substring(start=p.length()))
        changed = true
      }
    }
  }
  s
}

///|
fn strip_please_suffix(text : String) -> String {
  let mut s = trim_str(text)
  let mut changed = true
  while changed {
    changed = false
    let mut end = s.length()
    while end > 0 &&
          (
            s.substring(start=end - 1, end~) == "." ||
            s.substring(start=end - 1, end~) == "!"
          ) {
      end -= 1
    }
    let trimmed = s.substring(start=0, end~)
    if starts_with_ci(trimmed, "please ") {
      s = trim_str(trimmed.substring(start=7))
      changed = true
    } else if trimmed.to_lower() == "please" {
      s = ""
      changed = true
    } else if trimmed.length() > 7 &&
      trimmed.substring(start=trimmed.length() - 7).to_lower() == " please" {
      s = trim_str(trimmed.substring(start=0, end=trimmed.length() - 7))
      if s.has_suffix(",") {
        s = trim_str(s.substring(start=0, end=s.length() - 1))
      }
      changed = true
    }
  }
  s
}

///|
fn has_any_quote(s : String) -> Bool {
  for c in s.to_array() {
    if c == '"' ||
      c == '\'' ||
      c == '“' ||
      c == '”' ||
      c == '‘' ||
      c == '’' ||
      c == '«' ||
      c == '»' {
      return true
    }
  }
  false
}

///|
fn is_tasky(s : String) -> Bool {
  for c in s.to_array() {
    if c == ',' || c == ';' || c == ':' || c == '!' || c == '?' {
      return true
    }
  }
  for
    w in [
      "and", "then", "in", "into", "on", "onto", "to", "with", "for", "from", "at",
      "about", "after", "before", "until", "so", "that", "which", "if",
    ] {
    if has_word(s, w) {
      return true
    }
  }
  false
}

///|
fn has_word(low : String, word : String) -> Bool {
  let cs = low.to_array()
  let ws = word.to_array()
  let n = cs.length()
  let m = ws.length()
  if m == 0 || m > n {
    return false
  }
  let is_word_char = c => is_ascii_alnum(c) || c == '_'
  let mut i = 0
  while i + m <= n {
    let mut eq = true
    for j in 0..<m {
      if cs[i + j] != ws[j] {
        eq = false
      }
    }
    if eq {
      let before = i == 0 || !is_word_char(cs[i - 1])
      let after = i + m == n || !is_word_char(cs[i + m])
      if before && after {
        return true
      }
    }
    i += 1
  }
  false
}

///|
fn starts_article(low : String) -> Bool {
  for w in ["a", "an", "the", "my", "some", "this", "that", "new"] {
    if low == w || low.has_prefix(w + " ") {
      return true
    }
  }
  false
}

///|
fn valid_open_name(name : String) -> Bool {
  for c in name.to_array() {
    let ok = is_ascii_alnum(c) ||
      c == ' ' ||
      c == '.' ||
      c == '\'' ||
      c == '&' ||
      c == '+' ||
      c == '~' ||
      c == '/' ||
      c == '-' ||
      c == '_' ||
      c.to_int() >= 128
    if !ok {
      return false
    }
  }
  true
}

///|
fn within_repeat_window(last : LastScroll?, now : Double) -> LastScroll? {
  match last {
    Some(ls) =>
      if now >= ls.t &&
        now - ls.t <= repeat_window_s &&
        (ls.dx != 0 || ls.dy != 0) {
        Some(ls)
      } else {
        None
      }
    None => None
  }
}
