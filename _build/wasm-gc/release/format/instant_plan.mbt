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
