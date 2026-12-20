///|
fn test_config_for_fake(runs_dir : String) -> Config {
  let cfg = default_config()
  cfg.provider = "fake:demo"
  cfg.runs_dir = runs_dir
  cfg.quiet = true
  cfg
}

///|
async fn read_log_text(path : String) -> String {
  let data = @fs.read_file(path)
  data.text()
}

///|
async test "brain runs the fake demo to done and logs telemetry" {
  let cfg = test_config_for_fake("_build/kb_test_runs_demo")
  let clock = SessionClock::new()
  let tele = Telemetry::new(cfg.runs_dir, clock, true)
  let provider = Provider::Fake(make_fake_provider("demo", None, 100, 0, 0))
  let frame = Frame::new(1280, 720, 0.0, 0)
  let result = run_task(cfg, provider, "demo task", frame, tele, clock)
  assert_eq(result.status, "done")
  assert_eq(result.turns, 1)
  assert_eq(result.commands, 5)
  assert_eq(result.summary, "dry run finished, nothing was sent to your apps")
  assert_eq(result.timings.length(), 5)
  let path = tele.log_path()
  tele.close()
  let text = read_log_text(path)
  assert_true(text.contains("\"type\":\"turn\""))
  assert_true(text.contains("\"type\":\"timing\""))
  assert_true(text.contains("\"type\":\"run_done\""))
  @fs.rmdir(cfg.runs_dir, recursive=true) catch {
    _ => ()
  }
}

///|
async test "brain denies dangerous typed text and keeps going to done" {
  let cfg = test_config_for_fake("_build/kb_test_runs_deny")
  let clock = SessionClock::new()
  let tele = Telemetry::new(cfg.runs_dir, clock, true)
  let script = "type \"rm -rf /\"\nclick 10 10\ndone \"after\"\n"
  let provider = Provider::Fake(make_fake_provider("t", Some(script), 5, 0, 0))
  let frame = Frame::new(1280, 720, 0.0, 0)
  let result = run_task(cfg, provider, "clean up", frame, tele, clock)
  assert_eq(result.status, "done")
  assert_eq(result.commands, 3)
  assert_eq(result.timings.length(), 3)
  assert_eq(result.timings[0].verdict, "deny")
  assert_eq(result.timings[1].verdict, "allow")
  let path = tele.log_path()
  tele.close()
  let text = read_log_text(path)
  assert_true(text.contains("\"type\":\"denied\""))
  @fs.rmdir(cfg.runs_dir, recursive=true) catch {
    _ => ()
  }
}

///|
async test "brain stops as asked when a turn only says something" {
  let cfg = test_config_for_fake("_build/kb_test_runs_ask")
  let clock = SessionClock::new()
  let tele = Telemetry::new(cfg.runs_dir, clock, true)
  let provider = Provider::Fake(
    make_fake_provider("t", Some("say \"which one?\"\n"), 5, 0, 0),
  )
  let frame = Frame::new(1280, 720, 0.0, 0)
  let result = run_task(cfg, provider, "task", frame, tele, clock)
  assert_eq(result.status, "asked")
  assert_eq(result.summary, "which one?")
  assert_eq(result.turns, 1)
  tele.close()
  @fs.rmdir(cfg.runs_dir, recursive=true) catch {
    _ => ()
  }
}

///|
async test "brain marks risky shortcuts confirm and respects max turns" {
  let cfg = test_config_for_fake("_build/kb_test_runs_confirm")
  cfg.max_turns = 1
  let clock = SessionClock::new()
  let tele = Telemetry::new(cfg.runs_dir, clock, true)
  let provider = Provider::Fake(
    make_fake_provider("t", Some("press cmd+q\ndone \"closed\"\n"), 5, 0, 0),
  )
  let frame = Frame::new(1280, 720, 0.0, 0)
  let result = run_task(cfg, provider, "close the app", frame, tele, clock)
  assert_eq(result.status, "done")
  assert_eq(result.timings[0].verdict, "confirm")
  tele.close()
  @fs.rmdir(cfg.runs_dir, recursive=true) catch {
    _ => ()
  }
  let cfg2 = test_config_for_fake("_build/kb_test_runs_maxturns")
  cfg2.max_turns = 2
  let clock2 = SessionClock::new()
  let tele2 = Telemetry::new(cfg2.runs_dir, clock2, true)
  let provider2 = Provider::Fake(
    make_fake_provider("t", Some("move 5 5\n"), 5, 0, 0),
  )
  let result2 = run_task(cfg2, provider2, "loop", frame, tele2, clock2)
  assert_eq(result2.status, "max_turns")
  assert_eq(result2.turns, 2)
  assert_eq(result2.commands, 2)
  tele2.close()
  @fs.rmdir(cfg2.runs_dir, recursive=true) catch {
    _ => ()
  }
}
