///|
/// Realtime WebSocket provider adapters used as streaming planner backends.
/// Implemented protocols:
/// - Gemini Live (BidiGenerateContent): setup + clientContent JSON frames
///   (Gemini Live / Gemini 3.8 Live)
/// - OpenAI Realtime event protocol: OpenAI Realtime, Qwen Omni Realtime,
///   Grok Voice 3.0 (OpenAI-compatible endpoint), Nova 2 Sonic via an
///   OpenAI-Realtime-compatible gateway (LiteLLM), and Azure Voice Live.
/// - GPT-Live (`/v1/live/sessions`): session.start + instructions/commentary
///   append + silence audio + output transcript deltas (realtime_openai_live.mbt)
/// - Doubao Seed Realtime 1.0 (realtime_doubao.mbt)
/// - Baidu RTC 大模型实时互动 text-prefix WebSocket protocol (realtime_baidu.mbt)
///
/// A session takes the planner messages (system instructions + latest user
/// context) and an optional screenshot, sends one turn as text + inline image,
/// and streams the model's text reply through `on_chunk`. Full-duplex audio
/// input/output is a separate transport layer; this adapter reuses the same
/// vendor presets and provider abstraction for the existing planner loop.

///|
fn rt_err(msg : String) -> ProviderErrorInfo {
  { message: msg, status: None, retry_after: None, }
}

///|
fn rt_obj(j : Json, key : String) -> Map[String, Json]? {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::Object(x)) => Some(x)
        _ => None
      }
    _ => None
  }
}

///|
fn rt_str(j : Json, key : String) -> String? {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn rt_bool(j : Json, key : String) -> Bool? {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::True) => Some(true)
        Some(Json::False) => Some(false)
        _ => None
      }
    _ => None
  }
}

///|
fn rt_has(j : Json, key : String) -> Bool {
  match j {
    Json::Object(m) => m.contains(key)
    _ => false
  }
}

///|
fn rt_error_message(j : Json) -> String? {
  match rt_obj(j, "error") {
    Some(e) =>
      match rt_str(Json::object(e), "message") {
        Some(m) => Some(m)
        None =>
          match rt_str(j, "message") {
            Some(m) => Some(m)
            None => Some("realtime API error")
          }
      }
    None =>
      match rt_str(j, "error") {
        Some(s) => Some(s)
        None =>
          if rt_str(j, "type") == Some("error") {
            match rt_str(j, "message") {
              Some(m) => Some(m)
              None => Some("realtime API error")
            }
          } else {
            None
          }
      }
  }
}

///|
fn rt_url_encode(s : String) -> String {
  let bytes = @utf8.encode(s)
  let hex = "0123456789ABCDEF"
  let hc = hex.to_array()
  let sb = StringBuilder()
  let n = bytes.length()
  let mut i = 0
  while i < n {
    let b = bytes[i].to_int()
    let safe = (b >= 48 && b <= 57) ||
      (b >= 65 && b <= 90) ||
      (b >= 97 && b <= 122) ||
      b == 45 ||
      b == 46 ||
      b == 95 ||
      b == 126
    if safe {
      sb.write_char(Char::from_int(b))
    } else {
      sb.write_char('%')
      sb.write_char(hc[(b >> 4) & 15])
      sb.write_char(hc[b & 15])
    }
    i += 1
  }
  sb.to_string()
}

///|
fn rt_join_role(messages : Array[Message], role : String) -> String {
  let parts : Array[String] = []
  for m in messages {
    if m.role == role && !trim_str(m.content).is_empty() {
      parts.push(m.content)
    }
  }
  parts.join("\n")
}

///|
fn rt_last_user_text(messages : Array[Message]) -> String {
  let mut out = ""
  for m in messages {
    if m.role == "user" && !trim_str(m.content).is_empty() {
      out = m.content
    }
  }
  out
}

///|
fn rt_make_url(p : RealtimeProvider, key : String) -> String {
  match env_first(["KB_REALTIME_URL"]) {
    Some(v) => if !trim_str(v).is_empty() { return trim_str(v) }
    None => ()
  }
  let base = trim_str(p.base_url)
  let sep = if base.contains("?") { "&" } else { "?" }
  match p.protocol {
    GeminiLive => base + sep + "key=" + rt_url_encode(key)
    OpenAIRealtime | QwenRealtime =>
      base + sep + "model=" + rt_url_encode(p.model)
    AzureVoiceLive => {
      let api_version = env_first_nonempty(
        ["KB_AZURE_VOICE_LIVE_API_VERSION"],
        "2026-04-10",
      )
      let mut url = base
      if !url.contains("api-version=") {
        url = url +
          (if url.contains("?") { "&" } else { "?" }) +
          "api-version=" +
          rt_url_encode(api_version)
      }
      if !url.contains("model=") {
        url = url +
          (if url.contains("?") { "&" } else { "?" }) +
          "model=" +
          rt_url_encode(p.model)
      }
      url
    }
    OpenAILive => base
    DoubaoRealtime => base
    BaiduRealtime => base
  }
}

///|
/// Base64 of `n` zero bytes (e.g. silent PCM16 audio frames) without allocating.
fn rt_zero_bytes_b64(n : Int32) -> String {
  let groups = n / 3
  let rem = n % 3
  let sb = StringBuilder()
  for _ in 0..<groups {
    sb.write_string("AAAA")
  }
  if rem == 1 {
    sb.write_string("AA==")
  } else if rem == 2 {
    sb.write_string("AAA=")
  }
  sb.to_string()
}

///|
async fn rt_send(
  conn : @websocket.Conn,
  payload : Json,
  label : String,
) -> Result[Unit, ProviderErrorInfo] {
  conn.send_text(payload.stringify()) catch {
    e =>
      return Err(rt_err("realtime send " + label + " failed: " + e.to_string()))
  }
  Ok(())
}

///|
async fn rt_emit(
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
  text : String,
) -> Unit {
  if !text.is_empty() {
    if timing.first_token_at is None {
      timing.first_token_at = Some(now_s())
    }
    on_chunk(text)
  }
}

///|
/// Receive one WebSocket text frame, or None when the timeout expires.
async fn rt_recv_text_opt(
  conn : @websocket.Conn,
  timeout_ms : Int32,
) -> Result[String?, ProviderErrorInfo] {
  let msg_opt = @async.with_timeout_opt(timeout_ms, () => conn.recv()) catch {
    e => return Err(rt_err("realtime receive failed: " + e.to_string()))
  }
  let msg = match msg_opt {
    Some(m) => m
    None => return Ok(None)
  }
  let text = msg.read_all().text() catch {
      e =>
        return Err(rt_err("realtime message decode failed: " + e.to_string()))
    }
  Ok(Some(text))
}

///|
async fn rt_recv_json_opt(
  conn : @websocket.Conn,
  timeout_ms : Int32,
) -> Result[Json?, ProviderErrorInfo] {
  let text = match rt_recv_text_opt(conn, timeout_ms) {
    Ok(Some(t)) => t
    Ok(None) => return Ok(None)
    Err(e) => return Err(e)
  }
  let parsed = @json.parse(text[:]) catch {
    _ => return Err(rt_err("realtime server sent invalid JSON"))
  }
  Ok(Some(parsed))
}

///|
async fn rt_recv_json(
  conn : @websocket.Conn,
  timeout_ms : Int32,
) -> Result[Json, ProviderErrorInfo] {
  match rt_recv_json_opt(conn, timeout_ms) {
    Ok(Some(j)) => Ok(j)
    Ok(None) => Err(rt_err("realtime receive timed out"))
    Err(e) => Err(e)
  }
}

///|
async fn rt_gemini_turn(
  conn : @websocket.Conn,
  p : RealtimeProvider,
  sys : String,
  user : String,
  frame : Frame?,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  let model = if p.model.has_prefix("models/") {
    p.model
  } else {
    "models/" + p.model
  }
  let sys_text = if trim_str(sys).is_empty() {
    "You are a helpful assistant."
  } else {
    sys
  }
  let setup : Map[String, Json] = {
    "model": Json::string(model),
    "generationConfig": Json::object({
      "responseModalities": Json::array([Json::string("TEXT")]),
    }),
    "systemInstruction": Json::object({
      "parts": Json::array([Json::object({ "text": Json::string(sys_text) })]),
    }),
  }
  match rt_send(conn, Json::object({ "setup": Json::object(setup) }), "setup") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut ready = false
  while !ready {
    let ev = match rt_recv_json(conn, 15000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("Gemini Live error: " + m))
      None => ()
    }
    if rt_has(ev, "setupComplete") {
      ready = true
    }
  }
  let parts : Array[Json] = [Json::object({ "text": Json::string(user) })]
  match frame {
    Some(f) =>
      match f.image_b64 {
        Some(b64) =>
          if !b64.is_empty() {
            parts.push(
              Json::object({
                "inlineData": Json::object({
                  "mimeType": Json::string(f.mime),
                  "data": Json::string(b64),
                }),
              }),
            )
          }
        None => ()
      }
    None => ()
  }
  let turn = Json::object({
    "clientContent": Json::object({
      "turns": Json::array([
        Json::object({
          "role": Json::string("user"),
          "parts": Json::array(parts),
        }),
      ]),
      "turnComplete": Json::boolean(true),
    }),
  })
  match rt_send(conn, turn, "turn") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut done = false
  while !done {
    let ev = match rt_recv_json(conn, 30000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("Gemini Live error: " + m))
      None => ()
    }
    match rt_obj(ev, "serverContent") {
      Some(sc) => {
        match rt_obj(Json::object(sc), "modelTurn") {
          Some(mt) =>
            match mt.get("parts") {
              Some(Json::Array(parts2)) =>
                for part in parts2 {
                  match rt_str(part, "text") {
                    Some(t) => rt_emit(timing, on_chunk, t)
                    None => ()
                  }
                }
              _ => ()
            }
          None => ()
        }
        if rt_bool(Json::object(sc), "turnComplete") == Some(true) {
          done = true
        }
      }
      None => ()
    }
  }
  Ok(())
}

///|
async fn rt_openai_turn(
  conn : @websocket.Conn,
  p : RealtimeProvider,
  sys : String,
  user : String,
  frame : Frame?,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  let session : Map[String, Json] = match p.protocol {
    QwenRealtime | AzureVoiceLive =>
      {
        "modalities": Json::array([Json::string("text")]),
        "instructions": Json::string(sys),
      }
    _ =>
      {
        "type": Json::string("realtime"),
        "output_modalities": Json::array([Json::string("text")]),
        "instructions": Json::string(sys),
      }
  }
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("session.update"),
        "session": Json::object(session),
      }),
      "session.update",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut ready = false
  while !ready {
    let ev = match rt_recv_json(conn, 15000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("realtime session error: " + m))
      None => ()
    }
    match rt_str(ev, "type") {
      Some("session.updated") => ready = true
      _ => ()
    }
  }
  let content : Array[Json] = [
    Json::object({
      "type": Json::string("input_text"),
      "text": Json::string(user),
    }),
  ]
  match frame {
    Some(f) =>
      match f.image_b64 {
        Some(b64) =>
          if !b64.is_empty() {
            content.push(
              Json::object({
                "type": Json::string("input_image"),
                "image_url": Json::string("data:\{f.mime};base64,\{b64}"),
              }),
            )
          }
        None => ()
      }
    None => ()
  }
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("conversation.item.create"),
        "item": Json::object({
          "type": Json::string("message"),
          "role": Json::string("user"),
          "content": Json::array(content),
        }),
      }),
      "item",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match
    rt_send(
      conn,
      Json::object({ "type": Json::string("response.create") }),
      "response.create",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut done = false
  while !done {
    let ev = match rt_recv_json(conn, 30000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("realtime response error: " + m))
      None => ()
    }
    let typ = match rt_str(ev, "type") {
      Some(t) => t
      None => ""
    }
    if typ == "response.output_text.delta" ||
      typ == "response.text.delta" ||
      typ == "response.audio_transcript.delta" ||
      typ == "response.output_audio_transcript.delta" {
      match rt_str(ev, "delta") {
        Some(d) => rt_emit(timing, on_chunk, d)
        None => ()
      }
    } else if typ == "response.output_text.done" || typ == "response.text.done" {
      match rt_str(ev, "text") {
        Some(t) =>
          if timing.first_token_at is None {
            rt_emit(timing, on_chunk, t)
          }
        None => ()
      }
    } else if typ == "response.done" ||
      typ == "response.completed" ||
      typ == "response.cancelled" {
      done = true
    }
  }
  Ok(())
}

///|
async fn realtime_stream(
  p : RealtimeProvider,
  messages : Array[Message],
  frame : Frame?,
  max_tokens : Int32,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  let _ = max_tokens
  timing.request_start = now_s()
  let key = match p.api_key {
    Some(k) => trim_str(k)
    None => ""
  }
  match p.protocol {
    BaiduRealtime => ()
    _ =>
      if key.is_empty() {
        return Err(
          rt_err("no API key for \{p.name} (set the provider key env var)"),
        )
      }
  }
  let sys = rt_join_role(messages, "system")
  let user = rt_last_user_text(messages)
  if trim_str(user).is_empty() {
    return Err(rt_err("no user message for \{p.name}"))
  }
  let url = rt_make_url(p, key)
  let headers : Map[@http.CaseInsensitiveString, String] = match p.protocol {
    GeminiLive | BaiduRealtime => Map([])
    DoubaoRealtime => { "X-Api-Key": key }
    AzureVoiceLive => { "api-key": key }
    OpenAIRealtime | QwenRealtime | OpenAILive =>
      { "authorization": "Bearer " + key }
  }
  let conn = @websocket.connect(url, headers~) catch {
    e =>
      return Err(
        rt_err(
          "connection to \{p.name} failed: " +
          redact_text(e.to_string(), Some(key)),
        ),
      )
  }
  defer conn.close()
  timing.headers_at = Some(now_s())
  let res = match p.protocol {
    GeminiLive => rt_gemini_turn(conn, p, sys, user, frame, timing, on_chunk)
    OpenAIRealtime | QwenRealtime | AzureVoiceLive =>
      rt_openai_turn(conn, p, sys, user, frame, timing, on_chunk)
    OpenAILive =>
      rt_openai_live_turn(conn, p, sys, user, frame, timing, on_chunk)
    DoubaoRealtime =>
      rt_doubao_turn(conn, p, sys, user, frame, timing, on_chunk)
    BaiduRealtime => rt_baidu_turn(conn, p, sys, user, frame, timing, on_chunk)
  }
  match res {
    Ok(_) => {
      timing.done_at = Some(now_s())
      Ok(())
    }
    Err(e) =>
      Err({
        message: redact_text(e.message, Some(key)),
        status: e.status,
        retry_after: e.retry_after,
      })
  }
}
