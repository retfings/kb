///|
/// Runtime configuration. All LLM vendors except DeepSeek are disabled.
pub let allowed_vendors : Array[String] = ["deepseek", "fake"]

///|
pub let default_provider_spec : String = "deepseek:deepseek-flash"

///|
pub let default_deepseek_base_url : String = "https://api.deepseek.com"

///|
pub let disabled_vendors_note : String = "openai, anthropic/claude, gemini/google, openrouter, vercel, chatgpt/codex, openai-compatible, ollama, lmstudio, vllm, realtime/live, gemini-computer-use"

///|
pub(all) struct Config {
  mut provider : String
  mut decider : String
  mut base_url : String
  mut api_key : String?
  mut api_key_env : String?
  mut runs_dir : String
  mut platform : String
  mut language : String
  mut coordinate_space : String
  mut max_turns : Int32
  mut max_tokens : Int32
  mut max_seconds : Double
  mut dry_run : Bool
  mut live : Bool
  mut yes_live : Bool
  mut no_confirm : Bool
  mut confirmations : Bool
  mut risk_threshold : Double
  mut risk_check : String
  mut quiet : Bool
  mut viewport_w : Int32
  mut viewport_h : Int32
  mut image_path : String?
  mut fake_script_path : String?
  mut fake_chunk : Int32
  mut fake_delay_ms : Int32
  mut fake_ttft_ms : Int32
  mut capture : Bool
  mut max_edge : Int32
  mut jpeg_quality : Int32
}

///|
pub fn default_config() -> Config {
  {
    provider: default_provider_spec,
    decider: "local",
    base_url: default_deepseek_base_url,
    api_key: None,
    api_key_env: None,
    runs_dir: "runs",
    platform: "windows",
    language: "",
    coordinate_space: "auto",
    max_turns: 0,
    max_tokens: 600,
    max_seconds: 120.0,
    dry_run: true,
    live: false,
    yes_live: false,
    no_confirm: false,
    confirmations: true,
    risk_threshold: 0.6,
    risk_check: "mutating",
    quiet: false,
    viewport_w: 1280,
    viewport_h: 720,
    image_path: None,
    fake_script_path: None,
    fake_chunk: 7,
    fake_delay_ms: 0,
    fake_ttft_ms: 0,
    capture: false,
    max_edge: 1280,
    jpeg_quality: 70,
  }
}

///|
pub fn env_first(names : Array[String]) -> String? {
  for n in names {
    match @env.get_env_var(n) {
      Some(v) => if !v.is_empty() { return Some(v) }
      None => ()
    }
  }
  None
}

///|
pub fn env_first_nonempty(names : Array[String], default : String) -> String {
  match env_first(names) {
    Some(v) => v
    None => default
  }
}

///|
pub fn env_int(names : Array[String], default : Int32) -> Int32 {
  match env_first(names) {
    Some(v) => @string.parse_int(v) catch { _ => default }
    None => default
  }
}

///|
pub fn env_double(names : Array[String], default : Double) -> Double {
  match env_first(names) {
    Some(v) => @string.parse_double(v) catch { _ => default }
    None => default
  }
}

///|
pub fn detect_platform() -> String {
  match env_first(["KB_PLATFORM", "FREEFALL_PLATFORM"]) {
    Some(p) => p.to_lower()
    None =>
      match @env.get_env_var("OS") {
        Some(os) =>
          if os.to_lower().contains("windows") {
            "windows"
          } else if os.to_lower().contains("mac") ||
            os.to_lower().contains("darwin") {
            "macos"
          } else {
            "linux"
          }
        None => "windows"
      }
  }
}

///|
pub fn is_windows_host() -> Bool {
  match @env.get_env_var("OS") {
    Some(os) => os.to_lower().contains("windows")
    None => true
  }
}

///|
pub fn load_config() -> Config {
  let cfg = default_config()
  cfg.provider = env_first_nonempty(
    ["KB_PROVIDER", "FREEFALL_PROVIDER"],
    default_provider_spec,
  )
  cfg.decider = env_first_nonempty(["KB_DECIDER", "FREEFALL_DECIDER"], "local")
  cfg.base_url = env_first_nonempty(
    ["KB_DEEPSEEK_BASE_URL", "DEEPSEEK_BASE_URL", "FREEFALL_DEEPSEEK_BASE_URL"],
    default_deepseek_base_url,
  )
  cfg.api_key = env_first(["DEEPSEEK_API_KEY", "KB_DEEPSEEK_API_KEY"])
  cfg.api_key_env = if cfg.api_key is Some(_) {
    Some("DEEPSEEK_API_KEY")
  } else {
    None
  }
  let _ = cfg.api_key
  // Correct: report which variable supplied the key, never the value.
  cfg.api_key_env = if @env.get_env_var("DEEPSEEK_API_KEY") is Some(k) &&
    !k.is_empty() {
    Some("DEEPSEEK_API_KEY")
  } else {
    None
  }
  cfg.runs_dir = env_first_nonempty(
    ["KB_RUNS_DIR", "FREEFALL_RUNS_DIR"],
    "runs",
  )
  cfg.platform = detect_platform()
  cfg.language = env_first_nonempty(
    ["KB_LANGUAGE", "FREEFALL_STT_LANGUAGE"],
    "",
  )
  cfg.coordinate_space = env_first_nonempty(
    ["KB_COORDINATE_SPACE", "FREEFALL_COORDINATE_SPACE"],
    "auto",
  )
  cfg.max_turns = env_int(["KB_MAX_TURNS", "FREEFALL_MAX_TURNS"], 0)
  cfg.max_tokens = env_int(["KB_MAX_TOKENS", "FREEFALL_MAX_TOKENS"], 600)
  cfg.max_seconds = env_double(
    ["KB_MAX_SECONDS", "FREEFALL_MAX_SECONDS"],
    120.0,
  )
  cfg.dry_run = !(env_first(["KB_LIVE", "FREEFALL_LIVE"]) == Some("1"))
  cfg.live = false
  cfg.yes_live = false
  cfg.no_confirm = env_first(["KB_NO_CONFIRM"]) == Some("1")
  cfg.confirmations = !cfg.no_confirm
  cfg.risk_threshold = env_double(
    ["KB_RISK_THRESHOLD", "FREEFALL_RISK_THRESHOLD"],
    0.6,
  )
  cfg.risk_check = env_first_nonempty(
    ["KB_RISK_CHECK", "FREEFALL_RISK_CHECK"],
    "mutating",
  )
  cfg.quiet = env_first(["KB_QUIET"]) == Some("1")
  cfg.viewport_w = env_int(["KB_VIEWPORT_WIDTH"], 1280)
  cfg.viewport_h = env_int(["KB_VIEWPORT_HEIGHT"], 720)
  cfg.image_path = env_first(["KB_IMAGE", "KB_SCREENSHOT"])
  cfg.fake_script_path = env_first([
    "KB_FAKE_SCRIPT_FILE", "FREEFALL_FAKE_SCRIPT_FILE",
  ])
  cfg.fake_chunk = env_int(["KB_FAKE_CHUNK"], 7)
  cfg.fake_delay_ms = env_int(["KB_FAKE_CHUNK_MS", "FREEFALL_FAKE_CHUNK_MS"], 0)
  cfg.fake_ttft_ms = env_int(["KB_FAKE_TTFT_MS", "FREEFALL_FAKE_TTFT_MS"], 0)
  cfg.capture = env_first(["KB_CAPTURE"]) == Some("1")
  cfg.max_edge = env_int(["KB_MAX_EDGE", "FREEFALL_MAX_EDGE"], 1280)
  cfg.jpeg_quality = env_int(["KB_JPEG_QUALITY", "FREEFALL_JPEG_QUALITY"], 70)
  cfg
}

///|
/// "vendor:model" -> (vendor, model); vendor is lowercased.
pub fn split_spec(spec : String) -> (String, String) {
  let trimmed = trim_str(spec)
  match trimmed.find(":") {
    Some(i) =>
      (
        trimmed.substring(start=0, end=i).to_lower(),
        trimmed.substring(start=i + 1),
      )
    None => (trimmed.to_lower(), "")
  }
}

///|
pub fn provider_enabled(vendor : String) -> Bool {
  allowed_vendors.contains(vendor)
}

///|
/// Validate a provider spec. Returns (vendor, model) or a clear error.
pub fn validate_provider_spec(
  spec : String,
) -> Result[(String, String), String] {
  let (vendor, model) = split_spec(spec)
  if vendor.is_empty() {
    return Err(
      "no provider set. kb only enables DeepSeek: use deepseek:deepseek-flash (or fake:demo offline).",
    )
  }
  if !provider_enabled(vendor) {
    return Err(
      "provider '\{vendor}' is disabled in kb to prevent unexpected LLM charges. Only DeepSeek (deepseek:<model>) and the offline fake provider (fake:demo) are enabled. Disabled: \{disabled_vendors_note}.",
    )
  }
  if vendor == "deepseek" {
    let m = if trim_str(model).is_empty() {
      "deepseek-flash"
    } else {
      trim_str(model)
    }
    Ok((vendor, m))
  } else {
    let m = if trim_str(model).is_empty() {
      "scripted"
    } else {
      trim_str(model)
    }
    Ok((vendor, m))
  }
}

///|
/// Only the offline local decider is enabled (no other LLM API).
pub fn validate_decider_spec(spec : String) -> Result[String, String] {
  let s = trim_str(spec).to_lower()
  if s == "local" || s == "fake" || s.is_empty() {
    if s.is_empty() {
      Ok("local")
    } else {
      Ok(s)
    }
  } else {
    Err(
      "decider '\{spec}' is disabled in kb: only the offline 'local' decider is enabled (no remote decider API calls).",
    )
  }
}

///|
pub fn provider_display(vendor : String, model : String) -> String {
  "\{vendor}:\{model}"
}
