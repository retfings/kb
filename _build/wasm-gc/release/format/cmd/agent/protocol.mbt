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
  @stdio.stdout.write(line + "\n") catch {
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
  detail : String,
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
  emit(obj([("type", Json::string("say")), ("text", Json::string(text))]))
}

///|
async fn emit_done(summary : String) -> Unit {
  emit(
    obj([("type", Json::string("done")), ("summary", Json::string(summary))]),
  )
}

///|
fn error_hint(message : String) -> String {
  let low = message.to_lower()
  if low.contains("no api key") ||
    low.contains("api key") ||
    low.contains("http 401") ||
    low.contains("http 403") {
    "请检查模型供应商对应的 API Key 环境变量（DEEPSEEK_API_KEY / DASHSCOPE_API_KEY / OPENAI_API_KEY / GEMINI_API_KEY 等），或把模型切换为 fake:demo。"
  } else if low.contains("timed out") || low.contains("timeout") {
    "模型或网络响应超时；已尝试自动重试。请检查网络/代理，或降低截图尺寸/换用更快的模型。"
  } else if low.contains("connection") ||
    low.contains("network") ||
    low.contains("stream failed") ||
    low.contains("readerclosed") {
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
