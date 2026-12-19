///|
async fn process_line(
  agent : Agent,
  root : @async.TaskGroup[Unit],
  line : String,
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
            Ok((vendor, model)) =>
              agent.provider_spec = @kb.provider_display(vendor, model)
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
        Some(v) => agent.live = v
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
    "interrupt" =>
      if agent.busy {
        pause_agent(agent)
      } else {
        emit_state(agent, "listening", "正在聆听…")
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
async fn main {
  let agent = new_agent()
  emit_ready(agent)
  @async.with_task_group(root => {
    while !agent.shutdown {
      let line = @stdio.stdin.read_until("\n") catch { _ => None }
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
