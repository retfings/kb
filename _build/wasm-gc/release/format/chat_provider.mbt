///|
fn chat_payload(
  p : ChatProvider,
  messages : Array[Message],
  frame : Frame?,
  max_tokens : Int32,
) -> Json {
  let out : Array[Json] = []
  let n = messages.length()
  for idx in 0..<n {
    let m = messages[idx]
    let is_last = idx == n - 1
    let mut content_json = Json::string(m.content)
    if is_last && m.role == "user" {
      match frame {
        Some(f) =>
          match f.image_b64 {
            Some(b64) => {
              let parts : Array[Json] = []
              let img = Json::object({
                "type": Json::string("image_url"),
                "image_url": Json::object({
                  "url": Json::string("data:\{f.mime};base64,\{b64}"),
                }),
              })
              parts.push(img)
              if !m.content.is_empty() {
                parts.push(
                  Json::object({
                    "type": Json::string("text"),
                    "text": Json::string(m.content),
                  }),
                )
              }
              content_json = Json::array(parts)
            }
            None => ()
          }
        None => ()
      }
    }
    out.push(
      Json::object({ "role": Json::string(m.role), "content": content_json }),
    )
  }
  let map : Map[String, Json] = {
    "model": Json::string(p.model),
    "messages": Json::array(out),
    "stream": Json::boolean(true),
    "max_tokens": Json::number(max_tokens.to_double()),
    "temperature": Json::number(0.2),
    "stream_options": Json::object({ "include_usage": Json::boolean(true) }),
  }
  if p.disable_thinking {
    map["thinking"] = Json::object({ "type": Json::string("disabled") })
  }
  Json::object(map)
}

///|
/// Backwards-compatible DeepSeek payload helper (used by tests/tools).
fn deepseek_payload(
  model : String,
  messages : Array[Message],
  frame : Frame?,
  max_tokens : Int32,
) -> Json {
  chat_payload(
    {
      vendor: "deepseek",
      model,
      api_key: None,
      base_url: default_deepseek_base_url,
      name: "deepseek:\{model}",
      coordinate_space: norm1000_space,
      disable_thinking: true,
    },
    messages,
    frame,
    max_tokens,
  )
}

///|
async fn chat_stream(
  p : ChatProvider,
  messages : Array[Message],
  frame : Frame?,
  max_tokens : Int32,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  timing.request_start = now_s()
  let key = match p.api_key {
    Some(k) =>
      if k.is_empty() {
        return Err({
          message: "no API key for \{p.name} (set the provider key env var)",
          status: None,
          retry_after: None,
        })
      } else {
        k
      }
    None =>
      return Err({
        message: "no API key for \{p.name} (set the provider key env var)",
        status: None,
        retry_after: None,
      })
  }
  if trim_str(p.base_url).is_empty() {
    return Err({
      message: "no base URL for \{p.name}",
      status: None,
      retry_after: None,
    })
  }
  let (origin, path_prefix) = split_base_url(p.base_url)
  let path = path_prefix + "/chat/completions"
  let payload = chat_payload(p, messages, frame, max_tokens).stringify()
  let headers = chat_headers(key)
  let client = @http.Client(origin) catch {
    e =>
      return Err({
        message: "connection to \{p.name} failed: " +
        redact_text(e.to_string(), Some(key)),
        status: None,
        retry_after: None,
      })
  }
  defer client.close()
  let response = try {
    client.request(@http.Post, path, extra_headers=headers)
    client.write(payload)
    client.end_request()
  } catch {
    e =>
      return Err({
        message: "\{p.name} request failed: " +
        redact_text(e.to_string(), Some(key)),
        status: None,
        retry_after: None,
      })
  }
  timing.headers_at = Some(now_s())
  if response.code >= 400 {
    let body = client.read_all().text() catch { _ => "" }
    let retry = match response.headers.get("retry-after") {
      Some(v) => parse_retry_after(Some(v))
      None => None
    }
    let msg = "HTTP \{response.code} from \{p.name}: " +
      error_text_from_body(body, Some(key))
    return Err({
      message: msg,
      status: Some(response.code),
      retry_after: retry,
    })
  }
  let mut saw_data = false
  while true {
    let line = client.read_until("\n") catch {
      e =>
        return Err({
          message: "\{p.name} stream failed: " +
          redact_text(e.to_string(), Some(key)),
          status: None,
          retry_after: None,
        })
    }
    match line {
      None => break
      Some(raw_line) => {
        let mut line2 = raw_line
        while line2.has_suffix("\r") {
          line2 = line2.substring(start=0, end=line2.length() - 1)
        }
        if line2.has_prefix("data:") {
          let data = trim_str(line2.substring(start=5))
          if data.is_empty() {
            continue
          }
          saw_data = true
          if data == "[DONE]" {
            break
          }
          let parsed = @json.parse(data) catch { _ => Json::null() }
          match parsed {
            Json::Object(o) => {
              match o.get("error") {
                Some(Json::Object(eo)) => {
                  let m = match eo.get("message") {
                    Some(Json::String(s)) => s
                    _ => "\{p.name} stream error"
                  }
                  return Err({
                    message: "\{p.name} error: " + redact_text(m, Some(key)),
                    status: None,
                    retry_after: None,
                  })
                }
                Some(Json::String(s)) =>
                  return Err({
                    message: "\{p.name} error: " + redact_text(s, Some(key)),
                    status: None,
                    retry_after: None,
                  })
                _ => ()
              }
              match o.get("choices") {
                Some(Json::Array(choices)) =>
                  if choices.length() > 0 {
                    match choices[0] {
                      Json::Object(choice) => {
                        match choice.get("delta") {
                          Some(Json::Object(delta)) =>
                            match delta.get("content") {
                              Some(Json::String(text)) =>
                                if !text.is_empty() {
                                  if timing.first_token_at is None {
                                    timing.first_token_at = Some(now_s())
                                  }
                                  on_chunk(text)
                                }
                              _ => ()
                            }
                          _ => ()
                        }
                        match choice.get("finish_reason") {
                          Some(Json::String("length")) =>
                            timing.truncated = true
                          _ => ()
                        }
                      }
                      _ => ()
                    }
                  }
                _ => ()
              }
              match o.get("usage") {
                Some(Json::Object(u)) => {
                  match u.get("prompt_tokens") {
                    Some(Json::Number(n, ..)) =>
                      timing.input_tokens = Some(n.to_int())
                    _ => ()
                  }
                  match u.get("completion_tokens") {
                    Some(Json::Number(n, ..)) =>
                      timing.output_tokens = Some(n.to_int())
                    _ => ()
                  }
                }
                _ => ()
              }
            }
            _ => ()
          }
        }
      }
    }
  }
  if !saw_data {
    let kind = match response.headers.get("content-type") {
      Some(v) => v
      None => "no content type"
    }
    return Err({
      message: "\{p.name} sent no stream events (reply type \{kind})",
      status: None,
      retry_after: None,
    })
  }
  timing.done_at = Some(now_s())
  Ok(())
}

///|
async fn fake_stream(
  p : FakeProvider,
  frame : Frame?,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  timing.request_start = now_s()
  let idx = if p.calls < p.scripts.length() {
    p.calls
  } else {
    p.scripts.length() - 1
  }
  p.calls += 1
  let mut text = if idx >= 0 && idx < p.scripts.length() {
    p.scripts[idx]
  } else {
    fake_default_script
  }
  if p.model == "demo" && text == fake_demo_script {
    text = fake_demo_script_for(frame)
  }
  if p.ttft_ms > 0 {
    @async.sleep(p.ttft_ms)
  }
  timing.headers_at = Some(now_s())
  let cs = text.to_array()
  let mut i = 0
  let chunk = if p.chunk > 0 { p.chunk } else { 7 }
  while i < cs.length() {
    if p.delay_ms > 0 {
      @async.sleep(p.delay_ms)
    }
    let end = if i + chunk < cs.length() { i + chunk } else { cs.length() }
    let sb = StringBuilder()
    for j in i..<end {
      sb.write_char(cs[j])
    }
    if timing.first_token_at is None {
      timing.first_token_at = Some(now_s())
    }
    on_chunk(sb.to_string())
    i = end
  }
  timing.done_at = Some(now_s())
  Ok(())
}

///|
/// Stream a planner reply. `on_chunk` is called as text arrives.
pub async fn provider_stream(
  p : Provider,
  messages : Array[Message],
  frame : Frame?,
  max_tokens : Int32,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  match p {
    Chat(c) => chat_stream(c, messages, frame, max_tokens, timing, on_chunk)
    Realtime(r) =>
      realtime_stream(r, messages, frame, max_tokens, timing, on_chunk)
    Fake(f) => fake_stream(f, frame, timing, on_chunk)
  }
}
