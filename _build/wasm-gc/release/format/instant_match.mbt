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
