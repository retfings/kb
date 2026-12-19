///|
/// kb-agent: long-lived realtime session process for the kb UI.
///
/// Protocol: newline-delimited JSON on stdin/stdout (see docs/REALTIME.md).
/// The process owns the task session, local quick commands, the streaming
/// DeepSeek/fake planner loop, the safety gate and live input execution.
/// Voice capture/ASR runs in the separate kb-voice helper; the UI forwards
/// final transcripts and control messages into this process.

#borrow(target)
extern "C" fn shell_open_ffi(target : Bytes) -> Int32 = "kb_agent_shell_open"

///|
extern "C" fn screen_info_ffi() -> Bytes = "kb_agent_screen_info"

///|
extern "C" fn log_path_ffi() -> Bytes = "kb_agent_log_path"

///|
#borrow(line)
extern "C" fn log_line_ffi(is_out : Int32, line : Bytes) -> Unit = "kb_agent_log"

///|
fn log_path_text() -> String {
  decode_utf8(log_path_ffi())
}

///|
fn decode_utf8(b : Bytes) -> String {
  @utf8.decode_lossy(b[:])
}

///|
fn now_s() -> Double {
  @env.now().to_double() / 1000.0
}

///|
fn json_str(j : Json, key : String) -> String? {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn json_bool(j : Json, key : String) -> Bool? {
  match j {
    Json::Object(m) =>
      match m.get(key) {
        Some(Json::True) => Some(true)
        Some(Json::False) => Some(false)
        _ => None
      }
    _ => None
  }
}

///|
fn obj(pairs : Array[(String, Json)]) -> Json {
  let m : Map[String, Json] = Map::new()
  for p in pairs {
    m[p.0] = p.1
  }
  Json::object(m)
}

///|
async fn emit(j : Json) -> Unit {
  let line = j.stringify()
  log_line_ffi(1, @ffi.to_cstr(line))
  try {
    @stdio.stdout.write(line + "\n")
  } catch {
    _ => ()
  }
}

///|
fn clean(s : String) -> String {
  @kb.trim_str(s)
}

///|
fn shorten(s : String, n : Int32) -> String {
  let t = s.replace_all(old="\n", new=" ")
  if t.length() > n {
    t.substring(start=0, end=n) + "…"
  } else {
    t
  }
}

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
    viewport_w: if cfg.viewport_w > 0 { cfg.viewport_w } else { 1280 },
    viewport_h: if cfg.viewport_h > 0 { cfg.viewport_h } else { 720 },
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
async fn emit_state(agent : Agent, state : String, caption : String) -> Unit {
  agent.state = state
  agent.seq += 1
  emit(
    obj([
      ("type", Json::string("state")),
      ("state", Json::string(state)),
      ("caption", Json::string(caption)),
      ("seq", Json::number(agent.seq.to_double())),
      ("listening", Json::boolean(agent.listening)),
      ("live", Json::boolean(agent.live)),
      ("provider", Json::string(agent.provider_spec)),
    ]),
  )
}

///|
async fn emit_action(
  agent : Agent,
  line : String,
  status : String,
  detail : String
) -> Unit {
  emit(
    obj([
      ("type", Json::string("action")),
      ("line", Json::string(line)),
      ("status", Json::string(status)),
      ("detail", Json::string(detail)),
      ("mode", Json::string(if agent.live { "live" } else { "dry-run" })),
      ("seq", Json::number(agent.seq.to_double())),
    ]),
  )
}

///|
async fn emit_say(text : String) -> Unit {
  emit(
    obj([
      ("type", Json::string("say")),
      ("text", Json::string(text)),
    ]),
  )
}

///|
async fn emit_done(summary : String) -> Unit {
  emit(
    obj([
      ("type", Json::string("done")),
      ("summary", Json::string(summary)),
    ]),
  )
}

///|
fn error_hint(message : String) -> String {
  let low = message.to_lower()
  if low.contains("no api key") || low.contains("api key") || low.contains("http 401") || low.contains("http 403") {
    "请检查模型供应商对应的 API Key 环境变量（DEEPSEEK_API_KEY / DASHSCOPE_API_KEY / OPENAI_API_KEY / GEMINI_API_KEY 等），或把模型切换为 fake:demo。"
  } else if low.contains("timed out") || low.contains("timeout") {
    "模型或网络响应超时；已尝试自动重试。请检查网络/代理，或降低截图尺寸/换用更快的模型。"
  } else if low.contains("connection") || low.contains("network") || low.contains("stream failed") || low.contains("readerclosed") {
    "连接模型服务失败；请检查网络、代理和 base URL（openai-compatible 可用 KB_BASE_URL）。"
  } else if low.contains("最大步数") || low.contains("max turns") {
    "任务达到最大轮数；可以拆分任务、减少步骤，或提高 max-turns。"
  } else if low.contains("denied") || low.contains("confirm") {
    "动作被安全门拦截或未确认；请确认任务描述，必要时在界面上 Approve 或重试。"
  } else {
    "可点击 Copy diagnostics 复制诊断信息与最近日志，或运行 scripts/auto_iterate.py 汇总日志定位问题。"
  }
}

///|
async fn emit_error(message : String) -> Unit {
  emit(
    obj([
      ("type", Json::string("error")),
      ("message", Json::string(message)),
      ("hint", Json::string(error_hint(message))),
      ("log_path", Json::string(log_path_text())),
    ]),
  )
}

///|
async fn emit_transcript(text : String, is_final : Bool) -> Unit {
  emit(
    obj([
      ("type", Json::string("transcript")),
      ("final", Json::string(if is_final { text } else { "" })),
      ("partial", Json::string(if is_final { "" } else { text })),
    ]),
  )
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
  @kb.Frame::new(w, h, now_s(), 0)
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
struct Exec {
  live : Bool
  threshold : Double
  task : String
  mut frame : @kb.Frame
  gate : @kb.SafetyGate
  held : @kb.HeldState
  tasks : @kb.TaskStore
  confirmed : Array[String]
  feedback : Array[String]
  said : Array[String]
  mut done_summary : String?
  mut last_error : String
  mut killed : Bool
  mut n_cmds : Int32
}

///|
fn new_exec(agent : Agent, cfg : @kb.Config, task : String) -> Exec {
  {
    live: agent.live,
    threshold: cfg.risk_threshold,
    task,
    frame: make_frame(agent),
    gate: @kb.SafetyGate::new(
      agent.live,
      agent.confirmations,
      agent.platform,
      cfg.risk_threshold,
      cfg.risk_check,
    ),
    held: @kb.HeldState::new(),
    tasks: @kb.TaskStore::new(),
    confirmed: [],
    feedback: [],
    said: [],
    done_summary: None,
    last_error: "",
    killed: false,
    n_cmds: 0,
  }
}

///|
fn recent_confirmed(items : Array[String]) -> String {
  let start = if items.length() > 4 { items.length() - 4 } else { 0 }
  let sb = StringBuilder()
  let mut first = true
  for i in start..<items.length() {
    if !first {
      sb.write_string("; ")
    }
    first = false
    sb.write_string(items[i])
  }
  sb.to_string()
}

///|
async fn Exec::run_cmd(self : Exec, agent : Agent, cmd : @kb.Command) -> Unit {
  if agent.cancel || agent.stopping || agent.paused {
    return
  }
  let line = @kb.command_raw(cmd)
  let verb = @kb.command_verb(cmd)
  let text = @kb.command_text(cmd)
  self.n_cmds += 1
  let base_v = self.gate.assess(cmd, self.task, recent_confirmed(self.confirmed))
  let verdict = self.gate.finalize_verdict(cmd, base_v)
  let mut action = @kb.verdict_action(verdict)
  let reason = @kb.verdict_reason(verdict)
  if action == "confirm" {
    // Skydive-style steering: routine clicks/typing remain fluid. The legacy
    // risk score includes recent transcript text (e.g. a `say` line mentioning
    // "post"), so re-score the command against the user's task only here.
    let mut need_confirm = true
    if reason.has_prefix("risk ") {
      let cmd_risk = @kb.risk_score(line + " " + self.task)
      if cmd_risk < self.threshold && verb != "press" {
        need_confirm = false
      }
    } else if reason == "the focused element is unknown" &&
      verb == "type" &&
      !@kb.has_line_break_text(text) {
      let cmd_risk = @kb.risk_score(text + " " + self.task)
      if cmd_risk < self.threshold {
        need_confirm = false
      }
    }
    if need_confirm {
      let ok = await_confirm(agent, line, reason)
      if ok {
        action = "allow"
      } else {
        action = "deny"
      }
    } else {
      action = "allow"
    }
  }
  if action == "deny" {
    emit_action(agent, line, "denied", reason)
    self.confirmed.push(line + " (denied: " + reason + ")")
    self.feedback.push(line + " was denied: " + reason)
    self.gate.commit(cmd, verdict)
    return
  }
  emit_state(agent, "working", "Working · " + shorten(line, 56))
  let mut detail = ""
  let mut errored = false
  let mut killed = false
  if verb == "say" {
    self.said.push(text)
    detail = text
    emit_say(text)
    emit_state(agent, "working", shorten(text, 80))
  } else if verb == "done" {
    let summary = if clean(text).is_empty() { "done" } else { text }
    self.done_summary = Some(summary)
    detail = summary
  } else if verb == "note" {
    self.tasks.note_active(text)
    detail = text
  } else if verb == "task" {
    detail = self.tasks.apply(cmd)
  } else if verb == "inspect" || verb == "copy" {
    detail = "not available in this build"
  } else if verb == "point_at" {
    detail = text
  } else if verb == "open" {
    if self.live {
      let rc = shell_open_ffi(@ffi.to_cstr(text))
      if rc != 0 {
        errored = true
        detail = "could not open: " + text
      } else {
        detail = "opened " + text
      }
    } else {
      detail = "would open " + text + " (dry-run)"
    }
  } else if @kb.is_known_verb(verb) {
    let evs = @kb.plan_events(cmd, self.held)
    if self.live {
      match @kb.post_live_events(evs, self.frame, true) {
        LiveOk => {
          detail = "live: " + evs.length().to_string() + " event(s)"
        }
        LiveKilled => {
          killed = true
          self.killed = true
          detail = "stopped by Esc x2"
        }
        LiveError(e) => {
          errored = true
          detail = e
        }
      }
    } else {
      let sb = StringBuilder()
      let mut first = true
      for ev in evs {
        if !first {
          sb.write_string("; ")
        }
        first = false
        sb.write_string(ev.describe())
      }
      detail = "simulated: " + shorten(sb.to_string(), 160)
    }
  } else {
    detail = "unknown command"
  }
  if killed {
    emit_action(agent, line, "killed", detail)
    return
  }
  if errored {
    self.last_error = detail
    self.feedback.push(line + " failed: " + detail)
    self.confirmed.push(line + " (error: " + detail + ")")
    emit_action(agent, line, "error", detail)
  } else {
    self.confirmed.push(line + " (ok)")
    emit_action(agent, line, "ok", detail)
  }
  self.gate.commit(cmd, verdict)
}

///|
async fn Exec::release(self : Exec, agent : Agent) -> Unit {
  let released = @kb.release_all(self.held)
  if released.length() > 0 && self.live {
    let _ = @kb.post_live_events(released, self.frame, false)
  }
}

///|
fn quote_url(url : String) -> String {
  @kb.quote_text(url)
}

///|
fn looks_like_url(s : String) -> Bool {
  let low = s.to_lower()
  if low.has_prefix("http://") || low.has_prefix("https://") {
    return true
  }
  !s.contains(" ") && s.contains(".") && !s.contains("\n")
}

///|
fn scroll_step(text : String) -> Int32 {
  let mut n = 1
  for c in text.to_array() {
    if c >= '1' && c <= '9' {
      n = c.to_int() - '1'.to_int() + 1
    } else if c == '两' || c == '二' {
      n = 2
    } else if c == '三' {
      n = 3
    }
  }
  n
}

///|
enum Quick {
  Greeting
  ScreenQuestion
  Lines(Array[String])
  QuickError(String)
  Planner
}

///|
fn kv_get(raw : String, key : String) -> String {
  for line in raw.split("\n").to_array() {
    let l = line.to_owned()
    match l.find("=") {
      Some(i) => {
        let k = clean(l.substring(start=0, end=i))
        if k == key {
          return clean(l.substring(start=i + 1))
        }
      }
      None => ()
    }
  }
  ""
}

///|
fn kv_int(raw : String, key : String, fallback : Int32) -> Int32 {
  let v = kv_get(raw, key)
  if v.is_empty() {
    fallback
  } else {
    @string.parse_int(v) catch {
      _ => fallback
    }
  }
}

///|
fn build_screen_reply(raw : String) -> String {
  if clean(raw).is_empty() {
    return "当前无法读取屏幕/前台窗口信息（本地屏幕信息查询目前仅支持 Windows）。"
  }
  let title = kv_get(raw, "title")
  let process = kv_get(raw, "process")
  let idx = kv_int(raw, "monitor_index", 1)
  let count = kv_int(raw, "monitor_count", 1)
  let width = kv_int(raw, "monitor_width", 0)
  let height = kv_int(raw, "monitor_height", 0)
  let primary = kv_int(raw, "monitor_primary", 1) == 1
  let cursor_idx = kv_int(raw, "cursor_monitor", idx)
  let monitor_label = if count > 1 {
    "第 " + idx.to_string() + "/" + count.to_string() + " 个显示器"
  } else {
    "显示器（共 1 个）"
  }
  let role = if primary { "主显示器" } else { "扩展显示器" }
  let size_text = if width > 0 && height > 0 {
    width.to_string() + "×" + height.to_string()
  } else {
    "尺寸未知"
  }
  let window_title = if title.is_empty() { "（无标题窗口）" } else { title }
  let app_name = if process.is_empty() { "未知应用" } else { process }
  let mut reply = "你现在在" +
    monitor_label +
    "上（" +
    size_text +
    "，" +
    role +
    "），前台窗口是「" +
    window_title +
    "」（应用：" +
    app_name +
    "）。"
  if cursor_idx != idx && cursor_idx > 0 {
    reply = reply + " 鼠标当前在第 " + cursor_idx.to_string() + " 个显示器上。"
  }
  reply
}

///|
fn quick_plan(agent : Agent, raw : String) -> Quick {
  let t = clean(raw)
  if t.is_empty() {
    return QuickError("empty request")
  }
  let low = t.to_lower()
  let trimmed = low.replace_all(old="。", new="").replace_all(
    old="！",
    new="",
  ).replace_all(old="？", new="").replace_all(old="!", new="").replace_all(
    old=".",
    new="",
  )
  let compact = trimmed.replace_all(old=" ", new="").replace_all(
    old="\t",
    new="",
  ).replace_all(old=",", new="").replace_all(old="，", new="")
  let has_screen_word = compact.contains("屏幕") ||
    compact.contains("显示器") ||
    compact.contains("窗口") ||
    compact.contains("应用") ||
    compact.contains("界面")
  let is_screen_q = compact.contains("哪个屏幕") ||
    compact.contains("哪个显示器") ||
    compact.contains("什么屏幕") ||
    compact.contains("哪个窗口") ||
    compact.contains("什么窗口") ||
    compact.contains("当前窗口") ||
    compact.contains("什么应用") ||
    compact.contains("哪个应用") ||
    compact.contains("什么界面") ||
    compact.contains("哪个界面") ||
    compact.contains("屏幕上面") ||
    compact.contains("在屏幕上") ||
    (has_screen_word &&
      (compact.contains("我在") ||
        compact.contains("我现在") ||
        compact.contains("当前") ||
        compact.contains("哪个") ||
        compact.contains("什么") ||
        compact.contains("哪根") ||
        compact.contains("在哪") ||
        compact.contains("哪里") ||
        compact.contains("哪儿") ||
        compact.contains("上面")))
  if is_screen_q {
    let info = @utf8.decode_lossy(screen_info_ffi()[:])
    if !clean(info).is_empty() {
      return ScreenQuestion
    }
  }
  if trimmed == "你好" ||
    trimmed == "您好" ||
    trimmed == "hello" ||
    trimmed == "hi" ||
    trimmed == "嗨" ||
    (trimmed.has_suffix("你好") && trimmed.length() <= 12) ||
    (trimmed.has_prefix("你好") && trimmed.length() <= 8) {
    return Greeting
  }
  let frame = make_frame(agent)
  let w = frame.width
  let h = frame.height
  // English instant commands (scroll down 2, open github.com/..., type ...).
  match @kb.instant_match(t, None, 0.0, agent.platform, "") {
    Some(intent) =>
      match @kb.instant_plan(intent, w, h, None) {
        Ok(lines) => return Lines(lines)
        Err(e) => return QuickError(e)
      }
    None => ()
  }
  // Raw command lines typed directly (useful for tests and power users).
  let first_word = match low.find(" ") {
    Some(i) => low.substring(start=0, end=i)
    None => low
  }
  let verb_words = [
    "scroll", "click", "double", "move", "drag", "type", "press", "hold",
    "release", "wait", "say", "note", "done", "task", "open",
  ]
  if verb_words.contains(first_word) {
    let lines : Array[String] = []
    for part in t.split("\n").to_array() {
      let l = clean(part.to_owned())
      if !l.is_empty() {
        lines.push(l)
      }
    }
    return Lines(lines)
  }
  // Chinese quick commands.
  if t.contains("向上滚动") ||
    t.contains("往上滚") ||
    t.contains("上滑") ||
    trimmed == "scroll up" {
    let dy = -(h.to_double() * 0.65).round().to_int() *
      scroll_step(t)
    return Lines(["scroll \{w / 2} \{h / 2} 0 \{dy}"])
  }
  if t.contains("向下滚动") ||
    t.contains("往下滚") ||
    t.contains("下滑") ||
    trimmed == "scroll down" {
    let dy = (h.to_double() * 0.65).round().to_int() * scroll_step(t)
    return Lines(["scroll \{w / 2} \{h / 2} 0 \{dy}"])
  }
  if t.contains("静音") && !t.contains("取消静音") {
    return Lines(["press mute"])
  }
  if t.contains("取消静音") || t.contains("音量增大") || t.contains("大点声") {
    return Lines(["press volumeup"])
  }
  if t.contains("音量减小") || t.contains("小点声") {
    return Lines(["press volumedown"])
  }
  for prefix in ["输入", "打字", "键入"] {
    if clean(t).has_prefix(prefix) {
      let rest = clean(t.substring(start=prefix.length()))
      if rest.is_empty() {
        return QuickError("要输入什么？")
      }
      return Lines(["type " + @kb.quote_text(rest)])
    }
  }
  let type_prefixes = ["type ", "write "]
  for prefix in type_prefixes {
    if low.has_prefix(prefix) {
      let rest = clean(t.substring(start=prefix.length()))
      if rest.is_empty() {
        return QuickError("nothing to type")
      }
      return Lines(["type " + @kb.quote_text(rest)])
    }
  }
  let open_prefixes = ["打开 ", "打开"]
  for prefix in open_prefixes {
    if t.has_prefix(prefix) {
      let rest = clean(t.substring(start=prefix.length()))
      if looks_like_url(rest) {
        return Lines(["open " + quote_url(rest)])
      }
    }
  }
  if low.has_prefix("open ") {
    let rest = clean(t.substring(start=5))
    if looks_like_url(rest) {
      return Lines(["open " + quote_url(rest)])
    }
  }
  // Keyboard shortcuts / keys.
  let key_map : Array[(Array[String], String)] = [
    (["按回车", "回车", "回车键", "press enter", "press return"], "press return"),
    (["按退格", "退格", "press backspace"], "press backspace"),
    (["按删除", "删除", "删除它", "press delete"], "press delete"),
    (["按tab", "切换焦点", "press tab"], "press tab"),
    (["按esc", "取消操作", "press escape"], "press escape"),
    (["全屏", "切换全屏", "press f11"], "press f11"),
    (["复制", "复制选中", "press copy", "copy"], "press ctrl+c"),
    (["粘贴", "press paste", "paste"], "press ctrl+v"),
    (["撤销", "undo"], "press ctrl+z"),
    (["保存", "save"], "press ctrl+s"),
    (["新标签页", "新建标签页", "new tab"], "press ctrl+t"),
    (["关闭标签页", "关闭当前标签页", "close tab"], "press ctrl+w"),
    (["关闭窗口", "关闭当前窗口", "关掉这个窗口", "close window"], "press alt+f4"),
    (["切换窗口", "alt tab"], "press alt+tab"),
    (["显示桌面", "show desktop"], "press win+d"),
    (["开始菜单", "打开开始菜单"], "press win"),
  ]
  for entry in key_map {
    for phrase in entry.0 {
      if low == phrase || low.contains(phrase) && phrase.length() > 4 {
        return Lines([entry.1])
      }
    }
  }
  Planner
}

///|
async fn run_local_exec(
  agent : Agent,
  task : String,
  lines : Array[String]
) -> Unit {
  let cfg = make_cfg(agent)
  let exec = new_exec(agent, cfg, task)
  emit_state(agent, "working", "Working · " + shorten(lines[0], 56))
  let mut idx = 0
  for line in lines {
    if agent.cancel || agent.stopping || agent.paused {
      break
    }
    match
      @kb.parse_line(line, exec.frame.width, exec.frame.height, idx, false) {
      Some(Cmd(cmd)) => exec.run_cmd(agent, cmd)
      Some(Rej(r)) => {
        emit_action(agent, r.raw, "rejected", r.reason)
        exec.feedback.push("rejected '\{r.raw}': \{r.reason}")
        exec.last_error = r.reason
        break
      }
      None => {
        exec.last_error = "could not parse command: " + line
        emit_action(agent, line, "rejected", exec.last_error)
        break
      }
    }
    idx += 1
  }
  exec.release(agent)
  if agent.stopping || agent.paused {
    return
  }
  if agent.cancel {
    emit_state(agent, "idle", "Cancelled")
    return
  }
  if exec.killed {
    emit_state(agent, "idle", "Stopped by Esc x2")
    return
  }
  if !exec.last_error.is_empty() {
    emit_error(exec.last_error)
    emit_state(agent, "error", shorten(exec.last_error, 80))
    return
  }
  let summary = match exec.done_summary {
    Some(s) => s
    None => "done"
  }
  emit_state(agent, "done", shorten(summary, 80))
  emit_done(summary)
}

///|
async fn run_planner(
  agent : Agent,
  task : String
) -> String {
  let cfg = make_cfg(agent)
  emit_action(agent, "plan", "start", "provider=" + agent.provider_spec)
  let provider = match @kb.make_provider(cfg) {
    Ok(p) => p
    Err(e) => {
      emit_error(e)
      emit_state(agent, "error", shorten(e, 80))
      return "error"
    }
  }
  let space = @kb.coordinate_space(
    @kb.provider_space(provider),
    cfg.coordinate_space,
  )
  let live = agent.live
  let max_turns = if agent.live { 8 } else { 3 }
  let exec = new_exec(agent, cfg, task)
  let _ = exec.tasks.add(task)
  let mut turn = 0
  let mut status = "max_turns"
  let mut error_msg = ""
  let mut done = false
  let mut stream_retries = 0
  emit_state(
    agent,
    "thinking",
    "Thinking · " +
    @kb.provider_name(provider) +
    (if live { " · LIVE" } else { " · dry-run" }),
  )
  while turn < max_turns && !done {
    if agent.cancel || agent.stopping || agent.paused {
      break
    }
    if now_s() > 0.0 && turn >= max_turns {
      break
    }
    turn += 1
    let mut frame = @kb.Frame::new(
      agent.viewport_w,
      agent.viewport_h,
      now_s(),
      turn.to_double().to_int(),
    )
    if cfg.capture {
      match
        @kb.capture_screen_frame(
          now_s(),
          turn.to_double().to_int(),
          cfg.max_edge,
          cfg.jpeg_quality,
        ) {
        Ok(f) => frame = f
        Err(e) => {
          error_msg = e
          status = "error"
          break
        }
      }
    }
    exec.frame = frame
    let context = @kb.build_context(
      task,
      frame,
      turn,
      max_turns,
      exec.held.describe(),
      exec.confirmed,
      exec.feedback,
      exec.tasks.summary(),
      exec.tasks.active_notes(),
      !live,
      space,
    )
    let messages = [
      @kb.system_message(@kb.system_prompt(space, agent.platform, cfg.language)),
      @kb.user_message(context),
    ]
    let parser = match @kb.LineParser::new(frame.width, frame.height, space) {
      Some(p) => p
      None => {
        error_msg = "cannot create parser for coordinate space " + space
        status = "error"
        break
      }
    }
    let sg = @kb.StreamGuard::new()
    let pt = @kb.ProviderTiming::new()
    let done_queued = Ref(false)
    let rejected = Ref(false)
    let had_cmd = Ref(false)
    if !agent.cancel && !agent.stopping && !agent.paused {
      emit_state(
        agent,
        "thinking",
        "Thinking · turn " +
        turn.to_string() +
        " · " +
        @kb.provider_name(provider),
      )
    }
    let on_chunk : async (String) -> Unit = raw_chunk => {
      if agent.cancel || agent.stopping || agent.paused {
        return
      }
      let chunk = sg.feed_plain(raw_chunk)
      if chunk.is_empty() {
        return
      }
      let parsed = parser.feed(chunk)
      for p in parsed {
        if agent.cancel || agent.stopping || agent.paused {
          break
        }
        if done_queued.val || rejected.val {
          continue
        }
        match p {
          Cmd(cmd) => {
            had_cmd.val = true
            exec.run_cmd(agent, cmd)
            if @kb.command_verb(cmd) == "done" {
              done_queued.val = true
            }
          }
          Rej(r) => {
            exec.feedback.push("rejected '\{r.raw}': \{r.reason}")
            emit_action(agent, r.raw, "rejected", r.reason)
            rejected.val = true
          }
        }
      }
    }
    let stream_ok = Ref(true)
    let stream_err = Ref("")
    let stream_finished = Ref(false)
    @async.with_task_group(sgroup => {
      let stream_task = sgroup.spawn(() => {
        match
          @kb.provider_stream(
            provider,
            messages,
            Some(frame),
            cfg.max_tokens,
            pt,
            on_chunk,
          ) {
          Ok(_) => ()
          Err(err) => {
            stream_ok.val = false
            stream_err.val = @kb.provider_error_message(err)
          }
        }
        stream_finished.val = true
      })
      let mut polled = false
      while !polled {
        if agent.cancel || agent.stopping || agent.paused || agent.shutdown {
          stream_task.cancel()
          polled = true
        } else {
          let w = try {
            stream_task.try_wait()
          } catch {
            _ => Some(())
          }
          match w {
            Some(_) => polled = true
            None => @async.sleep(15)
          }
        }
      }
    })
    if !stream_finished.val {
      // Stream was cancelled before it finished.
      if agent.cancel || agent.stopping || agent.paused || agent.shutdown {
        break
      }
      stream_ok.val = false
      stream_err.val = "model stream ended unexpectedly"
    }
    if !stream_ok.val {
      error_msg = stream_err.val
      status = "error"
    }
    if agent.cancel || agent.stopping || agent.paused {
      break
    }
    if status == "error" {
      let low_err = error_msg.to_lower()
      let transient = low_err.contains("http 429") ||
        low_err.contains("http 500") ||
        low_err.contains("http 502") ||
        low_err.contains("http 503") ||
        low_err.contains("http 504") ||
        low_err.contains("timed out") ||
        low_err.contains("timeout") ||
        low_err.contains("connection") ||
        low_err.contains("readerclosed") ||
        low_err.contains("stream failed")
      if transient && stream_retries < 2 && !had_cmd.val {
        stream_retries += 1
        let wait_s = stream_retries
        emit_action(
          agent,
          "retry",
          "start",
          "自动重试 " +
          stream_retries.to_string() +
          "/2：" +
          shorten(error_msg, 100),
        )
        emit_state(
          agent,
          "thinking",
          "模型调用失败，" +
          wait_s.to_string() +
          "s 后自动重试（" +
          stream_retries.to_string() +
          "/2）…",
        )
        @async.sleep(wait_s * 1000)
        error_msg = ""
        status = "max_turns"
        turn -= 1
        continue
      }
      break
    }
    if !rejected.val {
      let tail = parser.flush()
      for p in tail {
        if agent.cancel || agent.stopping || agent.paused {
          break
        }
        if done_queued.val {
          continue
        }
        match p {
          Cmd(cmd) => {
            had_cmd.val = true
            exec.run_cmd(agent, cmd)
            if @kb.command_verb(cmd) == "done" {
              done_queued.val = true
            }
          }
          Rej(r) => {
            exec.feedback.push("rejected '\{r.raw}': \{r.reason}")
            emit_action(agent, r.raw, "rejected", r.reason)
            rejected.val = true
          }
        }
      }
    }
    match exec.done_summary {
      Some(_) => {
        done = true
        status = "done"
        break
      }
      None => ()
    }
    if !had_cmd.val && !rejected.val {
      exec.feedback.push("Your last reply had no valid command lines. Reply with commands only.")
    }
  }
  exec.release(agent)
  if exec.killed {
    status = "stopped"
  }
  if agent.stopping {
    status = "stopped"
  } else if agent.paused {
    status = "paused"
  } else if agent.cancel && agent.steers.length() > 0 {
    status = "steered"
  } else if agent.cancel {
    status = "cancelled"
  }
  if status == "done" {
    let summary = match exec.done_summary {
      Some(s) => s
      None => "done"
    }
    if exec.said.length() > 0 {
      emit_say(exec.said[exec.said.length() - 1])
    }
    emit_state(agent, "done", shorten(summary, 80))
    emit_done(summary)
  } else if status == "error" || status == "max_turns" {
    let msg = if error_msg.is_empty() { "任务未完成（达到最大步数）" } else { error_msg }
    emit_error(msg)
    emit_state(agent, "error", shorten(msg, 80))
  } else if status == "cancelled" {
    emit_state(agent, "idle", "Cancelled")
  } else if status == "stopped" {
    emit_state(agent, "idle", "Stopped")
  } else if status == "paused" {
    if agent.state != "paused" {
      emit_state(agent, "paused", "Paused")
    }
  }
  status
}

///|
async fn run_task_loop(agent : Agent, initial_task : String) -> Unit {
  let mut task = initial_task
  while true {
    agent.cancel = false
    agent.steers.clear()
    agent.current_task = task
    if !agent.stopping && !agent.paused {
      match quick_plan(agent, task) {
        Greeting => {
          emit_state(agent, "thinking", "Thinking…")
          let reply = "你好，我是 kb。试试说“向下滚动”、问我“现在在哪个屏幕”，或直接打字下指令。"
          emit_say(reply)
          emit_state(agent, "done", reply)
          emit_done(reply)
        }
        ScreenQuestion => {
          emit_state(agent, "thinking", "正在读取当前屏幕和前台窗口…")
          let info = @utf8.decode_lossy(screen_info_ffi()[:])
          let reply = build_screen_reply(info)
          emit_say(reply)
          emit_state(agent, "done", reply)
          emit_done(reply)
        }
        QuickError(e) => {
          emit_error(e)
          emit_state(agent, "error", shorten(e, 80))
        }
        Lines(lines) => run_local_exec(agent, task, lines)
        Planner => {
          let _ = run_planner(agent, task)
        }
      }
    }
    if agent.stopping || agent.paused || agent.shutdown {
      break
    }
    if agent.steers.length() > 0 {
      task = agent.steers[agent.steers.length() - 1]
      agent.steers.clear()
      agent.last_task = task
      emit_state(agent, "thinking", "Steering · " + shorten(task, 60))
      continue
    }
    break
  }
  agent.busy = false
  if agent.stopping {
    agent.stopping = false
    agent.state = "idle"
    emit_state(agent, "idle", "Stopped")
  }
}

///|
async fn spawn_task(
  agent : Agent,
  root : @async.TaskGroup[Unit],
  task : String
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
async fn resume_agent(
  agent : Agent,
  root : @async.TaskGroup[Unit]
) -> Unit {
  if agent.paused || agent.state == "paused" {
    agent.paused = false
    let t = agent.paused_task
    agent.paused_task = None
    match t {
      Some(task) => {
        if !agent.busy && !clean(task).is_empty() {
          spawn_task(agent, root, task)
        } else if !agent.busy {
          emit_state(agent, "idle", "Ready")
        }
      }
      None =>
        if !agent.busy {
          emit_state(agent, "idle", "Ready")
        }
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
  raw : String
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
  if low == "继续" ||
    low == "恢复" ||
    low == "resume" ||
    low == "continue" {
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

///|
async fn process_line(
  agent : Agent,
  root : @async.TaskGroup[Unit],
  line : String
) -> Unit {
  let trimmed = clean(line)
  if trimmed.is_empty() {
    return
  }
  log_line_ffi(0, @ffi.to_cstr(trimmed))
  let j = @json.parse(trimmed[:]) catch {
    _ => {
      emit_error("invalid JSON line")
      return
    }
  }
  let typ = match json_str(j, "type") {
    Some(t) => t
    None => ""
  }
  match typ {
    "ping" =>
      emit(
        obj([
          ("type", Json::string("pong")),
          ("live", Json::boolean(agent.live)),
          ("provider", Json::string(agent.provider_spec)),
          ("state", Json::string(agent.state)),
        ]),
      )
    "config" => {
      let mut ok = true
      let mut err = ""
      match json_str(j, "provider") {
        Some(p) =>
          match @kb.validate_provider_spec(p) {
            Ok((vendor, model)) => {
              agent.provider_spec = @kb.provider_display(vendor, model)
            }
            Err(e) => {
              ok = false
              err = e
            }
          }
        None => ()
      }
      match json_str(j, "platform") {
        Some(p) => agent.platform = p.to_lower()
        None => ()
      }
      match json_bool(j, "live") {
        Some(v) => {
          agent.live = v
        }
        None => ()
      }
      match json_bool(j, "confirmations") {
        Some(v) => agent.confirmations = v
        None => ()
      }
      emit(
        obj([
          ("type", Json::string("config")),
          ("ok", Json::boolean(ok)),
          ("error", Json::string(err)),
          ("provider", Json::string(agent.provider_spec)),
          ("live", Json::boolean(agent.live)),
          ("platform", Json::string(agent.platform)),
          ("confirmations", Json::boolean(agent.confirmations)),
        ]),
      )
    }
    "listen.start" => {
      agent.listening = true
      if !agent.busy {
        emit_state(agent, "listening", "正在聆听…")
      }
    }
    "listen.stop" => {
      agent.listening = false
      if !agent.busy && (agent.state == "listening" || agent.state == "idle") {
        emit_state(agent, "idle", "麦克风已关闭")
      }
    }
    "partial" => {
      let text = match json_str(j, "text") {
        Some(t) => t
        None => ""
      }
      emit_transcript(text, false)
    }
    "text" | "submit" | "steer" => {
      let text = match json_str(j, "text") {
        Some(t) => t
        None => ""
      }
      handle_text(agent, root, text)
    }
    "interrupt" => {
      if agent.busy {
        pause_agent(agent)
      } else {
        emit_state(agent, "listening", "正在聆听…")
      }
    }
    "pause" => pause_agent(agent)
    "resume" => resume_agent(agent, root)
    "stop" | "cancel" => stop_agent(agent)
    "confirm" => {
      let approve = match json_bool(j, "approve") {
        Some(v) => v
        None => false
      }
      let id = match json_str(j, "id") {
        Some(v) => v
        None => ""
      }
      if agent.confirm_active && (id.is_empty() || id == agent.confirm_id) {
        agent.confirm_answer = if approve { 1 } else { -1 }
        if !approve {
          agent.cancel = true
        }
      }
    }
    "shutdown" => {
      agent.shutdown = true
      stop_agent(agent)
      emit(obj([("type", Json::string("bye"))]))
    }
    _ => emit_error("unknown message type: " + typ)
  }
}

///|
async fn emit_ready(agent : Agent) -> Unit {
  emit(
    obj([
      ("type", Json::string("ready")),
      ("version", Json::string(@kb.version())),
      ("provider", Json::string(agent.provider_spec)),
      ("platform", Json::string(agent.platform)),
      ("live", Json::boolean(agent.live)),
      ("protocol", Json::number(1.0)),
      ("log_path", Json::string(log_path_text())),
    ]),
  )
}

///|
async fn main {
  let agent = new_agent()
  emit_ready(agent)
  @async.with_task_group(root => {
    while !agent.shutdown {
      let line = @stdio.stdin.read_until("\n") catch {
        _ => None
      }
      match line {
        Some(l) => process_line(agent, root, l)
        None => break
      }
    }
    agent.cancel = true
    agent.stopping = true
    agent.paused = false
    agent.confirm_answer = -1
  })
}
