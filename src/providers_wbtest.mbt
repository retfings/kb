///|
test "provider lockdown: only deepseek and fake are enabled" {
  guard validate_provider_spec("deepseek:deepseek-flash") is Ok((v, m)) else {
    fail("deepseek should be allowed")
  }
  assert_eq(v, "deepseek")
  assert_eq(m, "deepseek-flash")
  guard validate_provider_spec("deepseek:") is Ok((_, m2)) else {
    fail("deepseek default model")
  }
  assert_eq(m2, "deepseek-flash")
  guard validate_provider_spec("fake:demo") is Ok((v3, m3)) else {
    fail("fake should be allowed")
  }
  assert_eq(v3, "fake")
  assert_eq(m3, "demo")
  guard validate_provider_spec("fake") is Ok((_, m4)) else {
    fail("fake default model")
  }
  assert_eq(m4, "scripted")
  for
    spec in [
      "openai:gpt-4", "anthropic:claude", "claude:x", "gemini:gemini-1", "google:x",
      "openrouter:foo", "vercel:x", "chatgpt:gpt-5", "codex", "openai-compatible:llama",
      "ollama:qwen", "lmstudio:x", "vllm:x", "openai-realtime:x", "gemini-live:x",
      "gemini-computer-use:x", "realtime:x", "unknown:model",
    ] {
    match validate_provider_spec(spec) {
      Err(e) =>
        assert_true(e.contains("disabled in kb") || e.contains("no provider"))
      Ok(_) => fail("vendor must be disabled: " + spec)
    }
  }
}

///|
test "decider lockdown: only local is enabled" {
  guard validate_decider_spec("local") is Ok(d) else { fail("local allowed") }
  assert_eq(d, "local")
  guard validate_decider_spec("") is Ok(d2) else { fail("empty -> local") }
  assert_eq(d2, "local")
  for
    spec in [
      "openai:gpt-6-luna", "gemini-decision", "structured:deepseek", "jev", "fake",
    ] {
    if spec == "fake" {
      continue
    }
    match validate_decider_spec(spec) {
      Err(e) => assert_true(e.contains("disabled in kb"))
      Ok(_) => fail("decider must be disabled: " + spec)
    }
  }
}

///|
test "base64, base url split and redaction" {
  assert_eq(base64_encode(b"hello"), "aGVsbG8=")
  assert_eq(base64_encode(b"f"), "Zg==")
  assert_eq(base64_encode(b"fo"), "Zm8=")
  assert_eq(base64_encode(b"foo"), "Zm9v")
  assert_eq(
    split_base_url("https://api.deepseek.com"),
    ("https://api.deepseek.com", ""),
  )
  assert_eq(
    split_base_url("https://api.deepseek.com/v1/"),
    ("https://api.deepseek.com", "/v1"),
  )
  assert_eq(
    split_base_url("http://127.0.0.1:8080/v1"),
    ("http://127.0.0.1:8080", "/v1"),
  )
  let red = redact_text(
    "bad key sk-abcdefghijklmnop here",
    Some("sk-abcdefghijklmnop"),
  )
  assert_true(!red.contains("abcdef"))
  let red2 = redact_text("token sk-1234567890abcdef failed", None)
  assert_true(!red2.contains("1234567890"))
}

///|
test "deepseek payload carries grid prompt, disabled thinking and image parts" {
  let msgs : Array[Message] = [
    { role: "system", content: "sys", },
    { role: "user", content: "do it", },
  ]
  let frame = Frame::new(1000, 500, 0.0, 1)
  frame.image_b64 = Some("AAAA")
  let j = deepseek_payload("deepseek-flash", msgs, Some(frame), 321).stringify()
  assert_true(j.contains("\"model\":\"deepseek-flash\""))
  assert_true(j.contains("\"stream\":true"))
  assert_true(j.contains("\"max_tokens\":321"))
  assert_true(j.contains("\"thinking\":{\"type\":\"disabled\"}"))
  assert_true(j.contains("\"image_url\""))
  assert_true(j.contains("data:image/jpeg;base64,AAAA"))
  assert_true(j.contains("\"include_usage\":true"))
  let j2 = deepseek_payload("deepseek-flash", msgs, None, 50).stringify()
  assert_true(!j2.contains("\"image_url\""))
  assert_true(j2.contains("\"content\":\"do it\""))
}

///|
test "fake script split strips BOM and separates turns" {
  let parts = split_fake_scripts("\u{feff}move 1 2\n---\ndone \"ok\"\n")
  assert_eq(parts.length(), 2)
  assert_eq(parts[0], "move 1 2\n")
  assert_eq(parts[1], "done \"ok\"\n")
  let prov = make_fake_provider("scripted", Some("move 1 2\n"), 4, 0, 0)
  assert_eq(prov.name, "fake:scripted")
  assert_eq(prov.scripts.length(), 1)
}

///|
test "blip retry and next-step hints" {
  let e429 : ProviderErrorInfo = {
    message: "HTTP 429",
    status: Some(429),
    retry_after: Some(2.0),
  }
  assert_eq(blip_delay(e429), Some(2.0))
  let e500 : ProviderErrorInfo = {
    message: "HTTP 500",
    status: Some(500),
    retry_after: None,
  }
  assert_eq(blip_delay(e500), Some(1.0))
  let e401 : ProviderErrorInfo = {
    message: "HTTP 401",
    status: Some(401),
    retry_after: None,
  }
  assert_eq(blip_delay(e401), None)
  assert_true(next_step_hint(e401).is_some())
  assert_eq(next_step_hint(e500), Some("Try again in a minute."))
}
