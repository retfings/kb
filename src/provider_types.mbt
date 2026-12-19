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
  disable_thinking : Bool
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
let fake_demo_script : String = "say \"This is a dry run. I plan every click and key, and post nothing.\"\nmove 640 360\nclick 640 360\ntype \"hello from Freefall\"\ndone \"dry run finished, nothing was sent to your apps\"\n"

///|
let fake_default_script : String = "open \"Safari\"\nwait 500\ndone \"opened Safari (scripted)\"\n"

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
                  disable_thinking: preset.disable_thinking,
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
