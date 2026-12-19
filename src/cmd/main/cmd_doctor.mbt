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
      let res = @kb.provider_ping(cfg, spec)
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
