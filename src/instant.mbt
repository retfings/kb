///|
/// Instant commands: a small grammar matched before any model call.
/// Ported from freefall/instant.py (English phrases and common shortcuts).
pub let repeat_window_s : Double = 15.0

///|
pub let notch_px : Int32 = 120

///|
pub let default_notches : Int32 = 3

///|
pub let max_notches : Int32 = 30

///|
pub let max_instant_open_chars : Int32 = 60

///|
pub let page_fraction : Double = 0.85

///|
pub let max_pages : Int32 = 10

///|
pub struct Intent {
  kind : String
  mut text : String
  mut keys : Array[String]
  mut dx : Int32
  mut dy : Int32
  mut button : String
  mut count : Int32
  mut scale : Double
  mut pages : Double
}

///|
fn intent(kind : String) -> Intent {
  {
    kind,
    text: "",
    keys: [],
    dx: 0,
    dy: 0,
    button: "left",
    count: 1,
    scale: 1.0,
    pages: 0.0,
  }
}

///|
pub struct LastScroll {
  t : Double
  dx : Int32
  dy : Int32
}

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
fn remove_word_prefix_ci(s : String, prefix : String) -> String {
  if starts_with_ci(s, prefix) {
    s.substring(start=prefix.length())
  } else {
    s
  }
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
fn strip_quotes_outer(s : String) -> String {
  let t = trim_str(s)
  if t.length() >= 2 {
    let first = t.substring(start=0, end=1)
    let last = t.substring(start=t.length() - 1)
    if (first == "\"" && last == "\"") || (first == "'" && last == "'") {
      return t.substring(start=1, end=t.length() - 1)
    }
  }
  t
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

///|
/// The instant command `text` asks for, or None (send it to the model).
pub fn instant_match(
  text : String,
  last_scroll : LastScroll?,
  now : Double,
  platform : String,
  app : String,
) -> Intent? {
  if text.contains("\n") || text.length() > max_type_chars + 16 {
    return None
  }
  let request = strip_please_suffix(strip_polite(text))
  // open <link>
  let req_words = split_words(request)
  if req_words.length() >= 2 && req_words[0].to_lower() == "open" {
    let rest_i = match request.find_by(is_ws) {
      Some(i) => i
      None => 0
    }
    let rest = trim_str(request.substring(start=rest_i))
    if !rest.is_empty() {
      let quoted = quoted_inner(rest)
      let no_ws = !trim_str(rest).to_array().any(c => is_ws(c))
      if quoted is Some(_) || no_ws {
        let candidate = match quoted {
          Some(q) => q
          None => rest
        }
        let mut link = instant_link(candidate)
        if quoted is None &&
          rest.has_suffix(".") &&
          !rest.contains("/") &&
          !rest.contains("#") &&
          !rest.contains("?") {
          let existing_https = match link {
            Some(l) => l.has_prefix("https://")
            None => false
          }
          if !existing_https {
            let retry = instant_link(
              rest.substring(start=0, end=rest.length() - 1),
            )
            match retry {
              Some(l) => if l.has_prefix("https://") { link = Some(l) }
              None => ()
            }
          }
        }
        match link {
          Some(l) => {
            let it = intent("open")
            it.text = l
            return Some(it)
          }
          None => ()
        }
      }
    }
  }
  // Normalize curly apostrophes, trim trailing sentence punctuation.
  let replaced = request.replace_all(old="’", new="'")
  let s = strip_trailing_chars(trim_str(replaced), " .!").to_string()
  let s = trim_str(s)
  if s.is_empty() {
    return None
  }
  let low = s.to_lower()
  let ws = split_words(s)
  if ws.length() == 0 {
    return None
  }
  let verb = ws[0].to_lower()
  let rest = if s.length() > ws[0].length() {
    trim_str(s.substring(start=ws[0].length()))
  } else {
    ""
  }
  let rest_low = rest.to_lower()
  if !has_any_quote(s) {
    match shortcut_phrase(low) {
      Some(name) => {
        if is_browser_only(name) && !is_browser_name(app) {
          return None
        }
        let it = intent("press")
        it.keys = shortcut_keys(name, platform)
        return Some(it)
      }
      None => ()
    }
  }
  if verb == "type" && !rest.is_empty() {
    let q = quoted_inner(rest)
    let body = match q {
      Some(b) => b
      None => {
        let body1 = rest
        if starts_article(rest_low) || is_tasky(rest_low) {
          return None
        }
        body1
      }
    }
    if body.is_empty() ||
      body.length() > max_type_chars ||
      body.contains("\n") ||
      !is_printable_str(body) {
      return None
    }
    let it = intent("type")
    it.text = body
    return Some(it)
  }
  if verb == "open" && !rest.is_empty() {
    let mut name = trim_str(rest)
    for p in ["the ", "my "] {
      if starts_with_ci(name, p) {
        name = trim_str(name.substring(start=p.length()))
      }
    }
    for suffix in [" app", " application", " folder"] {
      if name.length() >= suffix.length() &&
        name.substring(start=name.length() - suffix.length()).to_lower() ==
        suffix {
        name = trim_str(
          name.substring(start=0, end=name.length() - suffix.length()),
        )
      }
    }
    let name_low = name.to_lower()
    let blocked = [
      "tab", "window", "it", "this", "that", "up", "a new tab", "new tab",
    ]
    if name.is_empty() ||
      name.length() > max_instant_open_chars ||
      split_words(name).length() > 4 ||
      !valid_open_name(name) ||
      starts_article(name_low) ||
      is_tasky(name_low) ||
      blocked.contains(name_low) {
      return None
    }
    let it = intent("open")
    it.text = name
    return Some(it)
  }
  // scroll up/down [N]
  if ws[0].to_lower() == "scroll" && ws.length() >= 2 {
    let dir = ws[1].to_lower()
    if dir == "up" || dir == "down" {
      let sign = if dir == "down" { 1 } else { -1 }
      let mut k = 2
      let mut notches = default_notches
      let mut ok = true
      if k < ws.length() {
        if ws[k].to_lower() == "by" {
          k += 1
        }
        if k >= ws.length() {
          ok = false
        } else if all_digits_s(ws[k]) && ws[k].length() <= 3 {
          notches = match parse_int_safe(ws[k]) {
            Some(n) => n
            None => 0
          }
          k += 1
          if k < ws.length() &&
            (
              ws[k].to_lower() == "times" ||
              ws[k].to_lower() == "notches" ||
              ws[k].to_lower() == "steps" ||
              ws[k].to_lower() == "lines"
            ) {
            k += 1
          }
          if k != ws.length() || notches < 1 || notches > max_notches {
            ok = false
          }
        } else {
          let phrase = join_from(ws, k).to_lower()
          if phrase == "a bit" ||
            phrase == "a little bit" ||
            phrase == "a little" {
            notches = 1
          } else if phrase == "a lot" {
            notches = 8
          } else if phrase == "more" {
            notches = default_notches
          } else {
            ok = false
          }
        }
      }
      if ok {
        let it = intent("scroll")
        it.dy = sign * notches * notch_px
        return Some(it)
      }
      // fall through to page-scroll phrases like "scroll down a page"
    }
  }
  // scroll/go/move up|down [half a page | N full pages]
  if ws.length() >= 3 &&
    (
      ws[0].to_lower() == "scroll" ||
      ws[0].to_lower() == "go" ||
      ws[0].to_lower() == "move"
    ) &&
    (ws[1].to_lower() == "up" || ws[1].to_lower() == "down") {
    let dir = ws[1].to_lower()
    let sign = if dir == "down" { 1.0 } else { -1.0 }
    let mut k = 2
    if ws[k].to_lower() == "by" && k + 1 < ws.length() {
      k += 1
    }
    let mut pages = 0.0
    let mut ok = true
    if ws[k].to_lower() == "half" {
      k += 1
      if k + 1 < ws.length() &&
        ws[k].to_lower() == "a" &&
        ws[k + 1].to_lower() == "of" {
        k += 1
      }
      if k + 1 < ws.length() && ws[k].to_lower() == "a" {
        k += 1
      }
      if k < ws.length() &&
        (
          ws[k].to_lower() == "page" ||
          ws[k].to_lower() == "pages" ||
          ws[k].to_lower() == "screen" ||
          ws[k].to_lower() == "screens"
        ) {
        k += 1
        pages = 0.5
      } else {
        ok = false
      }
    } else {
      let qw = ws[k].to_lower()
      let q = match qw {
        "a" | "one" => 1
        "two" => 2
        "three" => 3
        "four" => 4
        "five" => 5
        _ =>
          if all_digits_s(qw) && qw.length() <= 2 {
            match parse_int_safe(qw) {
              Some(n) => n
              None => 0
            }
          } else {
            -1
          }
      }
      if q < 0 {
        ok = false
      } else {
        k += 1
        if k < ws.length() &&
          (
            ws[k].to_lower() == "full" ||
            ws[k].to_lower() == "whole" ||
            ws[k].to_lower() == "entire"
          ) {
          k += 1
        }
        if k < ws.length() &&
          (
            ws[k].to_lower() == "page" ||
            ws[k].to_lower() == "pages" ||
            ws[k].to_lower() == "screen" ||
            ws[k].to_lower() == "screens"
          ) {
          k += 1
          if q >= 1 && q <= max_pages {
            pages = q.to_double()
          } else {
            ok = false
          }
        } else {
          ok = false
        }
      }
    }
    if k != ws.length() {
      ok = false
    }
    if ok && pages > 0.0 {
      let it = intent("scroll")
      it.pages = sign * pages
      return Some(it)
    }
  }
  if ws.length() == 2 &&
    ws[0].to_lower() == "page" &&
    (ws[1].to_lower() == "up" || ws[1].to_lower() == "down") {
    let it = intent("scroll")
    it.pages = if ws[1].to_lower() == "down" { 1.0 } else { -1.0 }
    return Some(it)
  }
  if low == "another page" ||
    low == "one more page" ||
    low == "next page" ||
    low == "another full page" ||
    low == "one more full page" ||
    low == "next full page" ||
    low == "another screen" ||
    low == "one more screen" ||
    low == "next screen" ||
    low == "another" ||
    low == "another one" {
    match within_repeat_window(last_scroll, now) {
      Some(ls) => {
        let it = intent("repeat")
        it.dx = ls.dx
        it.dy = ls.dy
        return Some(it)
      }
      None => ()
    }
    if low.has_prefix("another") &&
      !low.contains("page") &&
      !low.contains("screen") {
      return None
    }
    let it = intent("scroll")
    it.pages = 1.0
    return Some(it)
  }
  // tabs
  let tab_words = ws.map(w => w.to_lower())
  let mut tab_idx = 0
  if tab_words.length() >= 2 &&
    (tab_words[0] == "go" || tab_words[0] == "switch") &&
    tab_words[1] == "to" {
    tab_idx = 2
  }
  if tab_idx < tab_words.length() && tab_words[tab_idx] == "the" {
    tab_idx += 1
  }
  if tab_idx + 2 == tab_words.length() &&
    (
      tab_words[tab_idx] == "next" ||
      tab_words[tab_idx] == "previous" ||
      tab_words[tab_idx] == "prev"
    ) &&
    tab_words[tab_idx + 1] == "tab" {
    let it = intent("press")
    it.keys = if tab_words[tab_idx] == "next" {
      ["control", "tab"]
    } else {
      ["control", "shift", "tab"]
    }
    return Some(it)
  }
  if low == "zoom in" || low == "zoom out" {
    let shortcut = if platform == "windows" || platform == "linux" {
      "control"
    } else {
      "cmd"
    }
    let it = intent("press")
    it.keys = if low == "zoom in" { [shortcut, "="] } else { [shortcut, "-"] }
    return Some(it)
  }
  if verb == "press" && !rest.is_empty() {
    let mut chord = trim_str(rest)
    if starts_with_ci(chord, "the ") {
      chord = trim_str(chord.substring(start=4))
    }
    if chord.length() > 4 {
      let lowc = chord.to_lower()
      if lowc.has_suffix(" keys") {
        chord = trim_str(chord.substring(start=0, end=chord.length() - 5))
      } else if lowc.has_suffix(" key") {
        chord = trim_str(chord.substring(start=0, end=chord.length() - 4))
      }
    }
    let chord_words = split_words(chord.replace_all(old="+", new=" "))
    if chord_words.length() == 0 || chord_words.length() > 5 {
      return None
    }
    match parse_combo(join_from(chord_words, 0).replace_all(old=" ", new="+")) {
      Some(keys) => {
        let it = intent("press")
        it.keys = keys
        return Some(it)
      }
      None => ()
    }
  }
  // click / double click / right click
  let cm = low
  let mut click_ok = false
  let mut count = 1
  let mut button = "left"
  if cm == "click" ||
    cm == "click here" ||
    cm == "click there" ||
    cm == "click it" ||
    cm == "click that" {
    click_ok = true
  } else if cm == "double click" ||
    cm == "double-click" ||
    cm == "double click here" ||
    cm == "double click there" ||
    cm == "double click it" ||
    cm == "double click that" {
    click_ok = true
    count = 2
  } else if cm == "right click" ||
    cm == "right-click" ||
    cm == "right click here" ||
    cm == "right click there" ||
    cm == "right click it" ||
    cm == "right click that" {
    click_ok = true
    button = "right"
  }
  if click_ok {
    let it = intent("click")
    it.count = count
    it.button = button
    return Some(it)
  }
  // again / a little more
  let mut repeat_scale = 0.0
  if low == "again" ||
    low == "once more" ||
    low == "one more time" ||
    low == "keep going" ||
    low == "keep scrolling" ||
    low == "scroll more" ||
    low == "more" {
    repeat_scale = 1.0
  } else if low == "a little more" ||
    low == "little more" ||
    low == "a bit more" ||
    low == "bit more" ||
    low == "a little bit more" ||
    low == "tiny more" ||
    low == "wee more" ||
    low == "a tiny bit more" ||
    low == "a wee bit more" {
    repeat_scale = 0.5
  }
  if repeat_scale > 0.0 {
    match within_repeat_window(last_scroll, now) {
      Some(ls) => {
        let it = intent("repeat")
        it.dx = ls.dx
        it.dy = ls.dy
        it.scale = repeat_scale
        return Some(it)
      }
      None => return None
    }
  }
  None
}

///|
fn all_digits_s(s : String) -> Bool {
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
fn parse_int_safe(s : String) -> Int32? {
  Some(@string.parse_int(s)) catch {
    _ => None
  }
}

///|
fn join_from(words : Array[String], start : Int32) -> String {
  let sb = StringBuilder()
  let mut first = true
  for i in start..<words.length() {
    if !first {
      sb.write_char(' ')
    }
    first = false
    sb.write_string(words[i])
  }
  sb.to_string()
}

///|
fn scaled(v : Int32, k : Double) -> Int32 {
  if v == 0 {
    return 0
  }
  let mag = (v.to_double().abs() * k).round().to_int()
  let mag2 = if mag < 40 { 40 } else { mag }
  if v < 0 {
    -mag2
  } else {
    mag2
  }
}

///|
/// Command lines for `intent` on a frame of `width` x `height` pixels.
pub fn instant_plan(
  intent : Intent,
  width : Int32,
  height : Int32,
  pointer : (Int32, Int32)?,
) -> Result[Array[String], String] {
  if width <= 0 || height <= 0 {
    return Err("no screen frame yet")
  }
  let ptr = match pointer {
    Some(p) =>
      if p.0 >= 0 && p.0 < width && p.1 >= 0 && p.1 < height {
        Some(p)
      } else {
        None
      }
    None => None
  }
  let (x, y) = match ptr {
    Some(p) => (p.0, p.1)
    None => (width / 2, height / 2)
  }
  match intent.kind {
    "scroll" => {
      let mut dy = intent.dy
      if intent.pages != 0.0 {
        let mag_f = (intent.pages.abs() * height.to_double() * page_fraction).round()
        let mag = if mag_f.to_int() < notch_px {
          notch_px
        } else {
          mag_f.to_int()
        }
        dy = if intent.pages < 0.0 { -mag } else { mag }
      }
      return Ok(["scroll \{x} \{y} \{intent.dx} \{dy}"])
    }
    "repeat" => {
      let sdx = scaled(intent.dx, intent.scale)
      let sdy = scaled(intent.dy, intent.scale)
      return Ok(["scroll \{x} \{y} \{sdx} \{sdy}"])
    }
    "press" => {
      let sb = StringBuilder()
      sb.write_string("press ")
      let mut first = true
      for k in intent.keys {
        if !first {
          sb.write_char('+')
        }
        first = false
        sb.write_string(k)
      }
      return Ok([sb.to_string()])
    }
    "type" => return Ok(["type " + quote_text(intent.text)])
    "open" =>
      match link_error(intent.text) {
        Some(err) => return Err(err)
        None =>
          if intent.text.length() > max_open_chars {
            return Err("open address exceeds \{max_open_chars} characters")
          } else {
            return Ok(["open " + quote_text(intent.text)])
          }
      }
    "click" =>
      match ptr {
        None =>
          return Err(
            "Point at what to click, then hold the talk keys and say click: the pointer is not over the screen Freefall sees.",
          )
        Some(p) =>
          if intent.count == 2 {
            return Ok(["double \{p.0} \{p.1}"])
          } else {
            let tail = if intent.button == "right" { " right" } else { "" }
            return Ok(["click \{p.0} \{p.1}\{tail}"])
          }
      }
    other => return Err("unknown instant command '\{other}'")
  }
}
