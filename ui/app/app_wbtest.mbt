///|
test "resolve kb CLI and run offline demo through the UI runner" {
  let kb = decode_utf8(resolve_cli_ffi())
  assert_true(!kb.is_empty())
  let out = run_kb_ffi(
    @ffi.to_cstr(kb),
    @ffi.to_cstr("Say hello then done \"ok\"."),
    @ffi.to_cstr("fake:demo"),
    @ffi.to_cstr(""),
    1,
  )
  let code = last_exit_ffi()
  let text = decode_utf8(out)
  assert_eq(code, 0)
  assert_true(text.contains("provider=fake:demo"))
  assert_true(text.contains("result: done"))
}

///|
test "model updates from messages" {
  let m = Model::new()
  let m2 = update(m, ToggleFake(false))
  assert_false(m2.offline_fake)
  let m3 = update(m2, SetTask("hello"))
  assert_eq(m3.task, "hello")
  let m4 = update(m3, ClearOutput)
  assert_eq(m4.output, "")
}

///|
test "dry-run follows the configured provider and welcome copy lists the registry" {
  let m = Model::new()
  assert_false(m.output.contains("Only DeepSeek"))
  let m2 = update(m, ToggleFake(false))
  let m3 = update(m2, SetProviderInput("fake:demo"))
  let m4 = update(m3, RunTask)
  assert_eq(m4.last_exit, 0)
  assert_true(m4.output.contains("provider=fake:demo"))
  assert_true(m4.output.contains("result: done"))
}

///|
test "realtime agent events update state, transcript and confirmation" {
  let m = Model::new()
  apply_agent_line(
    m.rt,
    "{\"type\":\"state\",\"state\":\"thinking\",\"caption\":\"Thinking…\",\"listening\":true}",
  )
  assert_true(m.rt.state == Thinking)
  assert_true(m.rt.listening)
  apply_agent_line(m.rt, "{\"type\":\"transcript\",\"final\":\"向下滚动\"}")
  assert_eq(m.rt.transcript_final, "向下滚动")
  apply_agent_line(
    m.rt,
    "{\"type\":\"confirm.request\",\"id\":\"c1\",\"line\":\"press option+f4\",\"reason\":\"quits or closes\"}",
  )
  assert_true(m.rt.confirm_active)
  assert_eq(m.rt.confirm_id, "c1")
  assert_eq(m.rt.confirm_ticks, 100)
  apply_agent_line(
    m.rt,
    "{\"type\":\"confirm.resolved\",\"id\":\"c1\",\"approved\":true}",
  )
  assert_false(m.rt.confirm_active)
  apply_agent_line(
    m.rt,
    "{\"type\":\"state\",\"state\":\"done\",\"caption\":\"done\",\"listening\":false}",
  )
  assert_true(m.rt.state == Done)
  assert_false(m.rt.listening)
  apply_agent_line(
    m.rt,
    "{\"type\":\"state\",\"state\":\"error\",\"caption\":\"boom\"}",
  )
  assert_true(m.rt.state == SearchError)
}
