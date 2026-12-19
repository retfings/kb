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
fn send_confirm(rt : Rt, approve : Bool) -> Unit {
  send_agent(
    "{\"type\":\"confirm\",\"id\":\"" +
    json_escape(rt.confirm_id) +
    "\",\"approve\":" +
    (if approve { "true" } else { "false" }) +
    "}",
  )
}

///|
fn drain_proc_lines(idx : Int32, handle : (String) -> Unit) -> Unit {
  let mut count = 0
  while count < 200 {
    let line = decode_utf8(proc_poll_ffi(idx))
    if line.is_empty() {
      break
    }
    handle(line)
    count += 1
  }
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
      "openai-live:gpt-live-1.2", "gemini-3.8-live", "grok-voice:grok-voice-3.0",
      "azure-voice-live", "doubao-realtime", "baidu-realtime", "nova-sonic", "openai-realtime:gpt-realtime-2.1-mini",
      "gemini-live:gemini-live-1", "openai:gpt-4.1", "fake:demo",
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
        rt.error_hint = "请检查 provider 格式 vendor:model 与环境变量 API Key；支持 deepseek / qwen / openai / doubao / zhipu / moonshot / gemini / gemini-3.8-live / gemini-live / openai-live / openai-realtime / grok-voice / nova-sonic / azure-voice-live / qwen-realtime / doubao-realtime / baidu-realtime / openai-compatible / fake。"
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
  drain_proc_lines(0, fn(line) { apply_agent_line(rt, line) })
  drain_proc_lines(1, fn(line) { apply_voice_line(model, line) })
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
  if (flags & 16) != 0 {
    // Tray menu Exit: clean up tray/overlay/child helpers and quit the UI process.
    rt_log(rt, "tray Exit requested; shutting down")
    stop_shell()
    @env.exit(0)
  }
  if (flags & 1) != 0 || take_hotkey_toggle() {
    voice_toggle(model)
  }
  if (flags & 2) != 0 {
    stop_all_runtime(model)
    persist_tray(Idle, model.tray_mode)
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
      send_confirm(rt, false)
      rt.confirm_active = false
      rt_log(rt, "confirmation timed out after 5s; cancelled")
    }
  }
  if rt.state != model.state {
    persist_tray(rt.state, model.tray_mode)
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
