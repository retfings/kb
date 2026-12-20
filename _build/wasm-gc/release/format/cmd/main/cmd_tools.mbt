///|
fn cmd_instant(args : Array[String]) -> Unit {
  let cfg = @kb.load_config()
  let words : Array[String] = []
  let mut i = 0
  while i < args.length() {
    let (flag, eq) = flag_parts(args[i])
    if flag == "--viewport" || flag == "--platform" {
      let (v, ni) = take_value(flag, eq, args, i)
      if flag == "--viewport" {
        parse_viewport(v, cfg)
      } else {
        cfg.platform = v.to_lower()
      }
      i = ni
    } else if flag.has_prefix("--") {
      println("error: unknown instant argument '" + args[i] + "'")
      @env.exit(2)
    } else {
      words.push(args[i])
      i += 1
    }
  }
  if words.length() == 0 {
    println("error: kb instant needs a phrase, e.g. kb instant \"scroll down\"")
    @env.exit(2)
  }
  let phrase = join_words(words)
  match @kb.instant_match(phrase, None, 0.0, cfg.platform, "") {
    None => println("no instant match (would go to the model)")
    Some(intent) =>
      match @kb.instant_plan(intent, cfg.viewport_w, cfg.viewport_h, None) {
        Ok(lines) =>
          for l in lines {
            println(l)
          }
        Err(e) => {
          println("instant error: " + e)
          @env.exit(1)
        }
      }
  }
}

///|
fn cmd_parse(args : Array[String]) -> Unit {
  let cfg = @kb.load_config()
  let mut space = "pixels"
  let words : Array[String] = []
  let mut i = 0
  while i < args.length() {
    let (flag, eq) = flag_parts(args[i])
    if flag == "--space" || flag == "--viewport" {
      let (v, ni) = take_value(flag, eq, args, i)
      if flag == "--space" {
        space = v.to_lower()
      } else {
        parse_viewport(v, cfg)
      }
      i = ni
    } else {
      words.push(args[i])
      i += 1
    }
  }
  if words.length() == 0 {
    println("error: kb parse needs a command line")
    @env.exit(2)
  }
  let line = join_words(words)
  let parsed = if space == @kb.norm1000_space {
    match @kb.parse_line(line, @kb.grid_size + 1, @kb.grid_size + 1, 0, false) {
      Some(@kb.Parsed::Cmd(c)) =>
        Some(@kb.grid_to_frame(c, cfg.viewport_w, cfg.viewport_h))
      Some(@kb.Parsed::Rej(r)) => Some(@kb.Parsed::Rej(r))
      None => None
    }
  } else {
    @kb.parse_line(line, cfg.viewport_w, cfg.viewport_h, 0, false)
  }
  match parsed {
    None => println("prose/blank (no command)")
    Some(@kb.Parsed::Cmd(c)) =>
      println("command: " + @kb.format_command(c) + "  [verb=" + c.verb + "]")
    Some(@kb.Parsed::Rej(r)) => println("rejected: " + r.reason)
  }
}
