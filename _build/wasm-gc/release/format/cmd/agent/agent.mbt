///|
struct Agent {
  mut provider_spec : String
  mut live : Bool
  mut platform : String
  mut confirmations : Bool
  viewport_w : Int32
  viewport_h : Int32
  mut state : String
  mut seq : Int32
  mut busy : Bool
  mut cancel : Bool
  mut stopping : Bool
  mut paused : Bool
  mut shutdown : Bool
  mut listening : Bool
  steers : Array[String]
  mut current_task : String
  mut last_task : String
  mut paused_task : String?
  mut confirm_active : Bool
  mut confirm_id : String
  mut confirm_answer : Int32
}

///|
fn new_agent() -> Agent {
  let cfg = @kb.load_config()
  let provider = if cfg.provider.is_empty() {
    "fake:demo"
  } else {
    cfg.provider
  }
  let provider = if @kb.provider_enabled(@kb.split_spec(provider).0) {
    provider
  } else {
    "fake:demo"
  }
  {
    provider_spec: provider,
    live: false,
    platform: cfg.platform,
    confirmations: true,
    viewport_w: if cfg.viewport_w > 0 {
      cfg.viewport_w
    } else {
      1280
    },
    viewport_h: if cfg.viewport_h > 0 {
      cfg.viewport_h
    } else {
      720
    },
    state: "idle",
    seq: 0,
    busy: false,
    cancel: false,
    stopping: false,
    paused: false,
    shutdown: false,
    listening: false,
    steers: [],
    current_task: "",
    last_task: "",
    paused_task: None,
    confirm_active: false,
    confirm_id: "",
    confirm_answer: 0,
  }
}

///|
fn make_cfg(agent : Agent) -> @kb.Config {
  let cfg = @kb.load_config()
  cfg.provider = agent.provider_spec
  cfg.platform = agent.platform
  cfg.live = agent.live
  cfg.dry_run = !agent.live
  cfg.yes_live = agent.live
  cfg.capture = agent.live ||
    agent.provider_spec.to_lower().has_prefix("deepseek")
  cfg.quiet = true
  cfg.confirmations = agent.confirmations
  cfg.no_confirm = !agent.confirmations
  cfg.max_turns = if agent.live { 8 } else { 3 }
  cfg.max_seconds = 90.0
  cfg
}

///|
fn make_frame(agent : Agent) -> @kb.Frame {
  let mut w = agent.viewport_w
  let mut h = agent.viewport_h
  if agent.live {
    let (sw, sh) = @kb.live_screen_size()
    if sw > 0 && sh > 0 {
      w = sw
      h = sh
    }
  }
  @kb.Frame::new(w, h, @kb.now_s(), 0)
}

///|
async fn await_confirm(agent : Agent, line : String, reason : String) -> Bool {
  agent.seq += 1
  let id = "c" + agent.seq.to_string()
  agent.confirm_active = true
  agent.confirm_answer = 0
  agent.confirm_id = id
  emit_state(agent, "paused", "等待确认: " + shorten(line, 60))
  emit(
    obj([
      ("type", Json::string("confirm.request")),
      ("id", Json::string(id)),
      ("line", Json::string(line)),
      ("reason", Json::string(reason)),
    ]),
  )
  while agent.confirm_answer == 0 &&
        !agent.stopping &&
        !agent.paused &&
        !agent.cancel {
    @async.sleep(20)
  }
  let approved = agent.confirm_answer == 1
  agent.confirm_active = false
  agent.confirm_answer = 0
  emit(
    obj([
      ("type", Json::string("confirm.resolved")),
      ("id", Json::string(id)),
      ("approved", Json::boolean(approved)),
    ]),
  )
  approved
}

///|
async fn spawn_task(
  agent : Agent,
  root : @async.TaskGroup[Unit],
  task : String,
) -> Unit {
  agent.busy = true
  agent.cancel = false
  agent.stopping = false
  agent.paused = false
  agent.paused_task = None
  agent.confirm_active = false
  agent.confirm_answer = 0
  agent.steers.clear()
  agent.current_task = task
  agent.last_task = task
  emit_state(agent, "thinking", "Thinking…")
  root.spawn_bg(() => run_task_loop(agent, task))
}

///|
async fn stop_agent(agent : Agent) -> Unit {
  agent.stopping = true
  agent.cancel = true
  agent.paused = false
  agent.paused_task = None
  agent.steers.clear()
  if agent.confirm_active {
    agent.confirm_answer = -1
  }
  if !agent.busy {
    agent.stopping = false
    emit_state(agent, "idle", "Stopped")
  }
}

///|
async fn pause_agent(agent : Agent) -> Unit {
  if agent.busy {
    agent.cancel = true
    agent.paused = true
    agent.paused_task = Some(agent.current_task)
    agent.steers.clear()
    if agent.confirm_active {
      agent.confirm_answer = -1
    }
    emit_state(agent, "paused", "Paused — 你已接管")
  } else {
    agent.paused = true
    agent.paused_task = Some(agent.last_task)
    emit_state(agent, "paused", "Paused")
  }
}

///|
async fn resume_agent(agent : Agent, root : @async.TaskGroup[Unit]) -> Unit {
  if agent.paused || agent.state == "paused" {
    agent.paused = false
    let t = agent.paused_task
    agent.paused_task = None
    match t {
      Some(task) =>
        if !agent.busy && !clean(task).is_empty() {
          spawn_task(agent, root, task)
        } else if !agent.busy {
          emit_state(agent, "idle", "Ready")
        }
      None => if !agent.busy { emit_state(agent, "idle", "Ready") }
    }
  }
}

///|
fn is_approve_word(s : String) -> Bool {
  let low = s.to_lower()
  low == "确认" ||
  low == "确定" ||
  low == "是" ||
  low == "好" ||
  low == "yes" ||
  low == "y" ||
  low == "ok" ||
  low == "okay" ||
  low == "approve" ||
  low == "go ahead" ||
  low == "go"
}

///|
fn is_reject_word(s : String) -> Bool {
  let low = s.to_lower()
  low == "取消" ||
  low == "不" ||
  low == "不要" ||
  low == "no" ||
  low == "n" ||
  low == "cancel" ||
  low == "拒绝" ||
  low == "算了"
}

///|
async fn handle_text(
  agent : Agent,
  root : @async.TaskGroup[Unit],
  raw : String,
) -> Unit {
  let t = clean(raw)
  if t.is_empty() {
    return
  }
  emit_transcript(t, true)
  let low = t.to_lower()
  if agent.confirm_active {
    if is_approve_word(t) {
      agent.confirm_answer = 1
      return
    }
    if is_reject_word(t) || low == "停止" || low == "stop" {
      agent.confirm_answer = -1
      agent.cancel = true
      return
    }
  }
  if low == "停" ||
    low == "停止" ||
    low == "stop" ||
    low == "停止聆听" ||
    low == "退出" {
    stop_agent(agent)
    return
  }
  if low == "暂停" || low == "pause" {
    pause_agent(agent)
    return
  }
  if low == "继续" || low == "恢复" || low == "resume" || low == "continue" {
    if agent.paused || agent.state == "paused" {
      resume_agent(agent, root)
      return
    }
  }
  if low == "取消" || low == "cancel" {
    stop_agent(agent)
    return
  }
  if is_approve_word(t) && !agent.confirm_active {
    return
  }
  if agent.paused {
    agent.paused = false
    agent.paused_task = None
  }
  if agent.busy {
    agent.cancel = true
    agent.steers.push(t)
    emit_state(agent, "thinking", "Steering · " + shorten(t, 60))
    return
  }
  spawn_task(agent, root, t)
}
