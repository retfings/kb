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
          finish_run(
            cfg, provider, text, base_frame, tele, clock, "fake:instant", "pixels",
            " (instant command, no model call)",
          )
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
  finish_run(cfg, provider, text, base_frame, tele, clock, pname, space, "")
}

///|
async fn finish_run(
  cfg : @kb.Config,
  provider : @kb.Provider,
  text : String,
  base_frame : @kb.Frame,
  tele : @kb.Telemetry,
  clock : @kb.SessionClock,
  pname : String,
  space : String,
  note : String,
) -> Unit {
  println("provider=" + pname + " decider=" + cfg.decider + note)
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
