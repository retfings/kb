///|
fn print_usage() -> Unit {
  println(
    (
      #|kb (Klein Bottle) — a MoonBit port of the Freefall agent core.
      #|
      #|Usage:
      #|  kb run --text "..." [options]        run the planner loop (dry-run by default)
      #|  kb doctor [--ping]                   check DeepSeek key, config and provider lock
      #|  kb replay [run.jsonl|runs/]          print a recorded run with its timing table
      #|  kb instant "scroll down"             match and plan an instant command (no model)
      #|  kb parse 'click 10 20'               parse one command line
      #|  kb providers                        list enabled and disabled LLM providers
      #|  kb version                           print the version
      #|
      #|run options:
      #|  --provider deepseek:<model>|fake:demo|fake:<name>   (default deepseek:deepseek-flash)
      #|  --decider local                                     (only offline local is enabled)
      #|  --text TEXT             task text (required unless --text-file)
    #|  --text-file FILE        read task text from a UTF-8 file (used by the MoUI app)
      #|  --dry-run               plan and print OS events, inject nothing (default)
      #|  --max-turns N           turn limit (default 6)
      #|  --max-tokens N          planner max_tokens per turn (default 600)
      #|  --max-seconds S         wall-clock limit (default 120)
      #|  --runs-dir DIR          where JSONL timing logs are written (default runs)
      #|  --viewport WxH          virtual screenshot size (default 1280x720)
      #|  --image FILE            attach a JPEG/PNG as the screen frame
      #|  --platform PLATFORM     windows|macos|linux
      #|  --coordinate-space S    auto|pixels|norm1000
      #|  --quiet                 hide mapped OS events
      #|  --no-confirm            allow risky commands without asking (still refuses denies)
      #|
      #|Provider lock: only DeepSeek (DEEPSEEK_API_KEY) and the offline fake provider
      #|are enabled. OpenAI, Anthropic, Gemini, OpenRouter and every other LLM API
      #|are disabled to prevent unexpected charges.
    ),
  )
}

///|
fn flag_parts(a : String) -> (String, String?) {
  if a.has_prefix("--") {
    match a.find("=") {
      Some(i) => (a.substring(start=0, end=i), Some(a.substring(start=i + 1)))
      None => (a, None)
    }
  } else {
    (a, None)
  }
}

///|
fn take_value(
  flag : String,
  eq : String?,
  args : Array[String],
  i : Int32,
) -> (String, Int32) {
  match eq {
    Some(v) => (v, i + 1)
    None =>
      if i + 1 < args.length() {
        (args[i + 1], i + 2)
      } else {
        println("error: " + flag + " needs a value")
        @env.exit(2)
      }
  }
}

///|
fn parse_int_arg(flag : String, s : String) -> Int32 {
  @string.parse_int(s) catch {
    _ => {
      println("error: " + flag + " expects an integer, got '" + s + "'")
      @env.exit(2)
    }
  }
}

///|
fn parse_double_arg(flag : String, s : String) -> Double {
  @string.parse_double(s) catch {
    _ => {
      println("error: " + flag + " expects a number, got '" + s + "'")
      @env.exit(2)
    }
  }
}

///|
fn parse_viewport(s : String, cfg : @kb.Config) -> Unit {
  let low = s.to_lower()
  match low.find("x") {
    Some(i) => {
      cfg.viewport_w = parse_int_arg("--viewport", s.substring(start=0, end=i))
      cfg.viewport_h = parse_int_arg("--viewport", s.substring(start=i + 1))
      if cfg.viewport_w <= 0 || cfg.viewport_h <= 0 {
        println("error: --viewport needs positive WxH")
        @env.exit(2)
      }
    }
    None => {
      println("error: --viewport expects WxH, e.g. 1280x720")
      @env.exit(2)
    }
  }
}

///|
fn args_without_program() -> Array[String] {
  let all = @env.args()
  let out : Array[String] = []
  if all.length() > 1 {
    for i in 1..<all.length() {
      out.push(all[i])
    }
  }
  out
}

///|
fn print_providers() -> Unit {
  println("kb provider lock")
  println("  enabled:")
  println(
    "    deepseek:<model>   DeepSeek Chat Completions (needs DEEPSEEK_API_KEY)",
  )
  println(
    "    fake:demo          offline scripted dry run (no key, no network)",
  )
  println("    fake:<name>        offline scripted provider")
  println("  disabled (to prevent unexpected LLM charges):")
  println("    " + @kb.disabled_vendors_note)
}

///|
async fn cmd_doctor(args : Array[String]) -> Unit {
  let cfg = @kb.load_config()
  let ping_specs : Array[String] = []
  let mut do_ping = false
  let mut i = 0
  while i < args.length() {
    let (flag, eq) = flag_parts(args[i])
    if flag == "--ping" {
      do_ping = true
      i += 1
    } else if flag == "--ping-spec" ||
      flag == "--provider" ||
      flag == "--decider" {
      let (v, ni) = take_value(flag, eq, args, i)
      if flag == "--ping-spec" {
        ping_specs.push(v)
      } else if flag == "--provider" {
        cfg.provider = v
      } else {
        cfg.decider = v
      }
      i = ni
    } else {
      println("error: unknown doctor argument '" + args[i] + "'")
      @env.exit(2)
    }
  }
  for line in @kb.doctor_lines(cfg) {
    println(line)
  }
  let mut problems = false
  match @kb.validate_provider_spec(cfg.provider) {
    Ok((vendor, _)) =>
      if vendor != "fake" && !@kb.provider_key_present(cfg.provider) {
        problems = true
      }
    Err(_) => problems = true
  }
  if @kb.validate_decider_spec(cfg.decider) is Err(_) {
    problems = true
  }
  if do_ping {
    let specs = if ping_specs.length() > 0 {
      ping_specs
    } else {
      [cfg.provider]
    }
    println("")
    println("Ping (sends a tiny request; DeepSeek may charge a few tokens)")
    for spec in specs {
      let t0 = @kb.now_s()
      let res = @kb.deepseek_ping(cfg, spec)
      let ms = (@kb.now_s() - t0) * 1000.0
      match res {
        Ok(text) =>
          println("  " + spec + ": ok (" + @kb.fmt1(ms) + " ms): " + text)
        Err(e) => {
          println(
            "  " + spec + ": FAILED (" + @kb.fmt1(ms) + " ms): " + e.message,
          )
          problems = true
        }
      }
    }
  }
  if problems {
    @env.exit(1)
  }
}

///|
async fn cmd_run(args : Array[String]) -> Unit {
  let cfg = @kb.load_config()
  let mut text = ""
  let mut text_file = ""
  let mut i = 0
  while i < args.length() {
    let (flag, eq) = flag_parts(args[i])
    if flag == "--provider" ||
      flag == "--decider" ||
      flag == "--text" ||
      flag == "--text-file" ||
      flag == "--max-turns" ||
      flag == "--max-tokens" ||
      flag == "--max-seconds" ||
      flag == "--runs-dir" ||
      flag == "--viewport" ||
      flag == "--image" ||
      flag == "--platform" ||
      flag == "--coordinate-space" ||
      flag == "--language" ||
      flag == "--fake-script" ||
      flag == "--max-edge" ||
      flag == "--jpeg-quality" {
      let (v, ni) = take_value(flag, eq, args, i)
      if flag == "--provider" {
        cfg.provider = v
      } else if flag == "--decider" {
        cfg.decider = v
      } else if flag == "--text" {
        text = v
      } else if flag == "--text-file" {
        text_file = v
      } else if flag == "--max-turns" {
        cfg.max_turns = parse_int_arg(flag, v)
      } else if flag == "--max-tokens" {
        cfg.max_tokens = parse_int_arg(flag, v)
      } else if flag == "--max-seconds" {
        cfg.max_seconds = parse_double_arg(flag, v)
      } else if flag == "--runs-dir" {
        cfg.runs_dir = v
      } else if flag == "--viewport" {
        parse_viewport(v, cfg)
      } else if flag == "--image" {
        cfg.image_path = Some(v)
      } else if flag == "--platform" {
        cfg.platform = v.to_lower()
      } else if flag == "--coordinate-space" {
        cfg.coordinate_space = v
      } else if flag == "--language" {
        cfg.language = v
      } else if flag == "--fake-script" {
        cfg.fake_script_path = Some(v)
      } else if flag == "--max-edge" {
        cfg.max_edge = parse_int_arg(flag, v)
      } else if flag == "--jpeg-quality" {
        cfg.jpeg_quality = parse_int_arg(flag, v)
      }
      i = ni
    } else if flag == "--dry-run" {
      cfg.live = false
      cfg.dry_run = true
      i += 1
    } else if flag == "--live" {
      cfg.live = true
      cfg.dry_run = false
      i += 1
    } else if flag == "--yes-live" {
      cfg.yes_live = true
      i += 1
    } else if flag == "--quiet" {
      cfg.quiet = true
      i += 1
    } else if flag == "--no-confirm" {
      cfg.no_confirm = true
      cfg.confirmations = false
      i += 1
    } else if flag == "--capture" {
      cfg.capture = true
      i += 1
    } else {
      println("error: unknown run argument '" + args[i] + "'")
      @env.exit(2)
    }
  }
  if cfg.live {
    if cfg.image_path is None {
      cfg.capture = true
    }
    if !cfg.yes_live {
      println(
        "LIVE mode injects real mouse and keyboard input and captures your screen.\nType 'yes' to continue, anything else aborts:",
      )
      let answer = try {
        match @stdio.stdin.read_until("\n") {
          Some(a) => @kb.trim_str(a).to_lower()
          None => ""
        }
      } catch {
        _ => ""
      }
      if answer != "yes" {
        println("aborted: live mode was not confirmed")
        @env.exit(2)
      }
    }
    cfg.confirmations = cfg.confirmations && !cfg.no_confirm
  }
  if @kb.trim_str(text).is_empty() && !text_file.is_empty() {
    match @fs.read_file(text_file) {
      data =>
        try {
          text = data.text()
        } catch {
          _ => {
            println("error: --text-file is not valid UTF-8")
            @env.exit(2)
          }
        }
    }
  }
  if @kb.trim_str(text).is_empty() {
    println("nothing to do: pass --text \"...\" or --text-file \"...\"")
    @env.exit(2)
  }
  // Provider lock is checked before any network or telemetry work.
  match @kb.validate_provider_spec(cfg.provider) {
    Ok((vendor, model)) => cfg.provider = @kb.provider_display(vendor, model)
    Err(e) => {
      println("error: " + e)
      @env.exit(2)
    }
  }
  match @kb.validate_decider_spec(cfg.decider) {
    Ok(d) => cfg.decider = d
    Err(e) => {
      println("error: " + e)
      @env.exit(2)
    }
  }
  if !(cfg.coordinate_space == "auto" ||
    cfg.coordinate_space == @kb.pixels_space ||
    cfg.coordinate_space == @kb.norm1000_space) {
    println(
      "error: unknown coordinate space '" +
      cfg.coordinate_space +
      "'; use auto, pixels or norm1000",
    )
    @env.exit(2)
  }
  let clock = @kb.SessionClock::new()
  let tele = @kb.Telemetry::new(cfg.runs_dir, clock, true)
  let mode_text = if cfg.live {
    "LIVE (real input; Esc twice stops)"
  } else {
    "dry-run (nothing is injected)"
  }
  println(
    "kb " +
    @kb.version() +
    " | mode=" +
    mode_text +
    " | session " +
    tele.session_id(),
  )
  // Build the frame (optional image sets its real pixel size).
  let mut base_frame = @kb.Frame::new(cfg.viewport_w, cfg.viewport_h, 0.0, 0)
  match cfg.image_path {
    Some(path) =>
      match @kb.load_image_frame(path, 0.0, 0) {
        Ok(f) => base_frame = f
        Err(e) => {
          println("error: " + e)
          tele.close()
          @env.exit(2)
        }
      }
    None => ()
  }
  // Instant commands skip the model entirely.
  let instant = @kb.instant_match(text, None, 0.0, cfg.platform, "")
  match instant {
    Some(intent) =>
      match
        @kb.instant_plan(intent, base_frame.width, base_frame.height, None) {
        Ok(lines) => {
          for line in lines {
            println("instant: " + line)
          }
          let sb = StringBuilder()
          for line in lines {
            sb.write_string(line)
            sb.write_char('\n')
          }
          sb.write_string("done \"instant\"\n")
          let fp = @kb.make_fake_provider(
            "instant",
            Some(sb.to_string()),
            1000000,
            0,
            0,
          )
          let provider = @kb.Provider::Fake(fp)
          println(
            "provider=fake:instant decider=" +
            cfg.decider +
            " (instant command, no model call)",
          )
          let fields : Map[String, Json] = {
            "version": Json::string(@kb.version()),
            "live": Json::boolean(cfg.live),
            "provider": Json::string("fake:instant"),
            "decider": Json::string(cfg.decider),
            "platform": Json::string(cfg.platform),
            "coordinate_space": Json::string("pixels"),
          }
          tele.event("session", fields)
          let result = @kb.run_task(
            cfg, provider, text, base_frame, tele, clock,
          )
          print_run_result(result, tele)
          let code = @kb.exit_code_for_status(result.status)
          tele.close()
          if code != 0 {
            @env.exit(code)
          }
          return
        }
        Err(e) => {
          println("instant error: " + e)
          tele.close()
          @env.exit(1)
        }
      }
    None => ()
  }
  // Normal planner path.
  let provider = match @kb.make_provider(cfg) {
    Ok(p) => p
    Err(e) => {
      println("error: " + e)
      tele.close()
      @env.exit(2)
    }
  }
  let pname = @kb.provider_name(provider)
  let space = @kb.coordinate_space(
    @kb.provider_space(provider),
    cfg.coordinate_space,
  )
  println("provider=" + pname + " decider=" + cfg.decider)
  let fields : Map[String, Json] = {
    "version": Json::string(@kb.version()),
    "live": Json::boolean(cfg.live),
    "provider": Json::string(pname),
    "decider": Json::string(cfg.decider),
    "platform": Json::string(cfg.platform),
    "coordinate_space": Json::string(space),
  }
  tele.event("session", fields)
  let result = @kb.run_task(cfg, provider, text, base_frame, tele, clock)
  print_run_result(result, tele)
  let code = @kb.exit_code_for_status(result.status)
  tele.close()
  if code != 0 {
    @env.exit(code)
  }
}

///|
fn print_run_result(result : @kb.RunResult, tele : @kb.Telemetry) -> Unit {
  let mut line = "result: " +
    result.status +
    " after " +
    result.turns.to_string() +
    " turn(s), " +
    result.commands.to_string() +
    " command(s)"
  if !result.summary.is_empty() {
    line += ": " + result.summary
  }
  if !result.error.is_empty() {
    line += " [" + result.error + "]"
  }
  println(line)
  println("")
  println(
    "Per-action clocks (ms): obs=observation net=transport inf=inference line=writing the line disp=dispatch app=app response fb=feedback",
  )
  println(@kb.timing_table(result.timings))
  println("")
  println("log: " + tele.log_path())
}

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
  let sb = StringBuilder()
  for j in 0..<words.length() {
    if j > 0 {
      sb.write_char(' ')
    }
    sb.write_string(words[j])
  }
  let phrase = sb.to_string()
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
  let sb = StringBuilder()
  for j in 0..<words.length() {
    if j > 0 {
      sb.write_char(' ')
    }
    sb.write_string(words[j])
  }
  let line = sb.to_string()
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

///|
async fn main {
  let argv = args_without_program()
  if argv.length() == 0 {
    print_usage()
    return
  }
  let cmd = argv[0]
  if cmd == "--version" || cmd == "version" {
    println("kb " + @kb.version())
    return
  }
  if cmd == "--help" || cmd == "-h" || cmd == "help" {
    print_usage()
    return
  }
  let rest : Array[String] = []
  if argv.length() > 1 {
    for i in 1..<argv.length() {
      rest.push(argv[i])
    }
  }
  if cmd == "providers" {
    print_providers()
  } else if cmd == "doctor" {
    cmd_doctor(rest)
  } else if cmd == "replay" {
    let path = if rest.length() > 0 { rest[0] } else { "runs" }
    let code = @kb.cmd_replay(path)
    if code != 0 {
      @env.exit(code)
    }
  } else if cmd == "run" {
    cmd_run(rest)
  } else if cmd == "instant" {
    cmd_instant(rest)
  } else if cmd == "parse" {
    cmd_parse(rest)
  } else {
    println("error: unknown command '" + cmd + "'")
    print_usage()
    @env.exit(2)
  }
}
