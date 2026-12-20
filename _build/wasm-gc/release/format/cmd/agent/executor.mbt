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
  }
}

///|
async fn Exec::run_cmd(self : Exec, agent : Agent, cmd : @kb.Command) -> Unit {
  if agent.cancel || agent.stopping || agent.paused {
    return
  }
  let line = @kb.command_raw(cmd)
  let verb = @kb.command_verb(cmd)
  let text = @kb.command_text(cmd)
  let base_v = self.gate.assess(
    cmd,
    self.task,
    @kb.join_recent_semicolon(self.confirmed, 4),
  )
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
        LiveOk => detail = "live: " + evs.length().to_string() + " event(s)"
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
async fn Exec::release(self : Exec, _agent : Agent) -> Unit {
  let released = @kb.release_all(self.held)
  if released.length() > 0 && self.live {
    let _ = @kb.post_live_events(released, self.frame, false)
  }
}
