///|
fn grid_to_px(value : Int32, size : Int32) -> Int32 {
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
fn grid_len_to_px(value : Int32, size : Int32) -> Int32 {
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
pub fn coordinate_space(provider_space : String, override : String) -> String {
  if !override.is_empty() && override != "auto" {
    override
  } else if provider_space == norm1000_space {
    norm1000_space
  } else {
    pixels_space
  }
}
