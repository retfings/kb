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
    "- Chat and realtime providers are selected as vendor:model (deepseek / qwen / doubao / zhipu / moonshot / openai / gemini / realtime vendors / openai-compatible / fake).\n" +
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
    provider_for_agent(model)
  }
  if kb.is_empty() {
    model.rt.state = SearchError
    model.rt.caption = "kb CLI missing"
    persist_tray(SearchError, model.tray_mode)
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
    ">>> provider " + provider + ": this may use your API quota\n\n"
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
  persist_tray(next_state, model.tray_mode)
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
      persist_tray(st, model.tray_mode)
      overlay_sync(model)
      with_model(model, state=st, last_status="State set to " + state_label(st))
    }
    SetTrayMode(mode) => {
      let m = if mode == "off" || mode == "classic" || mode == "state" {
        mode
      } else {
        "state"
      }
      persist_tray(model.state, m)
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
      persist_tray(model.state, m)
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
      persist_tray(Idle, model.tray_mode)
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
        send_confirm(rt, approve)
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
