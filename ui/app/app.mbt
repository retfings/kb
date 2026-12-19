///|
/// kb (Klein Bottle) cross-platform desktop shell built with MoUI.
/// The UI is pure MoonBit + MoUI views; long-running agent work is delegated
/// to the `kb` CLI process. The shell also owns the Windows tray icon and the
/// Skydive-style state logos (Idle / Listening / Thinking / Working / Paused /
/// Can't find / Done).
#borrow(kb_path, task, provider, extra)
extern "C" fn run_kb_ffi(
  kb_path : Bytes,
  task : Bytes,
  provider : Bytes,
  extra : Bytes,
  max_turns : Int32,
) -> Bytes = "kb_ui_run"

///|
extern "C" fn resolve_cli_ffi() -> Bytes = "kb_ui_resolve_cli"

///|
extern "C" fn last_exit_ffi() -> Int32 = "kb_ui_last_exit_code"

///|
#borrow(icon_path, tooltip, title)
extern "C" fn tray_update_ffi(
  icon_path : Bytes,
  tooltip : Bytes,
  title : Bytes,
) -> Int32 = "kb_tray_update"

///|
extern "C" fn tray_hide_ffi() -> Int32 = "kb_tray_hide"

///|
extern "C" fn tray_shutdown_ffi() -> Int32 = "kb_tray_shutdown"

///|
#borrow(rel)
extern "C" fn asset_path_ffi(rel : Bytes) -> Bytes = "kb_ui_asset_path"

///|
extern "C" fn settings_load_ffi() -> Bytes = "kb_ui_settings_load"

///|
#borrow(state, tray_mode)
extern "C" fn settings_save_ffi(state : Bytes, tray_mode : Bytes) -> Int32 = "kb_ui_settings_save"

///|
extern "C" fn resolve_tool_ffi(which : Int32) -> Bytes = "kb_ui_resolve_tool"

///|
extern "C" fn agent_start_ffi() -> Int32 = "kb_ui_agent_start"

///|
extern "C" fn voice_start_ffi() -> Int32 = "kb_ui_voice_start"

///|
#borrow(line)
extern "C" fn proc_send_ffi(idx : Int32, line : Bytes) -> Int32 = "kb_ui_proc_send"

///|
extern "C" fn proc_poll_ffi(idx : Int32) -> Bytes = "kb_ui_proc_poll"

///|
extern "C" fn proc_alive_ffi(idx : Int32) -> Int32 = "kb_ui_proc_alive"

///|
extern "C" fn runtime_shutdown_ffi() -> Unit = "kb_ui_runtime_shutdown"

///|
#borrow(state, icon_path, caption, hint)
extern "C" fn overlay_update_ffi(
  state : Bytes,
  icon_path : Bytes,
  caption : Bytes,
  hint : Bytes,
  level : Int32,
  listening : Int32,
  live : Int32,
) -> Int32 = "kb_overlay_update"

///|
extern "C" fn overlay_show_ffi() -> Int32 = "kb_overlay_show"

///|
extern "C" fn overlay_hide_ffi() -> Int32 = "kb_overlay_hide"

///|
extern "C" fn overlay_shutdown_ffi() -> Int32 = "kb_overlay_shutdown"

///|
extern "C" fn tray_poll_events_ffi() -> Int32 = "kb_tray_poll_events"

///|
#borrow(call_closure)
#owned(tick)
extern "C" fn poll_timer_start_ffi(
  call_closure : FuncRef[(() -> Unit) -> Unit],
  interval_ms : Double,
  tick : () -> Unit,
) -> UInt64 = "kb_ui_timer_start"

///|
extern "C" fn poll_timer_cancel_ffi(handle : UInt64) -> Unit = "kb_ui_timer_cancel"

///|
/// Skydive-style logo states. `SearchError` is the "Can't find Search" state.
#derive(Eq)
pub(all) enum KbState {
  Idle
  Listening
  Thinking
  Working
  Paused
  SearchError
  Done
}

///|
fn all_states() -> Array[KbState] {
  [Idle, Listening, Thinking, Working, Paused, SearchError, Done]
}

///|
fn state_key(state : KbState) -> String {
  match state {
    Idle => "idle"
    Listening => "listening"
    Thinking => "thinking"
    Working => "working"
    Paused => "paused"
    SearchError => "error"
    Done => "done"
  }
}

///|
fn state_from_key(key : String) -> KbState? {
  match key {
    "idle" => Some(Idle)
    "listening" => Some(Listening)
    "thinking" => Some(Thinking)
    "working" => Some(Working)
    "paused" => Some(Paused)
    "error" => Some(SearchError)
    "done" => Some(Done)
    _ => None
  }
}

///|
fn state_label(state : KbState) -> String {
  match state {
    Idle => "Idle"
    Listening => "Listening"
    Thinking => "Thinking"
    Working => "Working"
    Paused => "Paused"
    SearchError => "Can't find Search"
    Done => "Done"
  }
}

///|
fn state_desc(state : KbState) -> String {
  match state {
    Idle => "Follows your cursor"
    Listening => "Rings follow your voice"
    Thinking => "A light shimmer"
    Working => "Flies, leaves a trail"
    Paused => "Amber and still"
    SearchError => "One shake, plain words"
    Done => "Landed, verified"
  }
}

///|
fn state_base_color(state : KbState) -> @core.Color {
  match state {
    Paused => @core.Color::rgba(r=0.96, g=0.71, b=0.24)
    SearchError => @core.Color::rgba(r=0.94, g=0.29, b=0.47)
    _ => @core.Color::rgba(r=1.0, g=0.415, b=0.27)
  }
}

///|
fn state_tone(state : KbState) -> @views.BadgeTone {
  match state {
    Done => @views.BadgeTone::Success
    SearchError => @views.BadgeTone::Danger
    Paused => @views.BadgeTone::Warning
    Idle => @views.BadgeTone::Neutral
    _ => @views.BadgeTone::Accent
  }
}

///|
struct Rt {
  mut started : Bool
  mut configured : Bool
  mut agent_ok : Bool
  mut voice_ok : Bool
  mut agent_proc_ok : Bool
  mut voice_proc_ok : Bool
  mut agent_status : String
  mut voice_status : String
  mut state : KbState
  mut caption : String
  mut transcript_partial : String
  mut transcript_final : String
  mut say_text : String
  mut log_text : String
  mut log_count : Int32
  mut listening : Bool
  mut voice_level : Int32
  mut live : Bool
  mut provider : String
  mut confirm_active : Bool
  mut confirm_id : String
  mut confirm_line : String
  mut confirm_reason : String
  mut confirm_ticks : Int32
  mut overlay_visible : Bool
  mut overlay_sig : String
  mut rt_input : String
  mut voice_error : String
  mut agent_error : String
  mut error_hint : String
  mut takeover_note : String
  mut provider_input : String
  mut log_path : String
  mut agent_version : String
}

///|
pub struct Model {
  task : String
  kb_path : String
  offline_fake : Bool
  output : String
  last_exit : Int32
  last_status : String
  refresh_tick : Int32
  state : KbState
  tray_mode : String
  autostart : Bool
  rt : Rt
}

///|
pub(all) enum Msg {
  SetTask(String)
  SetKbPath(String)
  ToggleFake(Bool)
  RunTask
  Refresh
  ClearOutput
  SetOutput(String)
  SetState(KbState)
  SetTrayMode(String)
  ToggleTray(Bool)
  ToggleAutostart(Bool)
  AgentPoll
  SetRealtimeInput(String)
  SendRealtimeInput
  ToggleVoice
  StopAll
  PauseResume
  ToggleLive(Bool)
  ConfirmApprove(Bool)
  SetProviderInput(String)
  ApplyProvider
  CopyDiagnostics
  DismissError
  Noop
}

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
fn decode_utf8(b : Bytes) -> String {
  @utf8.decode_lossy(b[:])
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
  let low = provider.to_lower()
  let vendor = match low.find(":") {
    Some(i) => low.substring(start=0, end=i)
    None => low
  }
  [
    "deepseek", "openai", "qwen", "doubao", "zhipu", "moonshot", "gemini", "openai-compatible",
    "gemini-live", "openai-realtime", "qwen-realtime", "fake",
  ].contains(vendor)
}

///|
fn env_nonempty(name : String) -> Bool {
  match @env.get_env_var(name) {
    Some(v) => !v.is_empty()
    None => false
  }
}

///|
fn provider_has_key(provider : String) -> Bool {
  let low = provider.to_lower()
  let vendor = match low.find(":") {
    Some(i) => low.substring(start=0, end=i)
    None => low
  }
  match vendor {
    "fake" => true
    "deepseek" =>
      env_nonempty("DEEPSEEK_API_KEY") || env_nonempty("KB_DEEPSEEK_API_KEY")
    "qwen" | "qwen-realtime" =>
      env_nonempty("DASHSCOPE_API_KEY") || env_nonempty("QWEN_API_KEY")
    "openai" | "openai-realtime" => env_nonempty("OPENAI_API_KEY")
    "gemini" | "gemini-live" =>
      env_nonempty("GEMINI_API_KEY") || env_nonempty("GOOGLE_API_KEY")
    "doubao" => env_nonempty("ARK_API_KEY") || env_nonempty("DOUBAO_API_KEY")
    "zhipu" => env_nonempty("ZHIPU_API_KEY") || env_nonempty("GLM_API_KEY")
    "moonshot" =>
      env_nonempty("MOONSHOT_API_KEY") || env_nonempty("KIMI_API_KEY")
    "openai-compatible" =>
      env_nonempty("KB_API_KEY") || env_nonempty("OPENAI_API_KEY")
    _ => false
  }
}

///|
fn key_present() -> Bool {
  let p = configured_provider()
  if provider_allowed(p) {
    provider_has_key(p)
  } else {
    env_nonempty("DEEPSEEK_API_KEY") ||
    env_nonempty("DASHSCOPE_API_KEY") ||
    env_nonempty("OPENAI_API_KEY") ||
    env_nonempty("GEMINI_API_KEY")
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
    let l = line.to_owned()
    match l.find("=") {
      Some(i) => {
        let key = l.substring(start=0, end=i)
        let value = l.substring(start=i + 1)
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
fn rt_short(s : String, n : Int32) -> String {
  let t = s.replace_all(old="\n", new=" ")
  if t.length() > n {
    t.substring(start=0, end=n) + "…"
  } else {
    t
  }
}

///|
fn rt_log(rt : Rt, line : String) -> Unit {
  rt.log_count += 1
  let stamped = "#" + rt.log_count.to_string() + " " + rt_short(line, 220)
  if rt.log_text.is_empty() {
    rt.log_text = stamped
  } else {
    rt.log_text = rt.log_text + "\n" + stamped
  }
  let lines = rt.log_text.split("\n").to_array()
  if lines.length() > 24 {
    let sb = StringBuilder()
    let start = lines.length() - 24
    for i in start..<lines.length() {
      if i > start {
        sb.write_char('\n')
      }
      sb.write_string(lines[i].to_owned())
    }
    rt.log_text = sb.to_string()
  }
}

///|
fn json_escape(s : String) -> String {
  let sb = StringBuilder()
  for c in s.to_array() {
    if c == '"' {
      sb.write_string("\\\"")
    } else if c == '\\' {
      sb.write_string("\\\\")
    } else if c == '\n' {
      sb.write_string("\\n")
    } else if c == '\r' {
      sb.write_string("\\r")
    } else if c == '\t' {
      sb.write_string("\\t")
    } else if c.to_int() < 32 {
      sb.write_char(' ')
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn jstr(j : Json, key : String) -> String {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
fn jbool(j : Json, key : String) -> Bool {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::True) => true
        _ => false
      }
    _ => false
  }
}

///|
fn jnum(j : Json, key : String) -> Double {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::Number(x, ..)) => x
        _ => 0.0
      }
    _ => 0.0
  }
}

///|
fn send_agent(line : String) -> Unit {
  let _ = proc_send_ffi(0, @ffi.to_cstr(line))
  ()
}

///|
fn send_voice(line : String) -> Unit {
  let _ = proc_send_ffi(1, @ffi.to_cstr(line))
  ()
}

///|
fn send_agent_text(text : String) -> Unit {
  send_agent("{\"type\":\"text\",\"text\":\"" + json_escape(text) + "\"}")
}

///|
/// Realtime planning uses DeepSeek whenever DEEPSEEK_API_KEY is available
/// (default deepseek:deepseek-flash), otherwise the offline fake provider.
/// The legacy `Offline demo` checkbox only controls the old CLI Run dry-run.
fn realtime_provider() -> String {
  let configured = configured_provider()
  if provider_allowed(configured) && provider_has_key(configured) {
    return configured
  }
  for
    candidate in [
      "deepseek:deepseek-flash", "qwen:qwen3.5-plus", "qwen-realtime:qwen3.8-omni-flash-realtime",
      "openai-realtime:gpt-realtime-2.1-mini", "gemini-live:gemini-live-1", "openai:gpt-4.1",
      "fake:demo",
    ] {
    if provider_has_key(candidate) {
      return candidate
    }
  }
  "fake:demo"
}

///|
fn provider_for_agent(model : Model) -> String {
  let text = trim_task(model.rt.provider_input)
  if text.is_empty() {
    realtime_provider()
  } else {
    text
  }
}

///|
fn send_agent_config(model : Model) -> Unit {
  let p = provider_for_agent(model)
  send_agent(
    "{\"type\":\"config\",\"provider\":\"" +
    json_escape(p) +
    "\",\"live\":" +
    (if model.rt.live { "true" } else { "false" }) +
    "}",
  )
  model.rt.configured = true
}

///|
fn overlay_hint(model : Model) -> String {
  let rt = model.rt
  if rt.confirm_active {
    "点击 Approve / Cancel，或说“确认”/“取消” · Esc×2 停止"
  } else if rt.listening {
    "Ctrl+Shift+Space 静音 · Esc×2 停止 · 可直接打字"
  } else {
    "Ctrl+Shift+Space 开始说话 · Esc×2 停止 · 可直接打字"
  }
}

///|
fn overlay_sync(model : Model) -> Unit {
  let rt = model.rt
  let active = rt.listening || rt.state != Idle
  if active && !rt.overlay_visible {
    let _ = overlay_show_ffi()
    rt.overlay_visible = true
  } else if !active && rt.overlay_visible {
    let _ = overlay_hide_ffi()
    rt.overlay_visible = false
    rt.overlay_sig = ""
  }
  if active {
    let icon_rel = "states/kb-" + state_key(rt.state) + ".ico"
    let icon_path = decode_utf8(asset_path_ffi(@ffi.to_cstr(icon_rel)))
    let caption = if !rt.caption.is_empty() {
      rt.caption
    } else {
      state_desc(rt.state)
    }
    let hint = overlay_hint(model)
    let level = if rt.listening { rt.voice_level } else { 0 }
    let sig = state_key(rt.state) +
      "|" +
      caption +
      "|" +
      hint +
      "|" +
      level.to_string() +
      "|" +
      (if rt.listening { "1" } else { "0" }) +
      "|" +
      (if rt.live { "1" } else { "0" })
    if sig != rt.overlay_sig {
      let _ = overlay_update_ffi(
        @ffi.to_cstr(state_key(rt.state)),
        @ffi.to_cstr(icon_path),
        @ffi.to_cstr(caption),
        @ffi.to_cstr(hint),
        level,
        if rt.listening {
          1
        } else {
          0
        },
        if rt.live {
          1
        } else {
          0
        },
      )
      rt.overlay_sig = sig
    }
  }
}

///|
fn apply_agent_line(rt : Rt, line : String) -> Unit {
  let j = @json.parse(line[:]) catch {
    _ => {
      rt_log(rt, "agent: " + line)
      return
    }
  }
  let typ = jstr(j, "type")
  match typ {
    "ready" => {
      rt.agent_ok = true
      rt.agent_proc_ok = true
      rt.provider = jstr(j, "provider")
      rt.agent_status = "Agent: ready · v" +
        jstr(j, "version") +
        " · " +
        rt.provider
      rt.agent_error = ""
      rt.error_hint = ""
      rt.agent_version = jstr(j, "version")
      let lp = jstr(j, "log_path")
      if !lp.is_empty() {
        rt.log_path = lp
      }
      rt_log(rt, "agent ready v" + rt.agent_version)
    }
    "pong" => ()
    "config" =>
      if jbool(j, "ok") {
        rt.provider = jstr(j, "provider")
        rt.provider_input = rt.provider
        rt.live = jbool(j, "live")
        rt.agent_status = "Agent: " +
          rt.provider +
          (if rt.live { " · LIVE" } else { " · dry-run" })
        rt.agent_error = ""
        rt.error_hint = ""
        rt_log(
          rt,
          "config: provider=" +
          rt.provider +
          " live=" +
          (if rt.live { "true" } else { "false" }),
        )
      } else {
        rt.agent_error = "模型配置失败: " + jstr(j, "error")
        rt.error_hint = "请检查 provider 格式 vendor:model 与环境变量 API Key；支持 deepseek / qwen / openai / doubao / zhipu / moonshot / gemini / gemini-live / openai-realtime / qwen-realtime / openai-compatible / fake。"
        rt_log(rt, "config error: " + rt.agent_error)
      }
    "state" => {
      let st = jstr(j, "state")
      let cap = jstr(j, "caption")
      match state_from_key(st) {
        Some(k) => rt.state = k
        None => ()
      }
      rt.caption = cap
      rt.listening = jbool(j, "listening")
      rt.takeover_note = ""
      rt_log(rt, "state " + st + " · " + rt_short(cap, 100))
    }
    "transcript" => {
      let fin = jstr(j, "final")
      if !fin.is_empty() {
        rt.transcript_final = fin
        rt.transcript_partial = ""
      } else {
        rt.transcript_partial = jstr(j, "partial")
      }
    }
    "say" => {
      let t = jstr(j, "text")
      rt.say_text = t
      rt.caption = t
      rt_log(rt, "kb: " + rt_short(t, 140))
    }
    "action" => {
      let st = jstr(j, "status")
      let ln = jstr(j, "line")
      let detail = jstr(j, "detail")
      if ln != "plan" || st != "start" {
        rt_log(
          rt,
          "[" +
          st +
          "] " +
          rt_short(ln, 90) +
          (if detail.is_empty() { "" } else { " — " + rt_short(detail, 110) }),
        )
      }
    }
    "confirm.request" => {
      rt.confirm_active = true
      rt.confirm_id = jstr(j, "id")
      rt.confirm_line = jstr(j, "line")
      rt.confirm_reason = jstr(j, "reason")
      rt.confirm_ticks = 100
      rt_log(
        rt,
        "confirm needed: " + rt.confirm_line + " (" + rt.confirm_reason + ")",
      )
    }
    "confirm.resolved" => {
      rt.confirm_active = false
      rt.confirm_ticks = 0
      rt_log(
        rt,
        "confirm " +
        (if jbool(j, "approved") { "approved" } else { "rejected" }),
      )
    }
    "done" => rt_log(rt, "done: " + rt_short(jstr(j, "summary"), 140))
    "error" => {
      let msg = jstr(j, "message")
      rt.agent_error = msg
      let hint = jstr(j, "hint")
      if !hint.is_empty() {
        rt.error_hint = hint
      }
      let lp = jstr(j, "log_path")
      if !lp.is_empty() {
        rt.log_path = lp
      }
      rt_log(rt, "error: " + rt_short(msg, 140))
    }
    "bye" => {
      rt.agent_ok = false
      rt.agent_proc_ok = false
      rt.agent_status = "Agent: stopped"
    }
    _ => rt_log(rt, "agent: " + rt_short(line, 140))
  }
}

///|
fn apply_voice_line(model : Model, line : String) -> Unit {
  let rt = model.rt
  let j = @json.parse(line[:]) catch {
    _ => {
      rt_log(rt, "voice: " + line)
      return
    }
  }
  let typ = jstr(j, "type")
  match typ {
    "ready" => {
      rt.voice_ok = true
      rt.voice_proc_ok = true
      rt.voice_error = ""
      rt.voice_status = "Voice: SAPI " +
        jstr(j, "culture") +
        " · " +
        jstr(j, "recognizer")
      rt_log(rt, "voice ready · " + rt.voice_status)
    }
    "warn" => rt_log(rt, "voice warn: " + jstr(j, "message"))
    "state" => {
      let on = jbool(j, "listening")
      rt.listening = on
      if on {
        rt.voice_status = "Voice: listening (local SAPI)"
        send_agent("{\"type\":\"listen.start\"}")
        rt.voice_level = 0
      } else {
        rt.voice_status = "Voice: idle (mic off)"
        send_agent("{\"type\":\"listen.stop\"}")
        rt.transcript_partial = ""
      }
    }
    "speech.start" => {
      rt.transcript_partial = ""
      rt.voice_level = 0
      if rt.state == Thinking || rt.state == Working {
        send_agent("{\"type\":\"interrupt\"}")
        rt.takeover_note = "Barge-in：检测到语音，正在暂停当前任务…"
        rt_log(rt, "barge-in: speech detected while working; interrupt sent")
      } else if rt.state == Idle || rt.state == Done || rt.state == SearchError {
        send_agent("{\"type\":\"listen.start\"}")
      }
    }
    "level" => {
      let v = jnum(j, "value")
      rt.voice_level = v.to_int()
    }
    "hypothesis" => {
      let t = jstr(j, "text")
      rt.transcript_partial = t
      if rt.state == Idle || rt.state == Done {
        rt.state = Listening
        rt.caption = if t.is_empty() { "正在聆听…" } else { t }
      }
    }
    "final" => {
      let t = jstr(j, "text")
      if !t.is_empty() {
        if !rt.listening {
          rt_log(rt, "ignored late voice final: " + rt_short(t, 100))
          return
        }
        rt.transcript_final = t
        rt.transcript_partial = ""
        rt_log(rt, "you(voice): " + rt_short(t, 140))
        send_agent_text(t)
      }
    }
    "error" => {
      let msg = jstr(j, "message")
      rt.voice_error = msg
      rt.voice_status = "Voice error: " + rt_short(msg, 100)
      rt.error_hint = "语音识别失败：请检查 Windows 麦克风权限、默认输入设备和已安装的中文语音识别器；也可以先直接用文字输入。"
      rt_log(rt, "voice error: " + rt_short(msg, 160))
    }
    "done" => ()
    _ => ()
  }
}

///|
fn voice_toggle(model : Model) -> Unit {
  let rt = model.rt
  if proc_alive_ffi(1) == 0 {
    let rc = voice_start_ffi()
    if rc != 0 {
      rt.voice_error = "kb-voice.exe not found (build tools/voice or reinstall kb)."
      rt.voice_status = "Voice: unavailable"
      rt.error_hint = "未找到 kb-voice.exe：运行 tools\\voice\\build-voice.ps1 或重新安装 kb 0.4.0 MSI。"
      rt_log(rt, "voice helper missing (rc=" + rc.to_string() + ")")
      return
    }
    rt.voice_proc_ok = true
  }
  if rt.listening {
    send_voice("{\"cmd\":\"stop\"}")
    rt_log(rt, "voice: stop listening")
  } else {
    send_voice(
      "{\"cmd\":\"start\",\"mode\":\"continuous\",\"culture\":\"zh-CN\"}",
    )
    rt.voice_error = ""
    rt_log(rt, "voice: start listening (local SAPI)")
  }
}

///|
fn stop_all_runtime(model : Model) -> Unit {
  let rt = model.rt
  send_agent("{\"type\":\"stop\"}")
  send_voice("{\"cmd\":\"stop\"}")
  rt.confirm_active = false
  rt.confirm_ticks = 0
  rt.listening = false
  rt.transcript_partial = ""
  rt.takeover_note = ""
  rt.state = Idle
  rt.caption = "Stopped"
  let _ = overlay_hide_ffi()
  rt.overlay_visible = false
  rt.overlay_sig = ""
  rt_log(rt, "stop requested")
}

///|
fn pause_resume_runtime(model : Model) -> Unit {
  let rt = model.rt
  if rt.state == Paused {
    send_agent("{\"type\":\"resume\"}")
    rt_log(rt, "resume requested")
  } else {
    send_agent("{\"type\":\"pause\"}")
    rt_log(rt, "pause requested")
  }
}

///|
fn send_realtime_runtime(model : Model) -> Unit {
  let rt = model.rt
  let t = trim_task(rt.rt_input)
  if t.is_empty() {
    return
  }
  if proc_alive_ffi(0) == 0 {
    let rc = agent_start_ffi()
    if rc != 0 {
      rt.agent_error = "kb-agent.exe not found (build src/cmd/agent or reinstall kb)."
      rt.agent_status = "Agent: unavailable"
      rt.error_hint = "未找到 kb-agent.exe：构建 src/cmd/agent 或重新安装 kb 0.4.0 MSI。"
      rt_log(rt, "agent helper missing (rc=" + rc.to_string() + ")")
      return
    }
    rt.agent_proc_ok = true
    rt.configured = false
    send_agent_config(model)
  }
  if !rt.configured {
    send_agent_config(model)
  }
  send_agent_text(t)
  rt.transcript_final = t
  rt.transcript_partial = ""
  rt.rt_input = ""
  rt_log(rt, "you(text): " + rt_short(t, 140))
}

///|
fn poll_runtime(model : Model) -> Model {
  let rt = model.rt
  let mut count = 0
  while count < 200 {
    let b = proc_poll_ffi(0)
    let line = decode_utf8(b)
    if line.is_empty() {
      break
    }
    apply_agent_line(rt, line)
    count += 1
  }
  count = 0
  while count < 200 {
    let b = proc_poll_ffi(1)
    let line = decode_utf8(b)
    if line.is_empty() {
      break
    }
    apply_voice_line(model, line)
    count += 1
  }
  let a_alive = proc_alive_ffi(0) != 0
  let v_alive = proc_alive_ffi(1) != 0
  if a_alive != rt.agent_proc_ok {
    rt.agent_proc_ok = a_alive
    if !a_alive {
      rt.agent_ok = false
      rt.agent_status = "Agent: offline"
      rt.configured = false
      rt_log(rt, "agent process exited")
    }
  }
  if v_alive != rt.voice_proc_ok {
    rt.voice_proc_ok = v_alive
    if !v_alive {
      rt.voice_ok = false
      rt.listening = false
      rt.voice_status = "Voice: helper offline"
      rt_log(rt, "voice helper exited")
    }
  }
  if a_alive && !rt.configured {
    send_agent_config(model)
    rt_log(rt, "config sent: provider=" + provider_for_agent(model))
  }
  let flags = tray_poll_events_ffi()
  if (flags & 1) != 0 || take_hotkey_toggle() {
    voice_toggle(model)
  }
  if (flags & 2) != 0 {
    stop_all_runtime(model)
    sync_tray(Idle, model.tray_mode)
    save_ui_settings(Idle, model.tray_mode)
  }
  if (flags & 4) != 0 {
    pause_resume_runtime(model)
  }
  if (flags & 8) != 0 {
    if (rt.state == Thinking || rt.state == Working) && !rt.confirm_active {
      send_agent("{\"type\":\"pause\"}")
      rt.takeover_note = "你已接管：检测到真实鼠标/键盘输入，任务已暂停"
      rt_log(rt, "user takeover: real input while working; pause sent")
    }
  }
  if rt.confirm_active && rt.confirm_ticks > 0 {
    rt.confirm_ticks -= 1
    if rt.confirm_ticks <= 0 {
      send_agent(
        "{\"type\":\"confirm\",\"id\":\"" +
        json_escape(rt.confirm_id) +
        "\",\"approve\":false}",
      )
      rt.confirm_active = false
      rt_log(rt, "confirmation timed out after 5s; cancelled")
    }
  }
  if rt.state != model.state {
    sync_tray(rt.state, model.tray_mode)
    save_ui_settings(rt.state, model.tray_mode)
  }
  overlay_sync(model)
  with_model(model, state=rt.state)
}

///|
/// Initialize the system tray icon and realtime helpers from persisted UI
/// settings. Called by the platform entrypoint before the MoUI event loop.
pub fn start_shell() -> Unit {
  ensure_hotkey_manager()
  let _ = agent_start_ffi()
  let _ = voice_start_ffi()
  let (state, tray_mode) = load_ui_settings()
  sync_tray(state, tray_mode)
}

///|
/// Shut down tray/overlay/realtime child processes (called at process exit).
pub fn stop_shell() -> Unit {
  let _ = overlay_shutdown_ffi()
  runtime_shutdown_ffi()
  destroy_hotkey_manager()
  let _ = tray_shutdown_ffi()
}

///|
fn with_model(
  m : Model,
  task? : String,
  kb_path? : String,
  offline_fake? : Bool,
  output? : String,
  last_exit? : Int32,
  last_status? : String,
  refresh_tick? : Int32,
  state? : KbState,
  tray_mode? : String,
  autostart? : Bool,
) -> Model {
  let task = match task {
    Some(v) => v
    None => m.task
  }
  let kb_path = match kb_path {
    Some(v) => v
    None => m.kb_path
  }
  let offline_fake = match offline_fake {
    Some(v) => v
    None => m.offline_fake
  }
  let output = match output {
    Some(v) => v
    None => m.output
  }
  let last_exit = match last_exit {
    Some(v) => v
    None => m.last_exit
  }
  let last_status = match last_status {
    Some(v) => v
    None => m.last_status
  }
  let refresh_tick = match refresh_tick {
    Some(v) => v
    None => m.refresh_tick
  }
  let state = match state {
    Some(v) => v
    None => m.state
  }
  let tray_mode = match tray_mode {
    Some(v) => v
    None => m.tray_mode
  }
  let autostart = match autostart {
    Some(v) => v
    None => m.autostart
  }
  {
    task,
    kb_path,
    offline_fake,
    output,
    last_exit,
    last_status,
    refresh_tick,
    state,
    tray_mode,
    autostart,
    rt: m.rt,
  }
}

///|
pub fn Model::new() -> Model {
  let kb = resolve_kb_path()
  let (state, tray_mode) = load_ui_settings()
  let a_alive = proc_alive_ffi(0) != 0
  let v_alive = proc_alive_ffi(1) != 0
  let rt : Rt = {
    started: true,
    configured: false,
    agent_ok: false,
    voice_ok: false,
    agent_proc_ok: a_alive,
    voice_proc_ok: v_alive,
    agent_status: if a_alive {
      "Agent: starting…"
    } else {
      "Agent: offline (kb-agent.exe not started)"
    },
    voice_status: if v_alive {
      "Voice: starting…"
    } else {
      "Voice: offline (kb-voice.exe not started)"
    },
    state,
    caption: state_desc(state),
    transcript_partial: "",
    transcript_final: "",
    say_text: "",
    log_text: "",
    log_count: 0,
    listening: false,
    voice_level: 0,
    live: false,
    provider: realtime_provider(),
    confirm_active: false,
    confirm_id: "",
    confirm_line: "",
    confirm_reason: "",
    confirm_ticks: 0,
    overlay_visible: false,
    overlay_sig: "",
    rt_input: "",
    voice_error: "",
    agent_error: "",
    error_hint: "",
    takeover_note: "",
    provider_input: realtime_provider(),
    log_path: "",
    agent_version: "",
  }
  {
    task: "Say hello in one short sentence, then finish with done \"ok\".",
    kb_path: kb,
    offline_fake: true,
    output: "Welcome to kb (Klein Bottle).\n\n" +
    "- Realtime voice & computer use: Ctrl+Shift+Space to talk, Esc×2 to stop; typed commands work too.\n" +
    "- The UI is built with MoUI + Skia and runs on Windows, macOS and Linux.\n" +
    "- Only DeepSeek and the offline fake provider are enabled in kb.\n" +
    "- Realtime mode starts in dry-run; enable Live control in the realtime card to inject input.\n" +
    "- Legacy `Run dry-run` below invokes the kb CLI in dry-run mode.\n" +
    "- Logo states: Idle / Listening / Thinking / Working / Paused / Can't find Search / Done.\n",
    last_exit: 0,
    last_status: "Ready",
    refresh_tick: 0,
    state,
    tray_mode,
    autostart: autostart_is_enabled(),
    rt,
  }
}

///|
fn run_task(model : Model) -> Model {
  let kb = if model.kb_path.is_empty() {
    resolve_kb_path()
  } else {
    model.kb_path
  }
  let task = trim_task(model.task)
  let task_final = if task.is_empty() {
    "Say hello in one short sentence, then finish with done \"ok\"."
  } else {
    task
  }
  let provider = if model.offline_fake {
    "fake:demo"
  } else {
    "deepseek:deepseek-flash"
  }
  if kb.is_empty() {
    model.rt.state = SearchError
    model.rt.caption = "kb CLI missing"
    sync_tray(SearchError, model.tray_mode)
    save_ui_settings(SearchError, model.tray_mode)
    return with_model(
      model,
      output="kb CLI not found.\n\nBuild the CLI first (moon build src/cmd/main) or set KB_CLI / the CLI path field.\n",
      last_exit=127,
      last_status="kb CLI missing",
      state=SearchError,
    )
  }
  let out = run_kb_ffi(
    @ffi.to_cstr(kb),
    @ffi.to_cstr(task_final),
    @ffi.to_cstr(provider),
    @ffi.to_cstr(""),
    3,
  )
  let code = last_exit_ffi()
  let text = decode_utf8(out)
  let shown = if text.is_empty() { "(no output)\n" } else { text }
  let offline_note = if model.offline_fake {
    ">>> offline fake demo: no API key, no network, no cost\n\n"
  } else {
    ">>> DeepSeek API: this may use your API quota (DEEPSEEK_API_KEY)\n\n"
  }
  let header = ">>> provider=" +
    provider +
    "  dry-run  max-turns=3\n" +
    offline_note
  let body = header +
    shown +
    (if text.has_suffix("\n") { "" } else { "\n" }) +
    "[exit code " +
    code.to_string() +
    "]\n"
  let next_state = if code == 0 { Done } else { SearchError }
  model.rt.state = next_state
  model.rt.caption = if code == 0 { "Run finished" } else { "Run failed" }
  sync_tray(next_state, model.tray_mode)
  save_ui_settings(next_state, model.tray_mode)
  with_model(
    model,
    kb_path=kb,
    output=body,
    last_exit=code,
    last_status=if code == 0 { "Run finished" } else { "Run failed" },
    state=next_state,
  )
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  match msg {
    SetTask(s) => with_model(model, task=s)
    SetKbPath(s) => with_model(model, kb_path=s)
    ToggleFake(v) =>
      with_model(
        model,
        offline_fake=v,
        last_status=if v {
          "Legacy offline demo on"
        } else {
          "Legacy offline demo off"
        },
      )
    RunTask => run_task(model)
    Refresh => {
      let kb = resolve_kb_path()
      with_model(
        model,
        kb_path=if kb.is_empty() { model.kb_path } else { kb },
        last_status="Status refreshed",
        refresh_tick=model.refresh_tick + 1,
      )
    }
    ClearOutput =>
      with_model(model, output="", last_status="Output cleared", last_exit=0)
    SetOutput(s) => with_model(model, output=s)
    SetState(st) => {
      model.rt.state = st
      model.rt.caption = state_desc(st)
      sync_tray(st, model.tray_mode)
      save_ui_settings(st, model.tray_mode)
      overlay_sync(model)
      with_model(model, state=st, last_status="State set to " + state_label(st))
    }
    SetTrayMode(mode) => {
      let m = if mode == "off" || mode == "classic" || mode == "state" {
        mode
      } else {
        "state"
      }
      sync_tray(model.state, m)
      save_ui_settings(model.state, m)
      with_model(model, tray_mode=m, last_status="Tray icon: " + m)
    }
    ToggleTray(v) => {
      let m = if v {
        if model.tray_mode == "off" {
          "state"
        } else {
          model.tray_mode
        }
      } else {
        "off"
      }
      sync_tray(model.state, m)
      save_ui_settings(model.state, m)
      with_model(model, tray_mode=m, last_status="Tray icon: " + m)
    }
    ToggleAutostart(v) => {
      let ok = autostart_set_enabled(v)
      with_model(
        model,
        autostart=if ok { v } else { model.autostart },
        last_status=if ok {
          if v {
            "Autostart enabled"
          } else {
            "Autostart disabled"
          }
        } else {
          "Autostart could not be changed"
        },
      )
    }
    AgentPoll => poll_runtime(model)
    SetRealtimeInput(s) => {
      model.rt.rt_input = s
      model
    }
    SendRealtimeInput => {
      send_realtime_runtime(model)
      overlay_sync(model)
      model
    }
    ToggleVoice => {
      voice_toggle(model)
      model
    }
    StopAll => {
      stop_all_runtime(model)
      sync_tray(Idle, model.tray_mode)
      save_ui_settings(Idle, model.tray_mode)
      with_model(model, state=Idle, last_status="Stopped")
    }
    PauseResume => {
      pause_resume_runtime(model)
      model
    }
    ToggleLive(v) => {
      model.rt.live = v
      model.rt.configured = false
      send_agent_config(model)
      rt_log(
        model.rt,
        if v {
          "LIVE control enabled: real input injection is on and Esc×2 stops immediately"
        } else {
          "Live control disabled: back to dry-run"
        },
      )
      model
    }
    ConfirmApprove(approve) => {
      let rt = model.rt
      if rt.confirm_active {
        send_agent(
          "{\"type\":\"confirm\",\"id\":\"" +
          json_escape(rt.confirm_id) +
          "\",\"approve\":" +
          (if approve { "true" } else { "false" }) +
          "}",
        )
        rt.confirm_ticks = 0
        if !approve {
          rt.confirm_active = false
        }
      }
      model
    }
    SetProviderInput(s) => {
      model.rt.provider_input = s
      model
    }
    ApplyProvider => {
      let p = provider_for_agent(model)
      rt_log(model.rt, "apply model: " + p)
      model.rt.configured = false
      if proc_alive_ffi(0) != 0 {
        send_agent_config(model)
      }
      with_model(model, last_status="Model: " + p)
    }
    CopyDiagnostics => {
      let rt = model.rt
      let diag = "kb-ui v" +
        (if rt.agent_version.is_empty() { "?" } else { rt.agent_version }) +
        "\nplatform=" +
        platform_label() +
        "\nprovider=" +
        rt.provider +
        "\nprovider_input=" +
        rt.provider_input +
        "\nstate=" +
        state_key(rt.state) +
        "\nlive=" +
        (if rt.live { "true" } else { "false" }) +
        "\nvoice_status=" +
        rt.voice_status +
        "\nagent_status=" +
        rt.agent_status +
        "\nvoice_error=" +
        rt.voice_error +
        "\nagent_error=" +
        rt.agent_error +
        "\nerror_hint=" +
        rt.error_hint +
        "\nlog_path=" +
        rt.log_path +
        "\n--- recent log ---\n" +
        rt.log_text
      match @clipboard.write_text(diag) {
        Ok(_) => rt_log(rt, "diagnostics copied to clipboard")
        Err(e) => rt_log(rt, "copy diagnostics failed: " + e)
      }
      model
    }
    DismissError => {
      model.rt.agent_error = ""
      model.rt.voice_error = ""
      model.rt.error_hint = ""
      model
    }
    Noop => model
  }
}

///|
fn rp(rect : @core.Rect, x : Double, y : Double) -> @core.Point {
  @core.Point::new(
    x=rect.origin.x + rect.size.width * x,
    y=rect.origin.y + rect.size.height * y,
  )
}

///|
fn droplet_verbs(rect : @core.Rect, scale : Double) -> Array[@core.PathVerb] {
  let cx = 0.55
  let cy = 0.60
  let p = fn(x : Double, y : Double) {
    rp(rect, cx + (x - cx) * scale, cy + (y - cy) * scale)
  }
  [
    @core.PathVerb::MoveTo(p(0.28, 0.14)),
    @core.PathVerb::CubicTo(p(0.40, 0.29), p(0.79, 0.38), p(0.79, 0.61)),
    @core.PathVerb::CubicTo(p(0.79, 0.78), p(0.68, 0.88), p(0.55, 0.88)),
    @core.PathVerb::CubicTo(p(0.42, 0.88), p(0.31, 0.78), p(0.31, 0.61)),
    @core.PathVerb::CubicTo(p(0.31, 0.43), p(0.31, 0.28), p(0.28, 0.14)),
    @core.PathVerb::Close,
  ]
}

///|
fn circle_verbs(cx : Double, cy : Double, r : Double) -> Array[@core.PathVerb] {
  let k = 0.5522847498307936 * r
  [
    @core.PathVerb::MoveTo(@core.Point::new(x=cx, y=cy - r)),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx + k, y=cy - r),
      @core.Point::new(x=cx + r, y=cy - k),
      @core.Point::new(x=cx + r, y=cy),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx + r, y=cy + k),
      @core.Point::new(x=cx + k, y=cy + r),
      @core.Point::new(x=cx, y=cy + r),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx - k, y=cy + r),
      @core.Point::new(x=cx - r, y=cy + k),
      @core.Point::new(x=cx - r, y=cy),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx - r, y=cy - k),
      @core.Point::new(x=cx - k, y=cy - r),
      @core.Point::new(x=cx, y=cy - r),
    ),
    @core.PathVerb::Close,
  ]
}

///|
fn solid(c : @core.Color) -> @core.Brush {
  @core.Brush::solid(c)
}

///|
fn fill_round_rect(
  ctx : @paint.PaintContext,
  rect : @core.Rect,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  r : Double,
  color : @core.Color,
) -> Unit {
  let d = if rect.size.width < rect.size.height {
    rect.size.width
  } else {
    rect.size.height
  }
  @paint.fill_rounded_rect(
    ctx,
    @core.RoundedRect::new(
      rect=@core.Rect::new(
        x=rect.origin.x + rect.size.width * x,
        y=rect.origin.y + rect.size.height * y,
        width=rect.size.width * w,
        height=rect.size.height * h,
      ),
      radius=r * d,
    ),
    solid(color),
  )
}

///|
fn draw_state_logo(
  ctx : @paint.PaintContext,
  rect : @core.Rect,
  state : KbState,
) -> Unit {
  let base = state_base_color(state)
  let d = if rect.size.width < rect.size.height {
    rect.size.width
  } else {
    rect.size.height
  }
  // soft glow
  let glow = @core.PathSpec::new(
    verbs=droplet_verbs(rect, 1.12),
    fill=Some(solid(base.with_alpha(0.22))),
  )
  @paint.draw_path(ctx, glow)
  // listening rings behind the droplet
  if state_key(state) == "listening" {
    let center = rp(rect, 0.55, 0.61)
    let ring1 = @core.PathSpec::new(
      verbs=circle_verbs(center.x, center.y, 0.43 * d),
      stroke=Some(solid(base.with_alpha(0.55))),
      stroke_width=0.022 * d,
    )
    @paint.draw_path(ctx, ring1)
    let ring2 = @core.PathSpec::new(
      verbs=circle_verbs(center.x, center.y, 0.52 * d),
      stroke=Some(solid(base.with_alpha(0.28))),
      stroke_width=0.018 * d,
    )
    @paint.draw_path(ctx, ring2)
  }
  // droplet with vertical gradient
  let light = @core.Color::rgba(
    r=base.r + (1.0 - base.r) * 0.28,
    g=base.g + (1.0 - base.g) * 0.28,
    b=base.b + (1.0 - base.b) * 0.28,
  )
  let dark = @core.Color::rgba(
    r=base.r * 0.80,
    g=base.g * 0.80,
    b=base.b * 0.80,
  )
  let fill = @core.Brush::linear_gradient(
    start=rp(rect, 0.45, 0.25),
    end=rp(rect, 0.60, 0.90),
    start_color=light,
    end_color=dark,
  )
  let body = @core.PathSpec::new(
    verbs=droplet_verbs(rect, 1.0),
    fill=Some(fill),
  )
  @paint.draw_path(ctx, body)
  // default shine
  let shine_center = rp(rect, 0.44, 0.46)
  let shine = @core.PathSpec::new(
    verbs=circle_verbs(shine_center.x, shine_center.y, 0.035 * d),
    fill=Some(solid(@core.Color::white().with_alpha(0.36))),
  )
  @paint.draw_path(ctx, shine)
  let white = @core.Color::white().with_alpha(0.94)
  match state {
    Idle => ()
    Listening => {
      let c = rp(rect, 0.55, 0.64)
      let dot = @core.PathSpec::new(
        verbs=circle_verbs(c.x, c.y, 0.04 * d),
        fill=Some(solid(@core.Color::white().with_alpha(0.86))),
      )
      @paint.draw_path(ctx, dot)
    }
    Thinking => {
      // white crescent shimmer
      let c1 = rp(rect, 0.55, 0.645)
      let moon = @core.PathSpec::new(
        verbs=circle_verbs(c1.x, c1.y, 0.105 * d),
        fill=Some(solid(@core.Color::white().with_alpha(0.92))),
      )
      @paint.draw_path(ctx, moon)
      let c2 = rp(rect, 0.585, 0.605)
      let cut = @core.PathSpec::new(
        verbs=circle_verbs(c2.x, c2.y, 0.085 * d),
        fill=Some(solid(base)),
      )
      @paint.draw_path(ctx, cut)
    }
    Working => fill_round_rect(ctx, rect, 0.455, 0.615, 0.19, 0.06, 0.03, white)
    Paused => {
      fill_round_rect(ctx, rect, 0.455, 0.52, 0.055, 0.22, 0.025, white)
      fill_round_rect(ctx, rect, 0.59, 0.52, 0.055, 0.22, 0.025, white)
    }
    SearchError => {
      fill_round_rect(ctx, rect, 0.522, 0.47, 0.056, 0.195, 0.028, white)
      let c = rp(rect, 0.55, 0.75)
      let dot = @core.PathSpec::new(
        verbs=circle_verbs(c.x, c.y, 0.035 * d),
        fill=Some(solid(white)),
      )
      @paint.draw_path(ctx, dot)
    }
    Done => {
      let check = @core.PathSpec::new(
        verbs=[
          @core.PathVerb::MoveTo(rp(rect, 0.445, 0.645)),
          @core.PathVerb::LineTo(rp(rect, 0.525, 0.725)),
          @core.PathVerb::LineTo(rp(rect, 0.665, 0.555)),
        ],
        stroke=Some(solid(white)),
        stroke_width=0.06 * d,
        stroke_cap=Some(@core.StrokeCap::Round),
        stroke_join=Some(@core.StrokeJoin::Round),
      )
      @paint.draw_path(ctx, check)
    }
  }
}

///|
fn left_title(s : String) -> @moui.View[Msg] {
  @views.text(s, align=@core.TextAlign::TextStart).title()
}

///|
fn left_text(s : String, width : Double, wrap : Bool) -> @moui.View[Msg] {
  @views.text(s, align=@core.TextAlign::TextStart, width~, wrap~)
}

///|
fn left_caption(s : String, width : Double, wrap : Bool) -> @moui.View[Msg] {
  @views.text(s, align=@core.TextAlign::TextStart, width~, wrap~).caption()
}

///|
fn state_icon(state : KbState, size : Double) -> @moui.View[Msg] {
  @views.canvas(
    measure=fn(_c) { @core.Size::new(width=size, height=size) },
    draw=fn(ctx, rect) { draw_state_logo(ctx, rect, state) },
    semantics_label="kb " + state_label(state) + " logo",
  )
}

///|
fn realtime_card(model : Model) -> @moui.View[Msg] {
  let rt = model.rt
  let state_badge = @views.badge(
    "State: " + state_label(rt.state),
    tone=state_tone(rt.state),
  )
  let agent_badge = @views.badge(
    rt.agent_status,
    tone=if rt.agent_ok {
      @views.BadgeTone::Success
    } else {
      @views.BadgeTone::Warning
    },
  )
  let voice_badge = @views.badge(
    if rt.listening {
      "Mic: listening"
    } else if rt.voice_ok {
      "Mic: ready"
    } else {
      "Mic: offline"
    },
    tone=if rt.listening {
      @views.BadgeTone::Accent
    } else if rt.voice_ok {
      @views.BadgeTone::Success
    } else {
      @views.BadgeTone::Neutral
    },
  )
  let mode_badge = @views.badge(
    if rt.live {
      "LIVE · real input"
    } else {
      "dry-run"
    },
    tone=if rt.live {
      @views.BadgeTone::Danger
    } else {
      @views.BadgeTone::Warning
    },
  )
  let provider_badge = @views.badge(
    "Realtime model: " + rt.provider,
    tone=@views.BadgeTone::Neutral,
  )
  let talk_label = if rt.listening {
    "Stop listening (Ctrl+Shift+Space)"
  } else {
    "Talk (Ctrl+Shift+Space)"
  }
  let talk_variant = if rt.listening {
    @views.ButtonVariant::Outline
  } else {
    @views.ButtonVariant::Primary
  }
  let you_text = if !rt.transcript_partial.is_empty() {
    "You (partial): " + rt.transcript_partial
  } else if !rt.transcript_final.is_empty() {
    "You: " + rt.transcript_final
  } else {
    "You: —"
  }
  let kb_text = if !rt.say_text.is_empty() {
    "kb: " + rt.say_text
  } else if !rt.caption.is_empty() {
    "kb: " + rt.caption
  } else {
    "kb: —"
  }
  let status_line = rt.voice_status +
    "  |  " +
    rt.agent_status +
    "  |  " +
    hotkey_status_ref.val
  let children : Array[@moui.View[Msg]] = [
    left_title("Realtime voice & computer use (Skydive-style)"),
    left_caption(
      "Press Talk or Ctrl+Shift+Space and speak, or type below. kb streams Idle → Listening → Thinking → Working → Done, accepts mid-task steering, pauses when you move the mouse or type outside kb (user takeover), and stops on Esc×2. Voice capture/ASR is local (Windows SAPI zh-CN). Realtime planning auto-selects a model whose API key is present (deepseek / qwen / openai / gemini / realtime providers), falls back to fake:demo without keys, and captures the screen for planning while input stays dry-run unless Live control is on. Edit Model and click Apply model to switch provider:model.",
      800.0, true,
    ),
    @views.wrap(
      [state_badge, agent_badge, voice_badge, mode_badge, provider_badge],
      width=800.0,
      spacing=8.0,
      row_spacing=8.0,
    ),
    @views.row(
      [
        left_caption("Model", 46.0, false),
        @views.text_field(
          rt.provider_input,
          on_input=fn(s) { SetProviderInput(s) },
          placeholder="vendor:model e.g. deepseek:deepseek-flash / qwen:qwen3.5-plus / gemini-live:gemini-live-1 / fake:demo",
          variant=@views.TextFieldVariant::Plain,
          width=620.0,
        ),
        @views.button(
          "Apply model",
          on_click=ApplyProvider,
          variant=@views.ButtonVariant::Outline,
        ),
      ],
      spacing=8.0,
    ),
    @views.row(
      [
        @views.button(talk_label, on_click=ToggleVoice, variant=talk_variant),
        @views.button(
          if rt.state == Paused {
            "Resume"
          } else {
            "Pause"
          },
          on_click=PauseResume,
          variant=@views.ButtonVariant::Outline,
        ),
        @views.button(
          "Stop (Esc×2)",
          on_click=StopAll,
          variant=@views.ButtonVariant::Outline,
        ),
        @views.checkbox("Live control (real input)", checked=rt.live, on_change=fn(
          v,
        ) {
          ToggleLive(v)
        }),
      ],
      spacing=10.0,
    ),
    @views.row(
      [
        @views.text_field(
          rt.rt_input,
          on_input=fn(s) { SetRealtimeInput(s) },
          placeholder="Speak or type: 向下滚动 / 打开 github.com/trending / 你好 / press alt+f4",
          variant=@views.TextFieldVariant::Plain,
          width=650.0,
        ),
        @views.button(
          "Send",
          on_click=SendRealtimeInput,
          variant=@views.ButtonVariant::Primary,
        ),
      ],
      spacing=10.0,
    ),
    left_text(you_text, 800.0, true),
    left_text(kb_text, 800.0, true),
    left_caption(status_line, 800.0, true),
  ]
  if !rt.takeover_note.is_empty() {
    children.push(left_text("! " + rt.takeover_note, 800.0, true))
  }
  if !rt.agent_error.is_empty() || !rt.voice_error.is_empty() {
    children.push(@views.divider())
    children.push(left_title("Error / 诊断"))
    if !rt.agent_error.is_empty() {
      children.push(left_text("Agent: " + rt.agent_error, 800.0, true))
    }
    if !rt.voice_error.is_empty() {
      children.push(left_text("Voice: " + rt.voice_error, 800.0, true))
    }
    if !rt.error_hint.is_empty() {
      children.push(left_text("建议: " + rt.error_hint, 800.0, true))
    }
    children.push(
      @views.row(
        [
          @views.button(
            "Copy diagnostics",
            on_click=CopyDiagnostics,
            variant=@views.ButtonVariant::Outline,
          ),
          @views.button(
            "Dismiss",
            on_click=DismissError,
            variant=@views.ButtonVariant::Ghost,
          ),
          left_caption(
            if rt.log_path.is_empty() {
              "日志: 尚未连接 kb-agent"
            } else {
              "日志: " + rt.log_path
            },
            420.0,
            true,
          ),
        ],
        spacing=10.0,
      ),
    )
  }
  if rt.confirm_active {
    let secs = ((rt.confirm_ticks + 19) / 20).to_string()
    children.push(@views.divider())
    children.push(
      left_text(
        "确认请求 (" +
        secs +
        "s): " +
        rt.confirm_line +
        "  —  " +
        rt.confirm_reason,
        800.0,
        true,
      ),
    )
    children.push(
      @views.row(
        [
          @views.button(
            "Approve",
            on_click=ConfirmApprove(true),
            variant=@views.ButtonVariant::Primary,
          ),
          @views.button(
            "Cancel",
            on_click=ConfirmApprove(false),
            variant=@views.ButtonVariant::Outline,
          ),
          left_caption(
            "也可直接说“确认” / “取消”", 400.0, false,
          ),
        ],
        spacing=10.0,
      ),
    )
  }
  children.push(@views.divider())
  children.push(
    left_caption(
      if rt.log_path.is_empty() {
        "Activity log (JSONL agent log path becomes available when kb-agent is ready)"
      } else {
        "Activity log · local JSONL: " + rt.log_path
      },
      800.0,
      true,
    ),
  )
  children.push(
    @views.text_area(
      rt.log_text,
      on_input=fn(_s) { Noop },
      lines=7,
      variant=@views.TextFieldVariant::Plain,
      width=800.0,
    ),
  )
  @views.card(
    @views.column(children, spacing=8.0, align=@views.CrossAlign::Start),
    width=840.0,
    padding=20.0,
  )
}

///|
pub fn view(model : Model) -> @moui.View[Msg] {
  let provider = configured_provider()
  let allowed = provider_allowed(provider)
  let has_key = key_present()
  let platform = platform_label()
  let runs_dir = runs_dir_label()
  let kb_found = !model.kb_path.is_empty()
  let _ = model.refresh_tick

  let logo : @moui.View[Msg] = state_icon(model.state, 104.0)
  let title_col : @moui.View[Msg] = @views.column(
    [
      left_title("kb  (Klein Bottle)"),
      @views.text("未知没有边界，探索永无止境").caption(),
      @views.text(
        "MoonBit computer-use agent core | multi-provider (DeepSeek / Qwen / OpenAI / Gemini Live / fake) | cross-platform UI (MoUI + Skia)",
      ).caption(),
    ],
    spacing=4.0,
    align=@views.CrossAlign::Start,
  )
  let header : @moui.View[Msg] = @views.row([logo, title_col], spacing=18.0)

  let badges : @moui.View[Msg] = @views.wrap(
    [
      @views.badge(
        "State: " + state_label(model.state) + " — " + state_desc(model.state),
        tone=state_tone(model.state),
      ),
      @views.badge(
        "Provider registry: DeepSeek / Qwen / OpenAI / Gemini Live / fake",
        tone=@views.BadgeTone::Success,
      ),
      @views.badge(
        if model.rt.live {
          "LIVE control enabled"
        } else {
          "Realtime dry-run default"
        },
        tone=if model.rt.live {
          @views.BadgeTone::Danger
        } else {
          @views.BadgeTone::Warning
        },
      ),
      @views.badge("Platform: " + platform, tone=@views.BadgeTone::Neutral),
      @views.badge("v0.4.0", tone=@views.BadgeTone::Accent),
    ],
    width=840.0,
    spacing=8.0,
    row_spacing=8.0,
  )

  let status_children : Array[@moui.View[Msg]] = [
    left_title("Status"),
    left_text(
      "Provider registry: Chat Completions vendors (deepseek, qwen, doubao, zhipu, moonshot, openai, gemini OpenAI-compatible, openai-compatible via KB_BASE_URL), realtime WebSocket vendors (gemini-live, openai-realtime, qwen-realtime) and offline fake. Select the realtime model in the Model field above or via KB_PROVIDER; remote deciders remain disabled.",
      800.0, true,
    ),
    left_text(
      "Configured realtime provider: " +
      model.rt.provider +
      "   |   requested: " +
      provider_for_agent(model) +
      (if provider_has_key(provider_for_agent(model)) {
        "  [key ready]"
      } else if provider_allowed(provider_for_agent(model)) {
        "  [key missing]"
      } else {
        "  [unknown provider]"
      }),
      800.0,
      true,
    ),
    left_text(
      "API keys (values hidden): DeepSeek=" +
      (if env_nonempty("DEEPSEEK_API_KEY") ||
        env_nonempty("KB_DEEPSEEK_API_KEY") {
        "set"
      } else {
        "missing"
      }) +
      " · Qwen=" +
      (if env_nonempty("DASHSCOPE_API_KEY") || env_nonempty("QWEN_API_KEY") {
        "set"
      } else {
        "missing"
      }) +
      " · OpenAI=" +
      (if env_nonempty("OPENAI_API_KEY") { "set" } else { "missing" }) +
      " · Gemini=" +
      (if env_nonempty("GEMINI_API_KEY") || env_nonempty("GOOGLE_API_KEY") {
        "set"
      } else {
        "missing"
      }) +
      " · others via KB_API_KEY / vendor env",
      800.0,
      true,
    ),
    left_text(
      "Runtime: " +
      platform +
      "  |  mode: dry-run (plans and prints OS events, injects nothing)  |  runs dir: " +
      runs_dir,
      800.0,
      true,
    ),
    left_text(
      "kb CLI: " +
      (if kb_found {
        model.kb_path
      } else {
        "not found - build kb (moon build src/cmd/main) or set KB_CLI"
      }),
      800.0,
      true,
    ),
    @views.text("", width=800.0).caption(),
    @views.row(
      [
        left_caption("CLI path", 60.0, false),
        @views.text_field(
          model.kb_path,
          on_input=fn(s) { SetKbPath(s) },
          placeholder="path to kb executable (main.exe / main / kb)",
          variant=@views.TextFieldVariant::Plain,
          width=580.0,
        ),
        @views.button(
          "Refresh",
          on_click=Refresh,
          variant=@views.ButtonVariant::Outline,
        ),
      ],
      spacing=10.0,
    ),
  ]
  let status_card : @moui.View[Msg] = @views.card(
    @views.column(status_children, spacing=6.0, align=@views.CrossAlign::Start),
    width=840.0,
    padding=20.0,
  )

  // Skydive-style state logos: 7 cards in a row + tray icon settings.
  let state_cards : Array[@moui.View[Msg]] = []
  for st in all_states() {
    let current = state_key(st) == state_key(model.state)
    let st_click = st
    let tail = if current {
      @views.badge("Current", tone=@views.BadgeTone::Success)
    } else {
      @views.button(
        "Use",
        on_click=SetState(st_click),
        variant=@views.ButtonVariant::Outline,
        size=@views.ButtonSize::Small,
      )
    }
    let card_content : @moui.View[Msg] = @views.column(
      [
        state_icon(st, 54.0),
        left_text(state_label(st), 90.0, true),
        left_caption(state_desc(st), 90.0, true),
        tail,
      ],
      spacing=3.0,
      align=@views.CrossAlign::Center,
    )
    state_cards.push(@views.card(card_content, width=106.0, padding=8.0))
  }
  let states_wrap : @moui.View[Msg] = @views.wrap(
    state_cards,
    width=800.0,
    spacing=6.0,
    row_spacing=8.0,
  )
  let tray_on = model.tray_mode != "off"
  let follow_variant = if model.tray_mode == "state" {
    @views.ButtonVariant::Primary
  } else {
    @views.ButtonVariant::Outline
  }
  let classic_variant = if model.tray_mode == "classic" {
    @views.ButtonVariant::Primary
  } else {
    @views.ButtonVariant::Outline
  }
  let states_card : @moui.View[Msg] = @views.card(
    @views.column(
      [
        left_title("Logo states & small tray icon"),
        left_caption(
          "Skydive-style kb states: a finished run switches the header and tray icon to Done or Can't find Search; click Use to preview any state (Idle, Listening, Thinking, Working, Paused, Can't find Search, Done) in the header and tray icon.",
          800.0, true,
        ),
        states_wrap,
        @views.divider(),
        left_title("Small icon settings"),
        left_caption(
          "The kb icon in the Windows notification area only exists while kb is running. Closing the window now hides kb to the tray instead of quitting, left-click restores the window, and right-click -> Exit quits for real. The tray icon can follow the current state logo or stay on the classic Klein Bottle logo.",
          800.0, true,
        ),
        @views.row(
          [
            @views.checkbox("Show kb tray icon", checked=tray_on, on_change=fn(
              v,
            ) {
              ToggleTray(v)
            }),
            @views.button(
              "Tray: follow state",
              on_click=SetTrayMode("state"),
              variant=follow_variant,
            ),
            @views.button(
              "Tray: classic logo",
              on_click=SetTrayMode("classic"),
              variant=classic_variant,
            ),
          ],
          spacing=10.0,
        ),
        @views.checkbox(
          "Start kb when Windows starts (keep the tray icon after sign-in)",
          checked=model.autostart,
          on_change=fn(v) { ToggleAutostart(v) },
        ),
        left_caption(tray_status_ref.val, 800.0, true),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=840.0,
    padding=20.0,
  )

  let task_card : @moui.View[Msg] = @views.card(
    @views.column(
      [
        left_title("Task"),
        left_caption(
          "Type a task. Run invokes the MoonBit kb core in dry-run mode and shows its log and timing table.",
          800.0, true,
        ),
        @views.text_area(
          model.task,
          on_input=fn(s) { SetTask(s) },
          placeholder="e.g. scroll down 2  /  open github.com/trending  /  Say hello then done \"ok\"",
          lines=3,
          width=800.0,
        ),
        @views.row(
          [
            @views.checkbox(
              "Offline demo for legacy Run dry-run (fake:demo | no key | no network | no cost)",
              checked=model.offline_fake,
              on_change=fn(v) { ToggleFake(v) },
            ),
            @views.spacer(weight=1.0),
            @views.button(
              "Clear output",
              on_click=ClearOutput,
              variant=@views.ButtonVariant::Ghost,
            ),
            @views.button(
              "Run dry-run",
              on_click=RunTask,
              variant=@views.ButtonVariant::Primary,
            ),
          ],
          spacing=12.0,
        ),
      ],
      spacing=10.0,
      align=@views.CrossAlign::Start,
    ),
    width=840.0,
    padding=20.0,
  )

  let exit_tone = if model.last_exit == 0 {
    @views.BadgeTone::Success
  } else {
    @views.BadgeTone::Danger
  }
  let output_card : @moui.View[Msg] = @views.card(
    @views.column(
      [
        @views.row(
          [
            left_title("Output"),
            @views.badge(model.last_status, tone=exit_tone),
            @views.badge("exit " + model.last_exit.to_string(), tone=exit_tone),
          ],
          spacing=8.0,
        ),
        left_caption(
          "Tip: keep Offline demo checked for free scripted runs, or uncheck it to plan with DeepSeek Flash (uses your API key).",
          800.0, true,
        ),
        @views.text_area(
          model.output,
          on_input=fn(s) { SetOutput(s) },
          lines=13,
          variant=@views.TextFieldVariant::Plain,
          width=800.0,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=840.0,
    padding=20.0,
  )

  let footer : @moui.View[Msg] = left_caption(
    "Cross-platform: MoUI + Skia renderer (Windows / macOS / Linux). Realtime computer use defaults to dry-run; enable Live control to inject real input on Windows with confirmation. Legacy CLI dry-run and replay remain available below.",
    840.0, true,
  )

  let content : @moui.View[Msg] = @views.column(
    [
      header,
      badges,
      realtime_card(model),
      status_card,
      states_card,
      task_card,
      output_card,
      footer,
    ],
    spacing=14.0,
    align=@views.CrossAlign::Start,
  )
  @views.center(
    @views.scroll_view(content, width=860.0, height=660.0, shows_indicator=true),
  )
}

///|
fn poll_timer_source() -> @services.TimerSource {
  @services.TimerSource::from_native_timer(
    start=poll_timer_start_ffi,
    cancel=poll_timer_cancel_ffi,
  )
}

///|
fn subscriptions(_model : Model) -> @moui.Subscription[Msg] {
  poll_timer_source().subscription(
    interval_ms=50.0,
    map=_frame => AgentPoll,
    key="kb.realtime.poll",
    label="Realtime agent/voice poll",
  )
}

///|
pub fn program() -> @moui.Program[Model, Msg] {
  @moui.Program::simple(init=Model::new(), update~, view~, subscriptions~)
}
