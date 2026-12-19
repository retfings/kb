///|
test "provider registry: chat, realtime and fake presets" {
  guard validate_provider_spec("deepseek:deepseek-flash") is Ok((v, m)) else {
    fail("deepseek should be allowed")
  }
  assert_eq(v, "deepseek")
  assert_eq(m, "deepseek-flash")
  guard validate_provider_spec("deepseek:") is Ok((_, m2)) else {
    fail("deepseek default model")
  }
  assert_eq(m2, "deepseek-flash")
  guard validate_provider_spec("qwen:qwen3.5-plus") is Ok((vq, mq)) else {
    fail("qwen should be allowed")
  }
  assert_eq(vq, "qwen")
  assert_eq(mq, "qwen3.5-plus")
  guard validate_provider_spec("gemini-live:") is Ok((vg, mg)) else {
    fail("gemini-live default model")
  }
  assert_eq(vg, "gemini-live")
  assert_eq(mg, "gemini-live-1")
  guard validate_provider_spec("qwen-realtime:") is Ok((vr, mr)) else {
    fail("qwen-realtime default model")
  }
  assert_eq(vr, "qwen-realtime")
  assert_eq(mr, "qwen3.8-omni-flash-realtime")
  guard validate_provider_spec("openai-realtime:") is Ok((vo, mo)) else {
    fail("openai-realtime default model")
  }
  assert_eq(vo, "openai-realtime")
  assert_eq(mo, "gpt-realtime-2.1-mini")
  guard validate_provider_spec("fake:demo") is Ok((v3, m3)) else {
    fail("fake should be allowed")
  }
  assert_eq(v3, "fake")
  assert_eq(m3, "demo")
  guard validate_provider_spec("fake") is Ok((_, m4)) else {
    fail("fake default model")
  }
  assert_eq(m4, "scripted")
  // Vendors without a default model require vendor:<model>.
  match validate_provider_spec("openai:") {
    Err(e) => assert_true(e.contains("requires a model"))
    Ok(_) => fail("openai: needs an explicit model")
  }
  for spec in ["anthropic:claude", "claude:x", "unknown:model", "llamacpp:x"] {
    match validate_provider_spec(spec) {
      Err(e) => assert_true(e.contains("unknown provider"))
      Ok(_) => fail("unknown vendor must be rejected: " + spec)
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

///|
test "realtime registry covers all 8 products and protocols" {
  let specs : Array[(String, String, String)] = [
    ("gemini-3.8-live", "gemini-3.8-live", "gemini"),
    ("openai-live", "gpt-live-1.2", "openai-live"),
    ("grok-voice", "grok-voice-3.0", "grok"),
    ("nova-sonic", "bedrock/amazon.nova-2-sonic-v1:0", "nova"),
    ("azure-voice-live", "gpt-realtime", "azure"),
    ("doubao-realtime", "1.3.0.0", "doubao"),
    ("qwen-realtime", "qwen3.8-omni-flash-realtime", "qwen"),
    ("baidu-realtime", "ernie-realtime", "baidu"),
  ]
  for item in specs {
    let (vendor, model, tag) = item
    match validate_provider_spec(vendor) {
      Ok((got_vendor, got_model)) => {
        assert_eq(got_vendor, vendor)
        assert_eq(got_model, model)
      }
      Err(e) => fail("provider " + vendor + " rejected: " + e)
    }
    match provider_preset(vendor) {
      Ok(preset) => {
        let ok = match (tag, preset.protocol) {
          ("gemini", Some(GeminiLive)) => true
          ("openai-live", Some(OpenAILive)) => true
          ("grok", Some(OpenAIRealtime)) => true
          ("nova", Some(OpenAIRealtime)) => true
          ("azure", Some(AzureVoiceLive)) => true
          ("doubao", Some(DoubaoRealtime)) => true
          ("qwen", Some(QwenRealtime)) => true
          ("baidu", Some(BaiduRealtime)) => true
          _ => false
        }
        assert_true(ok)
      }
      Err(e) => fail("missing preset " + vendor + ": " + e)
    }
  }
  let lines = realtime_catalog_lines()
  assert_true(lines.length() >= 10)
  let text = lines.join("\n")
  for
    name in [
      "GPT-Live-1.2", "Gemini 3.8 Live", "Grok Voice 3.0", "Amazon Nova 2 Sonic",
      "Azure Voice Live", "Seed Realtime 1.0", "Qwen Omni Realtime", "百度实时互动",
    ] {
    assert_true(text.contains(name))
  }
}
