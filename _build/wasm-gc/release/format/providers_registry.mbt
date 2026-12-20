///|
/// Provider registry: one declarative catalog for chat-completions vendors,
/// realtime WebSocket vendors and the offline fake provider. Adding a vendor
/// should only require a preset entry plus (for a new wire protocol) an adapter
/// in `chat_provider.mbt` or `realtime_provider.mbt`.
#derive(Eq)
enum ProviderKind {
  Chat
  Realtime
  Fake
}

///|
pub(all) enum RealtimeProtocol {
  GeminiLive
  OpenAIRealtime
  QwenRealtime
  OpenAILive
  AzureVoiceLive
  DoubaoRealtime
  BaiduRealtime
}

///|
struct ProviderPreset {
  vendor : String
  kind : ProviderKind
  base_url : String
  key_envs : Array[String]
  default_model : String
  coordinate_space : String
  protocol : RealtimeProtocol?
  disable_thinking : Bool
}

///|
fn chat_preset(
  vendor : String,
  base_url : String,
  key_envs : Array[String],
  default_model : String,
) -> ProviderPreset {
  {
    vendor,
    kind: Chat,
    base_url,
    key_envs,
    default_model,
    coordinate_space: pixels_space,
    protocol: None,
    disable_thinking: vendor == "deepseek",
  }
}

///|
fn realtime_preset(
  vendor : String,
  base_url : String,
  key_envs : Array[String],
  default_model : String,
  protocol : RealtimeProtocol,
) -> ProviderPreset {
  {
    vendor,
    kind: Realtime,
    base_url,
    key_envs,
    default_model,
    coordinate_space: pixels_space,
    protocol: Some(protocol),
    disable_thinking: false,
  }
}

///|
fn provider_presets() -> Array[ProviderPreset] {
  [
    {
      vendor: "deepseek",
      kind: Chat,
      base_url: default_deepseek_base_url,
      key_envs: ["DEEPSEEK_API_KEY", "KB_DEEPSEEK_API_KEY", "KB_API_KEY"],
      default_model: "deepseek-flash",
      coordinate_space: norm1000_space,
      protocol: None,
      disable_thinking: true,
    },
    chat_preset(
      "openai",
      "https://api.openai.com/v1",
      ["OPENAI_API_KEY", "KB_API_KEY"],
      "",
    ),
    chat_preset(
      "qwen",
      "https://dashscope.aliyuncs.com/compatible-mode/v1",
      ["DASHSCOPE_API_KEY", "QWEN_API_KEY", "KB_API_KEY"],
      "",
    ),
    chat_preset(
      "doubao",
      "https://ark.cn-beijing.volces.com/api/v3",
      ["ARK_API_KEY", "DOUBAO_API_KEY", "KB_API_KEY"],
      "",
    ),
    chat_preset(
      "zhipu",
      "https://open.bigmodel.cn/api/paas/v4",
      ["ZHIPU_API_KEY", "GLM_API_KEY", "KB_API_KEY"],
      "",
    ),
    chat_preset(
      "moonshot",
      "https://api.moonshot.cn/v1",
      ["MOONSHOT_API_KEY", "KIMI_API_KEY", "KB_API_KEY"],
      "",
    ),
    chat_preset(
      "gemini",
      "https://generativelanguage.googleapis.com/v1beta/openai",
      ["GEMINI_API_KEY", "GOOGLE_API_KEY", "KB_API_KEY"],
      "",
    ),
    chat_preset("openai-compatible", "", ["KB_API_KEY", "OPENAI_API_KEY"], ""),
    realtime_preset(
      "gemini-live",
      "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent",
      ["GEMINI_API_KEY", "GOOGLE_API_KEY"],
      "gemini-live-1",
      GeminiLive,
    ),
    realtime_preset(
      "gemini-3.8-live",
      "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent",
      ["GEMINI_API_KEY", "GOOGLE_API_KEY", "KB_API_KEY"],
      "gemini-3.8-live",
      GeminiLive,
    ),
    realtime_preset(
      "openai-live",
      "wss://api.openai.com/v1/live/sessions",
      ["OPENAI_API_KEY", "KB_API_KEY"],
      "gpt-live-1.2",
      OpenAILive,
    ),
    realtime_preset(
      "openai-realtime",
      "wss://api.openai.com/v1/realtime",
      ["OPENAI_API_KEY", "KB_API_KEY"],
      "gpt-realtime-2.1-mini",
      OpenAIRealtime,
    ),
    realtime_preset(
      "grok-voice",
      "wss://api.grok.com/v1/realtime",
      ["XAI_API_KEY", "GROK_API_KEY", "KB_API_KEY"],
      "grok-voice-3.0",
      OpenAIRealtime,
    ),
    realtime_preset(
      "nova-sonic",
      "",
      ["KB_NOVA_SONIC_API_KEY", "LITELLM_API_KEY", "KB_API_KEY"],
      "bedrock/amazon.nova-2-sonic-v1:0",
      OpenAIRealtime,
    ),
    realtime_preset(
      "azure-voice-live",
      "",
      [
        "AZURE_VOICE_LIVE_API_KEY", "AZURE_SPEECH_KEY", "AZURE_OPENAI_API_KEY", "KB_API_KEY",
      ],
      "gpt-realtime",
      AzureVoiceLive,
    ),
    realtime_preset(
      "qwen-realtime",
      "wss://dashscope.aliyuncs.com/api-ws/v1/realtime",
      ["DASHSCOPE_API_KEY", "QWEN_API_KEY", "KB_API_KEY"],
      "qwen3.8-omni-flash-realtime",
      QwenRealtime,
    ),
    realtime_preset(
      "doubao-realtime",
      "wss://openspeech.bytedance.com/api/v3/realtime",
      ["DOUBAO_REALTIME_API_KEY", "VOLC_SPEECH_API_KEY", "KB_API_KEY"],
      "1.3.0.0",
      DoubaoRealtime,
    ),
    realtime_preset(
      "baidu-realtime",
      "",
      ["BAIDU_RTC_AK", "BAIDU_RTC_TOKEN", "KB_API_KEY"],
      "ernie-realtime",
      BaiduRealtime,
    ),
    {
      vendor: "fake",
      kind: Fake,
      base_url: "",
      key_envs: [],
      default_model: "scripted",
      coordinate_space: pixels_space,
      protocol: None,
      disable_thinking: false,
    },
  ]
}

///|
/// Realtime / Live provider capability catalog (用于 `kb providers` 与 `kb doctor`)。
pub fn realtime_catalog_lines() -> Array[String] {
  [
    "Realtime / Live models (vendor:model; voice / video / full-duplex / tools):",
    "  gemini-3.8-live    Gemini 3.8 Live        语音=支持 视频=支持 全双工=支持 工具=支持          key: GEMINI_API_KEY / GOOGLE_API_KEY",
    "  openai-live        GPT-Live-1.2            语音=支持 视频=支持(WebRTC) 全双工=支持 工具=支持委派 key: OPENAI_API_KEY",
    "  grok-voice         Grok Voice 3.0          语音=支持 视频=未确认 全双工=支持语音流 工具=支持    key: XAI_API_KEY / GROK_API_KEY",
    "  nova-sonic         Amazon Nova 2 Sonic     语音=支持 视频=未确认 全双工=支持 工具=支持          key: KB_NOVA_SONIC_API_KEY / LITELLM_API_KEY",
    "  azure-voice-live   Azure Voice Live        语音=支持 视频=视集成方案 全双工=视模型方案 工具=支持 key: AZURE_VOICE_LIVE_API_KEY",
    "  doubao-realtime    豆包 Seed Realtime 1.0  语音=支持 视频=支持 全双工=支持 工具=视版本        key: DOUBAO_REALTIME_API_KEY",
    "  qwen-realtime      Qwen Omni Realtime      语音=支持 视频=支持 全双工=支持 工具=支持          key: DASHSCOPE_API_KEY / QWEN_API_KEY",
    "  baidu-realtime     百度实时互动            语音=支持 视频=支持 全双工=视集成方案 工具=支持    key: BAIDU_RTC_AK + BAIDU_RTC_SK / KB_BAIDU_REALTIME_URL",
    "  gemini-live        Gemini Live (legacy alias) key: GEMINI_API_KEY / GOOGLE_API_KEY",
    "  openai-realtime    OpenAI Realtime (gpt-realtime-2.1) key: OPENAI_API_KEY / KB_API_KEY",
    "", "Realtime endpoints via env: KB_OPENAI_LIVE_URL, KB_GROK_REALTIME_URL, KB_NOVA_SONIC_URL,",
    "  KB_AZURE_VOICE_LIVE_URL or AZURE_VOICE_LIVE_RESOURCE, KB_DOUBAO_REALTIME_URL,",
    "  KB_BAIDU_REALTIME_URL or BAIDU_RTC_APP_ID + BAIDU_RTC_AK + BAIDU_RTC_SK.",
  ]
}

///|
/// Vendor-specific endpoint discovery (the global KB_REALTIME_URL override
/// is handled before this in resolve_provider_base_url).
fn realtime_base_url_from_env(vendor : String) -> String? {
  match vendor {
    "gemini-3.8-live" =>
      match env_first(["KB_GEMINI_LIVE_URL"]) {
        Some(v) => Some(trim_str(v))
        None => None
      }
    "openai-live" =>
      match env_first(["KB_OPENAI_LIVE_URL"]) {
        Some(v) => Some(trim_str(v))
        None => None
      }
    "grok-voice" =>
      match env_first(["KB_GROK_REALTIME_URL"]) {
        Some(v) => Some(trim_str(v))
        None => None
      }
    "nova-sonic" =>
      match env_first(["KB_NOVA_SONIC_URL", "KB_NOVA_REALTIME_URL"]) {
        Some(v) => Some(trim_str(v))
        None => None
      }
    "azure-voice-live" => {
      match
        env_first([
          "KB_AZURE_VOICE_LIVE_URL", "AZURE_VOICE_LIVE_URL", "AZURE_VOICE_LIVE_ENDPOINT",
        ]) {
        Some(v) => return Some(trim_str(v))
        None => ()
      }
      match env_first(["AZURE_VOICE_LIVE_RESOURCE", "AZURE_SPEECH_RESOURCE"]) {
        Some(r) =>
          Some(
            "wss://" +
            trim_str(r) +
            ".services.ai.azure.com/voice-live/realtime",
          )
        None => None
      }
    }
    "doubao-realtime" =>
      match env_first(["KB_DOUBAO_REALTIME_URL"]) {
        Some(v) => Some(trim_str(v))
        None => None
      }
    "baidu-realtime" => {
      match env_first(["KB_BAIDU_REALTIME_URL"]) {
        Some(v) => return Some(trim_str(v))
        None => ()
      }
      let format = env_first_nonempty(["BAIDU_RTC_AUDIO_FORMAT"], "raw16k")
      let app = env_first(["BAIDU_RTC_APP_ID"])
      let token = env_first(["BAIDU_RTC_TOKEN"])
      let instance = env_first(["BAIDU_RTC_INSTANCE_ID"])
      let ak = env_first(["BAIDU_RTC_AK"])
      let sk = env_first(["BAIDU_RTC_SK"])
      let mut url : String? = None
      match app {
        Some(a) => {
          // Connection mode 1: pre-created interaction instance (app id + instance id + token).
          match token {
            Some(t) =>
              match instance {
                Some(id) =>
                  url = Some(
                    "wss://rtc-aiotgw.exp.bcelive.com/v1/realtime?a=" +
                    rt_url_encode(trim_str(a)) +
                    "&id=" +
                    rt_url_encode(trim_str(id)) +
                    "&t=" +
                    rt_url_encode(trim_str(t)) +
                    "&ac=" +
                    rt_url_encode(trim_str(format)),
                  )
                None => ()
              }
            None => ()
          }
          // Connection mode 2: AK/SK in query string.
          match ak {
            Some(akv) =>
              match sk {
                Some(skv) =>
                  if url is None {
                    url = Some(
                      "wss://rtc-aiotgw.exp.bcelive.com/v1/realtime?a=" +
                      rt_url_encode(trim_str(a)) +
                      "&ak=" +
                      rt_url_encode(trim_str(akv)) +
                      "&sk=" +
                      rt_url_encode(trim_str(skv)) +
                      "&ac=" +
                      rt_url_encode(trim_str(format)),
                    )
                  }
                None => ()
              }
            None => ()
          }
        }
        None => ()
      }
      url
    }
    _ => None
  }
}

///|
fn provider_vendor_names() -> String {
  let names : Array[String] = []
  for p in provider_presets() {
    names.push(p.vendor)
  }
  names.join(", ")
}

///|
fn provider_preset(vendor : String) -> Result[ProviderPreset, String] {
  for p in provider_presets() {
    if p.vendor == vendor {
      return Ok(p)
    }
  }
  Err(
    "unknown provider '\{vendor}'. Supported providers: \{provider_vendor_names()} (use vendor:model, e.g. deepseek:deepseek-flash, qwen:qwen3.5-plus, gemini-live:gemini-live-1, fake:demo).",
  )
}

///|
pub fn provider_enabled(vendor : String) -> Bool {
  for p in provider_presets() {
    if p.vendor == vendor {
      return true
    }
  }
  false
}

///|
/// Validate a provider spec. Returns (vendor, model) or a clear error.
pub fn validate_provider_spec(
  spec : String,
) -> Result[(String, String), String] {
  let (vendor, model) = split_spec(spec)
  if vendor.is_empty() {
    return Err(
      "no provider set. Use vendor:model, e.g. deepseek:deepseek-flash, qwen:qwen3.5-plus, gemini-live:gemini-live-1 or fake:demo.",
    )
  }
  let preset = match provider_preset(vendor) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  let m = trim_str(model)
  if m.is_empty() {
    if trim_str(preset.default_model).is_empty() {
      return Err(
        "provider '\{vendor}' requires a model, e.g. \{vendor}:<model>",
      )
    }
    return Ok((vendor, trim_str(preset.default_model)))
  }
  Ok((vendor, m))
}

///|
/// Resolve the API key for a preset from its vendor env vars (first match),
/// then fall back to the legacy DeepSeek config field for deepseek.
fn resolve_provider_key(cfg : Config, preset : ProviderPreset) -> String? {
  for name in preset.key_envs {
    match env_first([name]) {
      Some(v) => if !trim_str(v).is_empty() { return Some(trim_str(v)) }
      None => ()
    }
  }
  if preset.vendor == "deepseek" {
    match cfg.api_key {
      Some(k) => if !trim_str(k).is_empty() { return Some(trim_str(k)) }
      None => ()
    }
  }
  None
}

///|
/// Resolve the base URL/WebSocket endpoint. Explicit env overrides win:
/// `KB_PROVIDER_BASE_URL` / `KB_BASE_URL` for chat, `KB_REALTIME_URL` for
/// realtime; DeepSeek keeps the legacy cfg.base_url / KB_DEEPSEEK_BASE_URL.
fn resolve_provider_base_url(cfg : Config, preset : ProviderPreset) -> String {
  match env_first(["KB_PROVIDER_BASE_URL"]) {
    Some(v) => return trim_str(v)
    None => ()
  }
  match preset.kind {
    Realtime => {
      match env_first(["KB_REALTIME_URL"]) {
        Some(v) => return trim_str(v)
        None => ()
      }
      match realtime_base_url_from_env(preset.vendor) {
        Some(v) => return v
        None => ()
      }
      preset.base_url
    }
    Chat => {
      match env_first(["KB_BASE_URL"]) {
        Some(v) =>
          if preset.vendor == "openai-compatible" || !trim_str(v).is_empty() {
            return trim_str(v)
          }
        None => ()
      }
      if preset.vendor == "deepseek" && !trim_str(cfg.base_url).is_empty() {
        return trim_str(cfg.base_url)
      }
      preset.base_url
    }
    Fake => ""
  }
}

///|
pub fn provider_key_present(spec : String) -> Bool {
  let (vendor, _) = split_spec(spec)
  match provider_preset(vendor) {
    Ok(preset) =>
      if preset.kind == Fake {
        true
      } else if preset.vendor == "baidu-realtime" {
        env_first(["KB_BAIDU_REALTIME_URL", "BAIDU_RTC_AK", "BAIDU_RTC_TOKEN"]).is_some() ||
        (
          env_first(["BAIDU_RTC_APP_ID"]).is_some() &&
          env_first(["BAIDU_RTC_SK"]).is_some()
        )
      } else {
        env_first(preset.key_envs).is_some()
      }
    Err(_) => false
  }
}
