///|
let tray_status_ref : Ref[String] = Ref("Tray: not initialized")

///|
let hotkey_manager_ref : Ref[@global_hotkey.GlobalHotkeyManager?] = Ref(None)

///|
let hotkey_status_ref : Ref[String] = Ref("Hotkey: not initialized")

///|
/// Cross-platform global hotkey via `justjavac/global_hotkey` (Windows
/// RegisterHotKey thread / macOS event tap / Linux X11).
fn ensure_hotkey_manager() -> Unit {
  match hotkey_manager_ref.val {
    Some(_) => ()
    None =>
      match @global_hotkey.create() {
        Ok(mgr) => {
          match mgr.register("Ctrl+Shift+Space") {
            Ok(_) =>
              hotkey_status_ref.val = "Hotkey: Ctrl+Shift+Space (Talk/Mute)"
            Err(e) => hotkey_status_ref.val = "Hotkey error: " + e
          }
          hotkey_manager_ref.val = Some(mgr)
        }
        Err(e) => hotkey_status_ref.val = "Hotkey unavailable: " + e
      }
  }
}

///|
fn destroy_hotkey_manager() -> Unit {
  match hotkey_manager_ref.val {
    Some(mgr) => {
      mgr.destroy()
      hotkey_manager_ref.val = None
    }
    None => ()
  }
}

///|
fn take_hotkey_toggle() -> Bool {
  let mut toggled = false
  match hotkey_manager_ref.val {
    Some(mgr) =>
      for _acc in mgr.drain_triggered() {
        toggled = true
      }
    None => ()
  }
  toggled
}

///|
/// Cross-platform auto-launch via `justjavac/auto_launch` (Windows HKCU Run
/// value `kb`, macOS LaunchAgent, Linux XDG autostart). Identifier `kb`
/// matches the MSI uninstall cleanup action.
fn autostart_launcher() -> @auto_launch.AutoLaunch? {
  match @auto_launch.new("kb (Klein Bottle)", identifier="kb") {
    Ok(l) => Some(l)
    Err(_) => None
  }
}

///|
fn autostart_is_enabled() -> Bool {
  match autostart_launcher() {
    Some(l) =>
      match l.is_enabled() {
        Ok(v) => v
        Err(_) => false
      }
    None => false
  }
}

///|
fn autostart_set_enabled(enable : Bool) -> Bool {
  match autostart_launcher() {
    Some(l) => {
      let res = if enable { l.enable() } else { l.disable() }
      match res {
        Ok(_) => true
        Err(_) => false
      }
    }
    None => false
  }
}

///|
fn env_first(names : Array[String], default : String) -> String {
  for n in names {
    match @env.get_env_var(n) {
      Some(v) => if !v.is_empty() { return v }
      None => ()
    }
  }
  default
}

///|
fn resolve_kb_path() -> String {
  decode_utf8(resolve_cli_ffi())
}

///|
fn configured_provider() -> String {
  env_first(["KB_PROVIDER", "FREEFALL_PROVIDER"], "deepseek:deepseek-flash")
}

///|
fn provider_allowed(provider : String) -> Bool {
  [
    "deepseek", "openai", "qwen", "doubao", "zhipu", "moonshot", "gemini", "openai-compatible",
    "gemini-live", "gemini-3.8-live", "openai-realtime", "openai-live", "qwen-realtime",
    "grok-voice", "nova-sonic", "azure-voice-live", "doubao-realtime", "baidu-realtime",
    "fake",
  ].contains(provider_vendor(provider))
}

///|
fn env_nonempty(name : String) -> Bool {
  match @env.get_env_var(name) {
    Some(v) => !v.is_empty()
    None => false
  }
}

///|
fn any_env(names : Array[String]) -> Bool {
  for n in names {
    if env_nonempty(n) {
      return true
    }
  }
  false
}

///|
fn key_status(names : Array[String]) -> String {
  if any_env(names) {
    "set"
  } else {
    "missing"
  }
}

///|
fn provider_vendor(provider : String) -> String {
  let low = provider.to_lower()
  match low.find(":") {
    Some(i) => low.substring(start=0, end=i)
    None => low
  }
}

///|
fn provider_has_key(provider : String) -> Bool {
  match provider_vendor(provider) {
    "fake" => true
    "deepseek" => any_env(["DEEPSEEK_API_KEY", "KB_DEEPSEEK_API_KEY"])
    "qwen" | "qwen-realtime" => any_env(["DASHSCOPE_API_KEY", "QWEN_API_KEY"])
    "openai" | "openai-realtime" | "openai-live" =>
      any_env(["OPENAI_API_KEY", "KB_API_KEY"])
    "gemini" | "gemini-live" | "gemini-3.8-live" =>
      any_env(["GEMINI_API_KEY", "GOOGLE_API_KEY"])
    "doubao" => any_env(["ARK_API_KEY", "DOUBAO_API_KEY"])
    "zhipu" => any_env(["ZHIPU_API_KEY", "GLM_API_KEY"])
    "moonshot" => any_env(["MOONSHOT_API_KEY", "KIMI_API_KEY"])
    "openai-compatible" => any_env(["KB_API_KEY", "OPENAI_API_KEY"])
    "grok-voice" => any_env(["XAI_API_KEY", "GROK_API_KEY", "KB_API_KEY"])
    "nova-sonic" =>
      any_env(["KB_NOVA_SONIC_API_KEY", "LITELLM_API_KEY", "KB_API_KEY"])
    "azure-voice-live" =>
      any_env([
        "AZURE_VOICE_LIVE_API_KEY", "AZURE_SPEECH_KEY", "AZURE_OPENAI_API_KEY", "KB_API_KEY",
      ])
    "doubao-realtime" =>
      any_env(["DOUBAO_REALTIME_API_KEY", "VOLC_SPEECH_API_KEY", "KB_API_KEY"])
    "baidu-realtime" =>
      any_env([
        "KB_BAIDU_REALTIME_URL", "BAIDU_RTC_AK", "BAIDU_RTC_TOKEN", "KB_API_KEY",
      ])
    _ => false
  }
}

///|
fn key_present() -> Bool {
  let p = configured_provider()
  if provider_allowed(p) {
    provider_has_key(p)
  } else {
    any_env([
      "DEEPSEEK_API_KEY", "DASHSCOPE_API_KEY", "OPENAI_API_KEY", "GEMINI_API_KEY",
    ])
  }
}

///|
fn platform_label() -> String {
  match env_first(["KB_PLATFORM", "FREEFALL_PLATFORM"], "") {
    "" =>
      match @env.get_env_var("OS") {
        Some(os) =>
          if os.to_lower().contains("windows") {
            "windows"
          } else if os.to_lower().contains("mac") {
            "macos"
          } else {
            "linux"
          }
        None => "windows"
      }
    p => p.to_lower()
  }
}

///|
fn runs_dir_label() -> String {
  env_first(["KB_RUNS_DIR", "FREEFALL_RUNS_DIR"], "runs")
}

///|
fn trim_task(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  let cs = s.to_array()
  while a < b &&
        (cs[a] == ' ' || cs[a] == '\t' || cs[a] == '\n' || cs[a] == '\r') {
    a += 1
  }
  while b > a &&
        (
          cs[b - 1] == ' ' ||
          cs[b - 1] == '\t' ||
          cs[b - 1] == '\n' ||
          cs[b - 1] == '\r'
        ) {
    b -= 1
  }
  let sb = StringBuilder()
  for i in a..<b {
    sb.write_char(cs[i])
  }
  sb.to_string()
}

///|
fn load_ui_settings() -> (KbState, String) {
  let mut state = Idle
  let mut tray_mode = "state"
  let raw = decode_utf8(settings_load_ffi())
  for line in raw.split("\n").to_array() {
    // Trim CR/whitespace so CRLF files (e.g. edited on Windows or written by
    // another tool) still parse instead of silently falling back to Idle.
    let l = trim_task(line.to_owned())
    match l.find("=") {
      Some(i) => {
        let key = trim_task(l.substring(start=0, end=i))
        let value = trim_task(l.substring(start=i + 1))
        if key == "state" {
          match state_from_key(value) {
            Some(s) => state = s
            None => ()
          }
        } else if key == "tray" {
          if value == "state" || value == "classic" || value == "off" {
            tray_mode = value
          }
        }
      }
      None => ()
    }
  }
  (state, tray_mode)
}

///|
fn save_ui_settings(state : KbState, tray_mode : String) -> Unit {
  let _ = settings_save_ffi(
    @ffi.to_cstr(state_key(state)),
    @ffi.to_cstr(tray_mode),
  )
  ()
}

///|
fn sync_tray(state : KbState, tray_mode : String) -> Unit {
  if tray_mode == "off" {
    let _ = tray_hide_ffi()
    tray_status_ref.val = "Tray: hidden (setting is off)"
  } else {
    let rel = if tray_mode == "classic" {
      "kb.ico"
    } else {
      "states/kb-" + state_key(state) + ".ico"
    }
    let path = decode_utf8(asset_path_ffi(@ffi.to_cstr(rel)))
    if path.is_empty() {
      tray_status_ref.val = "Tray: icon file not found (assets/" +
        rel +
        "). Rebuild/reinstall to include assets/states."
      return
    }
    let tooltip = "kb — " + state_label(state) + " — " + state_desc(state)
    let rc = tray_update_ffi(
      @ffi.to_cstr(path),
      @ffi.to_cstr(tooltip),
      @ffi.to_cstr("kb — Klein Bottle"),
    )
    if rc == 0 {
      tray_status_ref.val = "Tray: active — " +
        state_label(state) +
        " icon in the notification area. The icon only exists while kb-ui.exe is running: closing the window hides kb to the tray, left-click restores it, right-click -> Exit quits. Turn on Start kb when Windows starts to keep the tray icon after sign-in."
    } else if rc == -2 {
      tray_status_ref.val = "Tray: could not load icon assets/" + rel
    } else if rc == -4 {
      tray_status_ref.val = "Tray: Shell_NotifyIcon failed (explorer not ready?)"
    } else {
      tray_status_ref.val = "Tray: unavailable on this platform (native tray is Windows-only for now)"
    }
  }
}

///|
fn persist_tray(state : KbState, tray_mode : String) -> Unit {
  sync_tray(state, tray_mode)
  save_ui_settings(state, tray_mode)
}
