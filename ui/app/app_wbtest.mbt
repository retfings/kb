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
