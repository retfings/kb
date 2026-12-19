///|
/// Provider registry: one declarative catalog for chat-completions vendors,
/// realtime WebSocket vendors and the offline fake provider. Adding a vendor
/// should only require a preset entry plus (for a new wire protocol) an adapter
/// in `providers.mbt` or `realtime_provider.mbt`.
#derive(Eq)
pub(all) enum ProviderKind {
  Chat
  Realtime
  Fake
}

///|
pub(all) enum RealtimeProtocol {
  GeminiLive
  OpenAIRealtime
  QwenRealtime
}

///|
pub struct ProviderPreset {
  vendor : String
  kind : ProviderKind
  base_url : String
  key_envs : Array[String]
  default_model : String
  coordinate_space : String
  protocol : RealtimeProtocol?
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
  }
}

///|
pub fn provider_presets() -> Array[ProviderPreset] {
  [
    {
      vendor: "deepseek",
      kind: Chat,
      base_url: default_deepseek_base_url,
      key_envs: ["DEEPSEEK_API_KEY", "KB_DEEPSEEK_API_KEY", "KB_API_KEY"],
      default_model: "deepseek-flash",
      coordinate_space: norm1000_space,
      protocol: None,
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
    chat_preset(
      "openai-compatible",
      "",
      ["KB_API_KEY", "OPENAI_API_KEY"],
      "",
    ),
    realtime_preset(
      "gemini-live",
      "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent",
      ["GEMINI_API_KEY", "GOOGLE_API_KEY"],
      "gemini-live-1",
      GeminiLive,
    ),
    realtime_preset(
      "openai-realtime",
      "wss://api.openai.com/v1/realtime",
      ["OPENAI_API_KEY", "KB_API_KEY"],
      "gpt-realtime-2.1-mini",
      OpenAIRealtime,
    ),
    realtime_preset(
      "qwen-realtime",
      "wss://dashscope.aliyuncs.com/api-ws/v1/realtime",
      ["DASHSCOPE_API_KEY", "QWEN_API_KEY", "KB_API_KEY"],
      "qwen3.8-omni-flash-realtime",
      QwenRealtime,
    ),
    {
      vendor: "fake",
      kind: Fake,
      base_url: "",
      key_envs: [],
      default_model: "scripted",
      coordinate_space: pixels_space,
      protocol: None,
    },
  ]
}

///|
pub fn provider_vendor_names() -> String {
  let names : Array[String] = []
  for p in provider_presets() {
    names.push(p.vendor)
  }
  names.join(", ")
}

///|
pub fn provider_preset(vendor : String) -> Result[ProviderPreset, String] {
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
pub fn resolve_provider_key(cfg : Config, preset : ProviderPreset) -> String? {
  for name in preset.key_envs {
    match env_first([name]) {
      Some(v) =>
        if !trim_str(v).is_empty() {
          return Some(trim_str(v))
        }
      None => ()
    }
  }
  if preset.vendor == "deepseek" {
    match cfg.api_key {
      Some(k) =>
        if !trim_str(k).is_empty() {
          return Some(trim_str(k))
        }
      None => ()
    }
  }
  None
}

///|
/// Resolve the base URL/WebSocket endpoint. Explicit env overrides win:
/// `KB_PROVIDER_BASE_URL` / `KB_BASE_URL` for chat, `KB_REALTIME_URL` for
/// realtime; DeepSeek keeps the legacy cfg.base_url / KB_DEEPSEEK_BASE_URL.
pub fn resolve_provider_base_url(
  cfg : Config,
  preset : ProviderPreset,
) -> String {
  match env_first(["KB_PROVIDER_BASE_URL"]) {
    Some(v) => return trim_str(v)
    None => ()
  }
  match preset.kind {
    Realtime =>
      match env_first(["KB_REALTIME_URL"]) {
        Some(v) => return trim_str(v)
        None => return preset.base_url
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
      } else {
        env_first(preset.key_envs).is_some()
      }
    Err(_) => false
  }
}

///|
pub fn provider_key_env_names(spec : String) -> Array[String] {
  let (vendor, _) = split_spec(spec)
  match provider_preset(vendor) {
    Ok(preset) => preset.key_envs
    Err(_) => []
  }
}
