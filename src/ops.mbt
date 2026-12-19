///|
/// replay / doctor helpers used by the CLI.
fn o_str(o : Map[String, Json], key : String, default : String) -> String {
  match o.get(key) {
    Some(Json::String(s)) => s
    _ => default
  }
}

///|
fn o_num(o : Map[String, Json], key : String) -> Double? {
  match o.get(key) {
    Some(Json::Number(n, ..)) => Some(n)
    _ => None
  }
}

///|
fn o_int(o : Map[String, Json], key : String, default : Int32) -> Int32 {
  match o.get(key) {
    Some(Json::Number(n, ..)) => n.to_int()
    _ => default
  }
}

///|
fn o_bool(o : Map[String, Json], key : String) -> Bool {
  match o.get(key) {
    Some(Json::True) => true
    _ => false
  }
}

///|
fn fmt3(x : Double) -> String {
  let sign = if x < 0.0 { "-" } else { "" }
  let ax = x.abs()
  let thousandths = (ax * 1000.0 + 0.5).floor().to_int()
  let whole = thousandths / 1000
  let frac = thousandths % 1000
  let fs = if frac < 10 {
    "00" + frac.to_string()
  } else if frac < 100 {
    "0" + frac.to_string()
  } else {
    frac.to_string()
  }
  "\{sign}\{whole}.\{fs}"
}

///|
fn timing_from_json(o : Map[String, Json]) -> ActionTiming {
  let t = ActionTiming::new(
    o_int(o, "turn", 0),
    o_int(o, "index", 0),
    o_str(o, "command", ""),
  )
  t.frame_t = o_num(o, "frame_t")
  t.request_t = o_num(o, "request_t")
  t.headers_t = o_num(o, "headers_t")
  t.line_start_t = o_num(o, "line_start_t")
  t.line_done_t = o_num(o, "line_done_t")
  t.dispatched_t = o_num(o, "dispatched_t")
  t.verdict = o_str(o, "verdict", "")
  t.risk = o_num(o, "risk")
  t.risk_backend = o_str(o, "risk_backend", "")
  t.error = o_str(o, "error", "")
  t.skipped = o_bool(o, "skipped")
  t
}

///|
/// Print a recorded run (JSONL) with its timing table. Returns the exit code.
pub async fn cmd_replay(path_in : String) -> Int32 {
  let mut path = trim_str(path_in)
  let is_dir = try (@fs.kind(path) is @fs.Directory) catch {
    _ => false
  }
  if is_dir {
    match latest_run_file(path) {
      Ok(latest) => path = latest
      Err(e) => {
        println(e)
        return 1
      }
    }
  }
  match read_run_file(path) {
    Err(e) => {
      println("cannot replay \{path}: \{e}")
      return 1
    }
    Ok((events, warning)) => {
      match warning {
        Some(w) => println(w)
        None => ()
      }
      let timings : Array[ActionTiming] = []
      println("replay \{path}")
      for ev in events {
        match ev {
          Json::Object(o) => {
            let kind = o_str(o, "type", "")
            let t = match o_num(o, "t") {
              Some(v) => v
              None => 0.0
            }
            if kind == "session" {
              let live = match o.get("live") {
                Some(Json::True) => "true"
                _ => "false"
              }
              println(
                "session: provider=" +
                o_str(o, "provider", "") +
                " decider=" +
                o_str(o, "decider", "") +
                " live=" +
                live,
              )
            } else if kind == "turn" {
              println(
                "[" +
                fmt3(t) +
                "] turn " +
                o_int(o, "turn", 0).to_string() +
                " frame #" +
                o_int(o, "frame_seq", 0).to_string(),
              )
            } else if kind == "turn_done" {
              let text = o_str(o, "text", "")
              for line in text.split("\n").to_array() {
                let l = trim_str(line.to_owned())
                if !l.is_empty() {
                  println("           | " + l)
                }
              }
            } else if kind == "timing" {
              timings.push(timing_from_json(o))
            } else if kind == "run_done" {
              println(
                "[" +
                fmt3(t) +
                "] " +
                o_str(o, "status", "") +
                ": " +
                o_str(o, "summary", ""),
              )
            }
          }
          _ => ()
        }
      }
      if timings.length() > 0 {
        println("")
        println(timing_table(timings))
      }
      if warning is Some(_) {
        1
      } else {
        0
      }
    }
  }
}

///|
/// Plain-language setup report printed by `kb doctor`.
pub fn doctor_lines(cfg : Config) -> Array[String] {
  let out : Array[String] = []
  out.push("kb " + version() + " doctor")
  out.push("")
  out.push("LLM providers")
  out.push("  supported: " + provider_vendor_names())
  for line in realtime_catalog_lines() {
    out.push("  " + line)
  }
  let mut configured_vendor = ""
  let provider_ok = match validate_provider_spec(cfg.provider) {
    Ok((vendor, model)) => {
      configured_vendor = vendor
      out.push(
        "  configured provider: " + provider_display(vendor, model) + "  [ok]",
      )
      true
    }
    Err(e) => {
      out.push("  configured provider: " + cfg.provider + "  [PROBLEM]")
      out.push("  fix: " + e)
      false
    }
  }
  let decider_ok = match validate_decider_spec(cfg.decider) {
    Ok(d) => {
      out.push("  decider: " + d + "  [ok, offline]")
      true
    }
    Err(e) => {
      out.push("  decider: " + cfg.decider + "  [PROBLEM]")
      out.push("  fix: " + e)
      false
    }
  }
  let key_present = provider_key_present(cfg.provider)
  out.push("")
  out.push("Provider")
  if provider_ok {
    match provider_preset(configured_vendor) {
      Ok(preset) => {
        out.push(
          "  API key: " +
          (if key_present {
            "set (value hidden)"
          } else {
            "MISSING (set " +
            (if preset.key_envs.is_empty() {
              "n/a"
            } else {
              preset.key_envs.join(" or ")
            }) +
            ")"
          }),
        )
        out.push("  base URL: " + resolve_provider_base_url(cfg, preset))
        out.push("  coordinate space: " + preset.coordinate_space)
      }
      Err(e) => out.push("  " + e)
    }
  }
  out.push("")
  out.push("Runtime")
  out.push("  platform: " + cfg.platform)
  out.push(
    "  mode: dry-run by default; --capture grabs the real screen; --live (Windows) injects real input after confirmation",
  )
  out.push(
    "  runs dir: " +
    cfg.runs_dir +
    " (local-only JSONL telemetry, frames are never stored)",
  )
  let turns = if cfg.max_turns > 0 {
    cfg.max_turns.to_string()
  } else {
    "6 dry-run / 10 live"
  }
  out.push("  max turns: " + turns)
  out.push("  max tokens: " + cfg.max_tokens.to_string())
  out.push("")
  if !provider_ok || !decider_ok || !key_present {
    out.push("Next steps")
    if !provider_ok {
      out.push(
        "  - set --provider vendor:model, e.g. deepseek:deepseek-flash (or fake:demo offline)",
      )
    }
    if !decider_ok {
      out.push("  - set --decider local")
    }
    if provider_ok && !key_present {
      out.push(
        "  - export the provider API key listed above, or use --provider fake:demo",
      )
    }
  } else {
    out.push("Ready. Try: kb run --provider fake:demo --text \"hi\"")
  }
  out
}

///|
pub fn exit_code_for_status(status : String) -> Int32 {
  match status {
    "done" | "asked" | "max_turns" => 0
    _ => 1
  }
}
