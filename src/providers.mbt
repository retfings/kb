///|
/// Provider layer: generic Chat Completions vendors, realtime WebSocket
/// vendors, and the offline fake provider (catalog in providers_registry.mbt).
pub struct ProviderTiming {
  mut request_start : Double
  mut headers_at : Double?
  mut first_token_at : Double?
  mut done_at : Double?
  mut input_tokens : Int32?
  mut output_tokens : Int32?
  mut truncated : Bool
}

///|
pub fn ProviderTiming::new() -> ProviderTiming {
  {
    request_start: now_s(),
    headers_at: None,
    first_token_at: None,
    done_at: None,
    input_tokens: None,
    output_tokens: None,
    truncated: false,
  }
}

///|
pub fn now_s() -> Double {
  @async.now().to_double() / 1000.0
}

///|
pub struct ProviderErrorInfo {
  message : String
  status : Int32?
  retry_after : Double?
}

///|
/// Chat Completions compatible chat/vision provider (DeepSeek, Qwen/DashScope,
/// Doubao/Ark, Zhipu/GLM, Moonshot/Kimi, OpenAI, Gemini OpenAI-compatible,
/// generic openai-compatible).
pub struct ChatProvider {
  vendor : String
  model : String
  api_key : String?
  base_url : String
  name : String
  coordinate_space : String
}

///|
/// Realtime WebSocket provider (Gemini Live, OpenAI Realtime, Qwen Omni
/// Realtime), used as a streaming planner backend for text+screen input.
pub struct RealtimeProvider {
  protocol : RealtimeProtocol
  vendor : String
  model : String
  api_key : String?
  base_url : String
  name : String
  coordinate_space : String
}

///|
pub struct FakeProvider {
  model : String
  name : String
  scripts : Array[String]
  chunk : Int32
  delay_ms : Int32
  ttft_ms : Int32
  mut calls : Int32
  coordinate_space : String
}

///|
pub(all) enum Provider {
  Chat(ChatProvider)
  Realtime(RealtimeProvider)
  Fake(FakeProvider)
}

///|
pub let fake_demo_script : String = "say \"This is a dry run. I plan every click and key, and post nothing.\"\nmove 640 360\nclick 640 360\ntype \"hello from Freefall\"\ndone \"dry run finished, nothing was sent to your apps\"\n"

///|
pub let fake_default_script : String = "open \"Safari\"\nwait 500\ndone \"opened Safari (scripted)\"\n"

///|
fn fake_demo_script_for(frame : Frame?) -> String {
  let mut x = 640
  let mut y = 360
  match frame {
    Some(f) =>
      if x >= f.width || y >= f.height {
        x = f.width / 2
        y = f.height / 2
      }
    None => ()
  }
  "say \"This is a dry run. I plan every click and key, and post nothing.\"\nmove \{x} \{y}\nclick \{x} \{y}\ntype \"hello from Freefall\"\ndone \"dry run finished, nothing was sent to your apps\"\n"
}

///|
fn split_fake_scripts(raw_in : String) -> Array[String] {
  let mut raw = raw_in
  if raw.has_prefix("\u{feff}") {
    raw = raw.substring(start=1)
  }
  let parts = raw.split("\n---\n").to_array()
  let out : Array[String] = []
  for p in parts {
    let body = p.to_owned()
    let t = trim_str(body)
    if t.is_empty() {
      continue
    }
    let mut b = body
    while b.has_prefix("\n") {
      b = b.substring(start=1)
    }
    while b.has_suffix("\n") {
      b = b.substring(start=0, end=b.length() - 1)
    }
    out.push(b + "\n")
  }
  out
}

///|
pub fn make_fake_provider(
  model : String,
  script_raw : String?,
  chunk : Int32,
  delay_ms : Int32,
  ttft_ms : Int32,
) -> FakeProvider {
  let scripts = match script_raw {
    Some(raw) =>
      if trim_str(raw).is_empty() {
        if model == "demo" {
          [fake_demo_script]
        } else {
          [fake_default_script]
        }
      } else {
        let parts = split_fake_scripts(raw)
        if parts.is_empty() {
          [fake_default_script]
        } else {
          parts
        }
      }
    None =>
      if model == "demo" {
        [fake_demo_script]
      } else {
        [fake_default_script]
      }
  }
  {
    model,
    name: "fake:\{model}",
    scripts,
    chunk: if chunk > 0 {
      chunk
    } else {
      7
    },
    delay_ms,
    ttft_ms,
    calls: 0,
    coordinate_space: pixels_space,
  }
}

///|
pub async fn make_provider(cfg : Config) -> Result[Provider, String] {
  match validate_provider_spec(cfg.provider) {
    Err(e) => Err(e)
    Ok((vendor, model)) =>
      match provider_preset(vendor) {
        Err(e) => Err(e)
        Ok(preset) =>
          match preset.kind {
            Chat =>
              Ok(
                Provider::Chat({
                  vendor,
                  model,
                  api_key: resolve_provider_key(cfg, preset),
                  base_url: resolve_provider_base_url(cfg, preset),
                  name: provider_display(vendor, model),
                  coordinate_space: preset.coordinate_space,
                }),
              )
            Realtime =>
              match preset.protocol {
                Some(protocol) =>
                  Ok(
                    Provider::Realtime({
                      protocol,
                      vendor,
                      model,
                      api_key: resolve_provider_key(cfg, preset),
                      base_url: resolve_provider_base_url(cfg, preset),
                      name: provider_display(vendor, model),
                      coordinate_space: preset.coordinate_space,
                    }),
                  )
                None =>
                  Err(
                    "provider '\{vendor}' is missing a realtime protocol in the registry",
                  )
              }
            Fake => {
              let script_raw = match cfg.fake_script_path {
                Some(path) =>
                  try {
                    let data = @fs.read_file(path)
                    Some(data.text())
                  } catch {
                    _ => return Err("cannot read fake script file '\{path}'")
                  }
                None => None
              }
              Ok(
                Provider::Fake(
                  make_fake_provider(
                    model,
                    script_raw,
                    cfg.fake_chunk,
                    cfg.fake_delay_ms,
                    cfg.fake_ttft_ms,
                  ),
                ),
              )
            }
          }
      }
  }
}

///|
pub fn provider_error_message(e : ProviderErrorInfo) -> String {
  e.message
}

///|
pub fn provider_name(p : Provider) -> String {
  match p {
    Chat(c) => c.name
    Realtime(r) => r.name
    Fake(f) => f.name
  }
}

///|
pub fn provider_space(p : Provider) -> String {
  match p {
    Chat(c) => c.coordinate_space
    Realtime(r) => r.coordinate_space
    Fake(f) => f.coordinate_space
  }
}

///|
pub fn base64_encode(bytes : Bytes) -> String {
  let table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  let chars = table.to_array()
  let out = StringBuilder()
  let n = bytes.length()
  let mut i = 0
  while i + 2 < n {
    let a = bytes[i].to_int()
    let b = bytes[i + 1].to_int()
    let c = bytes[i + 2].to_int()
    out.write_char(chars[a >> 2])
    out.write_char(chars[((a & 3) << 4) | (b >> 4)])
    out.write_char(chars[((b & 15) << 2) | (c >> 6)])
    out.write_char(chars[c & 63])
    i += 3
  }
  let rem = n - i
  if rem == 1 {
    let a = bytes[i].to_int()
    out.write_char(chars[a >> 2])
    out.write_char(chars[(a & 3) << 4])
    out.write_string("==")
  } else if rem == 2 {
    let a = bytes[i].to_int()
    let b = bytes[i + 1].to_int()
    out.write_char(chars[a >> 2])
    out.write_char(chars[((a & 3) << 4) | (b >> 4)])
    out.write_char(chars[(b & 15) << 2])
    out.write_char('=')
  }
  out.to_string()
}

///|
/// Redact the configured key and token-shaped strings from an error message.
pub fn redact_text(text : String, key : String?) -> String {
  let mut out = text
  match key {
    Some(k) =>
      if k.length() >= 4 {
        out = out.replace_all(old=k, new="[redacted]")
      }
    None => ()
  }
  // Scrub sk-... token shapes.
  let cs = out.to_array()
  let sb = StringBuilder()
  let mut i = 0
  while i < cs.length() {
    if i + 3 <= cs.length() &&
      cs[i] == 's' &&
      cs[i + 1] == 'k' &&
      cs[i + 2] == '-' {
      let mut j = i + 3
      while j < cs.length() &&
            (is_ascii_alnum(cs[j]) || cs[j] == '_' || cs[j] == '-') {
        j += 1
      }
      if j - (i + 3) >= 10 {
        sb.write_string("[redacted]")
        i = j
        continue
      }
    }
    sb.write_char(cs[i])
    i += 1
  }
  sb.to_string()
}

///|
/// Split "https://host[:port]/prefix" into (origin, path_prefix).
pub fn split_base_url(base_url : String) -> (String, String) {
  let b = trim_str(base_url)
  let scheme_end = match b.find("://") {
    Some(i) => i + 3
    None => 0
  }
  let cs = b.to_array()
  let mut i = scheme_end
  while i < cs.length() && cs[i] != '/' && cs[i] != '?' && cs[i] != '#' {
    i += 1
  }
  if i < cs.length() {
    let origin = b.substring(start=0, end=i)
    let mut path = trim_str(b.substring(start=i))
    while path.has_suffix("/") {
      path = trim_str(path.substring(start=0, end=path.length() - 1))
    }
    (origin, path)
  } else {
    (b, "")
  }
}

///|
fn error_text_from_body(body : String, key : String?) -> String {
  let parsed = @json.parse(body) catch { _ => Json::null() }
  let msg = match parsed {
    Json::Object(o) =>
      match o.get("error") {
        Some(Json::Object(eo)) =>
          match eo.get("message") {
            Some(Json::String(m)) => m
            _ =>
              match eo.get("type") {
                Some(Json::String(t)) => t
                _ => body
              }
          }
        Some(Json::String(s)) => s
        _ => body
      }
    _ => body
  }
  let clean = redact_text(msg, key)
  if clean.length() > 400 {
    clean.substring(start=0, end=400)
  } else {
    clean
  }
}

///|
fn parse_retry_after(v : String?) -> Double? {
  match v {
    None => None
    Some(s) =>
      try {
        let x = @string.parse_double(trim_str(s))
        if x >= 0.0 {
          Some(x)
        } else {
          None
        }
      } catch {
        _ => None
      }
  }
}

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
  if p.vendor == "deepseek" {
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
  let headers : Map[@http.CaseInsensitiveString, String] = {
    "content-type": "application/json",
    "authorization": "Bearer " + key,
    "user-agent": "kb/0.1",
  }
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
                    _ => "DeepSeek stream error"
                  }
                  return Err({
                    message: "deepseek error: " + redact_text(m, Some(key)),
                    status: None,
                    retry_after: None,
                  })
                }
                Some(Json::String(s)) =>
                  return Err({
                    message: "deepseek error: " + redact_text(s, Some(key)),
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

///|
/// Tiny non-streaming/one-turn request for `kb doctor --ping` and model tests.
pub async fn provider_ping(
  cfg : Config,
  spec : String,
) -> Result[String, ProviderErrorInfo] {
  let (vendor, model) = match validate_provider_spec(spec) {
    Ok(v) => v
    Err(e) => return Err({ message: e, status: None, retry_after: None })
  }
  let preset = match provider_preset(vendor) {
    Ok(p) => p
    Err(e) => return Err({ message: e, status: None, retry_after: None })
  }
  match preset.kind {
    Fake => Ok("fake provider needs no network")
    Realtime => {
      let protocol = match preset.protocol {
        Some(p) => p
        None => return Err({ message: "missing realtime protocol", status: None, retry_after: None })
      }
      let display = provider_display(vendor, model)
      let rp : RealtimeProvider = {
        protocol,
        vendor,
        model,
        api_key: resolve_provider_key(cfg, preset),
        base_url: resolve_provider_base_url(cfg, preset),
        name: display,
        coordinate_space: preset.coordinate_space,
      }
      let text = Ref("")
      let on_chunk : async (String) -> Unit = chunk => {
        text.val = text.val + chunk
      }
      let res = realtime_stream(
        rp,
        [user_message("Reply with the single word: pong")],
        None,
        32,
        ProviderTiming::new(),
        on_chunk,
      )
      match res {
        Err(e) => Err(e)
        Ok(_) =>
          if trim_str(text.val).is_empty() {
            Err({ message: "empty reply from " + display, status: None, retry_after: None })
          } else {
            Ok(trim_str(text.val))
          }
      }
    }
    Chat => {
      let base_url = resolve_provider_base_url(cfg, preset)
      if trim_str(base_url).is_empty() {
        return Err({
          message: "no base URL for " + provider_display(vendor, model) + " (set KB_BASE_URL for openai-compatible)",
          status: None,
          retry_after: None,
        })
      }
      let key = match resolve_provider_key(cfg, preset) {
        Some(k) if !trim_str(k).is_empty() => trim_str(k)
        _ =>
          return Err({
            message: "no API key for " + provider_display(vendor, model) + " (set one of: " + preset.key_envs.join(", ") + ")",
            status: None,
            retry_after: None,
          })
      }
      let (origin, path_prefix) = split_base_url(base_url)
      let path = path_prefix + "/chat/completions"
      let msg_map : Map[String, Json] = {
        "model": Json::string(model),
        "messages": Json::array([
          Json::object({
            "role": Json::string("user"),
            "content": Json::string("Reply with the single word: pong"),
          }),
        ]),
        "stream": Json::boolean(false),
        "max_tokens": Json::number(16.0),
      }
      if vendor == "deepseek" {
        msg_map["thinking"] = Json::object({ "type": Json::string("disabled") })
      }
      let payload = Json::object(msg_map).stringify()
      let headers : Map[@http.CaseInsensitiveString, String] = {
        "content-type": "application/json",
        "authorization": "Bearer " + key,
        "user-agent": "kb/0.1",
      }
      let client = @http.Client(origin) catch {
        e =>
          return Err({
            message: "connection to " + provider_display(vendor, model) + " failed: " +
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
            message: "request to " + provider_display(vendor, model) + " failed: " + redact_text(e.to_string(), Some(key)),
            status: None,
            retry_after: None,
          })
      }
      let body = client.read_all().text() catch { _ => "" }
      if response.code >= 400 {
        return Err({
          message: "HTTP \{response.code}: " +
          error_text_from_body(body, Some(key)),
          status: Some(response.code),
          retry_after: None,
        })
      }
      let parsed = @json.parse(body) catch { _ => Json::null() }
      let reply = match parsed {
        Json::Object(o) =>
          match o.get("choices") {
            Some(Json::Array(ch)) =>
              if ch.length() > 0 {
                match ch[0] {
                  Json::Object(c) =>
                    match c.get("message") {
                      Some(Json::Object(m)) =>
                        match m.get("content") {
                          Some(Json::String(s)) => Some(s)
                          _ => None
                        }
                      _ => None
                    }
                  _ => None
                }
              } else {
                None
              }
            _ => None
          }
        _ => None
      }
      match reply {
        Some(r) =>
          if trim_str(r).is_empty() {
            Err({
              message: "empty reply from " + provider_display(vendor, model),
              status: Some(response.code),
              retry_after: None,
            })
          } else {
            Ok(trim_str(r))
          }
        None =>
          Err({
            message: "no content in " + provider_display(vendor, model) + " ping reply",
            status: Some(response.code),
            retry_after: None,
          })
      }
    }
  }
}

///|
pub async fn deepseek_ping(
  cfg : Config,
  spec : String,
) -> Result[String, ProviderErrorInfo] {
  provider_ping(cfg, spec)
}

///|
/// Decide whether a failed model call is a transient blip worth one retry.
pub fn blip_delay(err : ProviderErrorInfo) -> Double? {
  match err.status {
    Some(429) | Some(500) | Some(502) | Some(503) | Some(504) => {
      let w = match err.retry_after {
        Some(r) => r
        None => 1.0
      }
      Some(if w > 5.0 { 5.0 } else { w })
    }
    _ =>
      if err.status is None &&
        !err.message.contains("no DeepSeek API key") &&
        !err.message.contains("no API key") &&
        !err.message.contains("no base URL") &&
        !err.message.contains("sent no stream events") {
        Some(1.0)
      } else {
        None
      }
  }
}

///|
pub fn next_step_hint(err : ProviderErrorInfo) -> String? {
  match err.status {
    Some(401) | Some(403) =>
      Some(
        "Re-enter the key in the environment (DEEPSEEK_API_KEY) and try again.",
      )
    Some(429) => Some("Wait a minute and try again.")
    Some(500) | Some(502) | Some(503) | Some(504) =>
      Some("Try again in a minute.")
    _ =>
      if err.status is None && err.message.contains("connection") {
        Some("Check your connection or proxy, then try again.")
      } else {
        None
      }
  }
}

///|
/// Optional: attach a JPEG/PNG file as the frame for every turn and read its
/// pixel dimensions from the file header.
pub async fn load_image_frame(
  path : String,
  t : Double,
  seq : Int32,
) -> Result[Frame, String] {
  let data = @fs.read_file(path) catch {
    _ => return Err("cannot read image '\{path}'")
  }
  let bytes = data.binary()
  let (w, h) = image_dimensions(bytes)
  let b64 = base64_encode(bytes)
  let mime = if is_png(bytes) { "image/png" } else { "image/jpeg" }
  let f = Frame::new(w, h, t, seq)
  f.image_b64 = Some(b64)
  f.mime = mime
  Ok(f)
}

///|
fn is_png(bytes : Bytes) -> Bool {
  bytes.length() >= 8 &&
  bytes[0] == 0x89 &&
  bytes[1] == 0x50 &&
  bytes[2] == 0x4E &&
  bytes[3] == 0x47
}

///|
fn be16(bytes : Bytes, i : Int32) -> Int32 {
  bytes[i].to_int() * 256 + bytes[i + 1].to_int()
}

///|
fn be32(bytes : Bytes, i : Int32) -> Int32 {
  bytes[i].to_int() * 16777216 +
  bytes[i + 1].to_int() * 65536 +
  bytes[i + 2].to_int() * 256 +
  bytes[i + 3].to_int()
}

///|
/// Read width/height from PNG IHDR or JPEG SOF markers; fallback 1280x720.
pub fn image_dimensions(bytes : Bytes) -> (Int32, Int32) {
  let n = bytes.length()
  if is_png(bytes) && n >= 24 {
    return (be32(bytes, 16), be32(bytes, 20))
  }
  if n > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
    let mut i = 2
    while i + 9 < n {
      if bytes[i] != 0xFF {
        i += 1
        continue
      }
      let mut marker = bytes[i + 1].to_int()
      while marker == 0xFF && i + 2 < n {
        i += 1
        marker = bytes[i + 1].to_int()
      }
      if marker == 0xD8 || marker == 0xD9 || (marker >= 0xD0 && marker <= 0xD7) {
        i += 2
        continue
      }
      if i + 3 >= n {
        break
      }
      let seg_len = be16(bytes, i + 2)
      let is_sof = (marker >= 0xC0 && marker <= 0xC3) ||
        (marker >= 0xC5 && marker <= 0xC7) ||
        (marker >= 0xC9 && marker <= 0xCB) ||
        (marker >= 0xCD && marker <= 0xCF)
      if is_sof && i + 8 < n {
        let h = be16(bytes, i + 5)
        let w = be16(bytes, i + 7)
        if w > 0 && h > 0 {
          return (w, h)
        }
      }
      if seg_len < 2 {
        break
      }
      i += 2 + seg_len
    }
  }
  (1280, 720)
}
