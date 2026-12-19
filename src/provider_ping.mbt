///|
/// Tiny non-streaming/one-turn request for `kb doctor --ping` and model tests.
pub async fn provider_ping(
  cfg : Config,
  spec : String,
) -> Result[String, ProviderErrorInfo] {
  let (vendor, model) = match validate_provider_spec(spec) {
    Ok(v) => v
    Err(e) => return Err({ message: e, status: None, retry_after: None, })
  }
  let preset = match provider_preset(vendor) {
    Ok(p) => p
    Err(e) => return Err({ message: e, status: None, retry_after: None, })
  }
  match preset.kind {
    Fake => Ok("fake provider needs no network")
    Realtime => {
      let protocol = match preset.protocol {
        Some(p) => p
        None =>
          return Err({
            message: "missing realtime protocol",
            status: None,
            retry_after: None,
          })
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
            Err({
              message: "empty reply from " + display,
              status: None,
              retry_after: None,
            })
          } else {
            Ok(trim_str(text.val))
          }
      }
    }
    Chat => {
      let base_url = resolve_provider_base_url(cfg, preset)
      if trim_str(base_url).is_empty() {
        return Err({
          message: "no base URL for " +
          provider_display(vendor, model) +
          " (set KB_BASE_URL for openai-compatible)",
          status: None,
          retry_after: None,
        })
      }
      let key = match resolve_provider_key(cfg, preset) {
        Some(k) if !trim_str(k).is_empty() => trim_str(k)
        _ =>
          return Err({
            message: "no API key for " +
            provider_display(vendor, model) +
            " (set one of: " +
            preset.key_envs.join(", ") +
            ")",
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
      if preset.disable_thinking {
        msg_map["thinking"] = Json::object({ "type": Json::string("disabled") })
      }
      let payload = Json::object(msg_map).stringify()
      let headers = chat_headers(key)
      let client = @http.Client(origin) catch {
        e =>
          return Err({
            message: "connection to " +
            provider_display(vendor, model) +
            " failed: " +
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
            message: "request to " +
            provider_display(vendor, model) +
            " failed: " +
            redact_text(e.to_string(), Some(key)),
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
            message: "no content in " +
            provider_display(vendor, model) +
            " ping reply",
            status: Some(response.code),
            retry_after: None,
          })
      }
    }
  }
}

///|
/// Decide whether a failed model call is a transient blip worth one retry.
fn blip_delay(err : ProviderErrorInfo) -> Double? {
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
fn next_step_hint(err : ProviderErrorInfo) -> String? {
  match err.status {
    Some(401) | Some(403) =>
      Some("Re-enter the provider API key in the environment and try again.")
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
/// Extract structured error info (HTTP status) from a provider error message.
pub fn provider_error_from_message(message : String) -> ProviderErrorInfo {
  let low = message.to_lower()
  let status = if low.contains("http 429") {
    Some(429)
  } else if low.contains("http 500") {
    Some(500)
  } else if low.contains("http 502") {
    Some(502)
  } else if low.contains("http 503") {
    Some(503)
  } else if low.contains("http 504") {
    Some(504)
  } else {
    None
  }
  { message, status, retry_after: None, }
}

///|
/// Whether a provider error message looks like a transient blip worth retrying.
pub fn is_transient_error(message : String) -> Bool {
  let low = message.to_lower()
  match provider_error_from_message(message).status {
    Some(429 | 500 | 502 | 503 | 504) => true
    _ =>
      low.contains("timed out") ||
      low.contains("timeout") ||
      low.contains("connection") ||
      low.contains("readerclosed") ||
      low.contains("stream failed")
  }
}
