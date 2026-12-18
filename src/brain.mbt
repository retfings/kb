///|
/// Task list kept in memory for the run (ported from freefall/tasks).
pub struct TaskItem {
  id : Int32
  text : String
  mut status : String
  notes : Array[String]
}

///|
pub struct TaskStore {
  items : Array[TaskItem]
  mut next_id : Int32
  mut active_id : Int32?
}

///|
pub fn TaskStore::new() -> TaskStore {
  { items: [], next_id: 0, active_id: None, }
}

///|
pub fn TaskStore::add(self : TaskStore, text : String) -> TaskItem {
  self.next_id += 1
  let item : TaskItem = { id: self.next_id, text, status: "active", notes: [], }
  // Previous active task becomes open; done tasks stay done.
  for it in self.items {
    if it.status == "active" {
      it.status = "open"
    }
  }
  self.items.push(item)
  self.active_id = Some(item.id)
  item
}

///|
pub fn TaskStore::activate(self : TaskStore, id : Int32) -> Bool {
  let mut found = false
  for it in self.items {
    if it.id == id {
      if it.status == "done" {
        it.status = "active"
      } else {
        it.status = "active"
      }
      found = true
    } else if it.status == "active" {
      it.status = "open"
    }
  }
  if found {
    self.active_id = Some(id)
  }
  found
}

///|
pub fn TaskStore::done(self : TaskStore, id : Int32) -> Bool {
  let mut found = false
  for it in self.items {
    if it.id == id {
      it.status = "done"
      found = true
    }
  }
  if found {
    match self.active_id {
      Some(a) => if a == id { self.active_id = None }
      None => ()
    }
  }
  found
}

///|
pub fn TaskStore::note_active(self : TaskStore, text : String) -> Unit {
  match self.active_id {
    Some(id) =>
      for it in self.items {
        if it.id == id {
          it.notes.push(text)
        }
      }
    None => ()
  }
}

///|
pub fn TaskStore::active_notes(self : TaskStore) -> Array[String] {
  let out : Array[String] = []
  match self.active_id {
    Some(id) =>
      for it in self.items {
        if it.id == id && it.status != "done" {
          for n in it.notes {
            out.push(n)
          }
        }
      }
    None => ()
  }
  out
}

///|
pub fn TaskStore::summary(self : TaskStore) -> String {
  if self.items.is_empty() {
    return "none"
  }
  let sb = StringBuilder()
  let mut first = true
  for it in self.items {
    if !first {
      sb.write_char('\n')
    }
    first = false
    let active = match self.active_id {
      Some(a) => a == it.id
      None => false
    }
    sb.write_string(
      "- #\{it.id} [" +
      it.status +
      (if active { ", active" } else { "" }) +
      "] " +
      it.text,
    )
  }
  sb.to_string()
}

///|
pub fn TaskStore::apply(self : TaskStore, cmd : Command) -> String {
  match cmd.op {
    "add" => {
      let it = self.add(cmd.text)
      "added task #\{it.id}"
    }
    "activate" =>
      if self.activate(cmd.id) {
        "activated task #\{cmd.id}"
      } else {
        "no task #\{cmd.id}"
      }
    "done" =>
      if self.done(cmd.id) {
        "task #\{cmd.id} done"
      } else {
        "no task #\{cmd.id}"
      }
    other => "unknown task op \{other}"
  }
}

///|
pub(all) struct RunResult {
  mut status : String
  mut summary : String
  mut error : String
  mut turns : Int32
  mut commands : Int32
  mut timings : Array[ActionTiming]
}

///|
fn join_recent_semicolon(items : Array[String], n : Int32) -> String {
  let start = if items.length() > n { items.length() - n } else { 0 }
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
fn make_frame_for_turn(base : Frame, t : Double, seq : Int32) -> Frame {
  let f = Frame::new(base.width, base.height, t, seq)
  f.image_b64 = base.image_b64
  f.mime = base.mime
  f
}

///|
fn verdict_with(action : String, reason : String, old : Verdict) -> Verdict {
  let v = Verdict::new(action, reason)
  v.risk = old.risk
  v.risk_ms = old.risk_ms
  v.backend = old.backend
  v
}

///|
/// Run one task through the planner / safety gate / executor loop.
pub async fn run_task(
  cfg : Config,
  provider : Provider,
  task : String,
  base_frame : Frame,
  tele : Telemetry,
  clock : SessionClock,
) -> RunResult {
  let live = cfg.live && !cfg.dry_run
  let confirmations = cfg.confirmations && !cfg.no_confirm
  let gate = SafetyGate::new(
    live,
    confirmations,
    cfg.platform,
    cfg.risk_threshold,
    cfg.risk_check,
  )
  let held = HeldState::new()
  let tasks = TaskStore::new()
  let _ = tasks.add(task)
  let space = coordinate_space(provider_space(provider), cfg.coordinate_space)
  let max_turns = if cfg.max_turns > 0 {
    cfg.max_turns
  } else if live {
    10
  } else {
    6
  }
  let feedback : Array[String] = []
  let confirmed : Array[String] = []
  let said : Array[String] = []
  let timings : Array[ActionTiming] = []
  let result : RunResult = {
    status: "max_turns",
    summary: "",
    error: "",
    turns: 0,
    commands: 0,
    timings: [],
  }
  let start = clock.now()
  let mut turn = 0
  let mut blip_retried = false
  let mut done_summary : String? = None
  let mut kill_switch = false
  while turn < max_turns {
    if clock.now() - start > cfg.max_seconds {
      result.status = "timeout"
      break
    }
    turn += 1
    let mut turn_frame = make_frame_for_turn(base_frame, clock.now(), turn)
    if cfg.capture {
      match
        capture_screen_frame(clock.now(), turn, cfg.max_edge, cfg.jpeg_quality) {
        Ok(f) => turn_frame = f
        Err(e) => {
          result.status = "error"
          result.error = e
          break
        }
      }
      println(
        "capture: frame #" +
        turn_frame.seq.to_string() +
        " " +
        turn_frame.width.to_string() +
        "x" +
        turn_frame.height.to_string() +
        " (screenshot -> JPEG)",
      )
    }
    let context = build_context(
      task,
      turn_frame,
      turn,
      max_turns,
      held.describe(),
      confirmed,
      feedback,
      tasks.summary(),
      tasks.active_notes(),
      !live,
      space,
    )
    // Feedback produced before this turn is consumed by the prompt.
    feedback.clear()
    let messages : Array[Message] = [
      {
        role: "system",
        content: system_prompt(space, cfg.platform, cfg.language),
      },
      { role: "user", content: context, },
    ]
    let parser = match
      LineParser::new(turn_frame.width, turn_frame.height, space) {
      Some(p) => p
      None => {
        result.status = "error"
        result.error = "cannot create parser for coordinate space \{space}"
        break
      }
    }
    let sg = StreamGuard::new()
    let pt = ProviderTiming::new()
    let request_t = clock.now()
    let frame_t = turn_frame.t
    let mut n_cmds = 0
    let mut done_queued = false
    let mut rejected = false
    let skipped : Array[String] = []
    let turn_verbs : Array[String] = []
    let mut line_start : Double? = None
    let mut cut = ""
    let mut trust_broken = false
    let handle_parsed : async (Array[Parsed], Double, Double?) -> Unit = (
      parsed,
      now,
      ls,
    ) => {
      let headers_t = match pt.headers_at {
        Some(h) => Some(clock.session_ms_to(h))
        None => None
      }
      for p in parsed {
        if kill_switch {
          let raw = p.raw()
          println("skipped after kill switch: " + raw)
          continue
        }
        if done_queued {
          let raw = p.raw()
          println("ignored after done: \{raw}")
          let m : Map[String, Json] = {
            "turn": Json::number(turn.to_double()),
            "raw": Json::string(raw),
          }
          tele.event("after_done", m)
          continue
        }
        if rejected {
          let raw = p.raw()
          println("skipped after a rejected line: \{raw}")
          skipped.push(raw)
          let m : Map[String, Json] = {
            "turn": Json::number(turn.to_double()),
            "raw": Json::string(raw),
          }
          tele.event("after_rejected", m)
          continue
        }
        match p {
          Rej(r) => {
            println("rejected: '\{r.raw}' (\{r.reason})")
            feedback.push("rejected '\{r.raw}': \{r.reason}")
            let m : Map[String, Json] = {
              "raw": Json::string(r.raw),
              "reason": Json::string(r.reason),
            }
            tele.event("rejected", m)
            rejected = true
          }
          Cmd(cmd) => {
            n_cmds += 1
            let t = ActionTiming::new(turn, n_cmds, cmd.raw)
            t.frame_t = Some(frame_t)
            t.request_t = Some(request_t)
            t.headers_t = headers_t
            let line_start_t = match ls {
              Some(v) => v
              None => now
            }
            t.line_start_t = Some(line_start_t)
            t.line_done_t = Some(now)
            println("cmd \{turn}.\{n_cmds}  \{cmd.raw}")
            let recent = join_recent_semicolon(confirmed, 4)
            let assess_v = gate.assess(cmd, task, recent)
            let mut verdict = gate.finalize_verdict(cmd, assess_v)
            if verdict.action == "confirm" && live {
              println(
                "\n[confirm] \{cmd.raw}  (\{verdict.reason}). Run it? [y/N] ",
              )
              let answer = try {
                match @stdio.stdin.read_until("\n") {
                  Some(a) => trim_str(a).to_lower()
                  None => ""
                }
              } catch {
                _ => ""
              }
              if answer == "y" || answer == "yes" {
                verdict = verdict_with(
                  "allow",
                  verdict.reason + " (confirmed by user)",
                  verdict,
                )
              } else {
                verdict = verdict_with(
                  "deny",
                  verdict.reason + " (not confirmed)",
                  verdict,
                )
              }
            }
            t.verdict = verdict.action
            t.risk = verdict.risk
            t.risk_backend = verdict.backend
            if verdict.action == "confirm" && !live {
              println("  gate: would ask user: " + verdict.reason)
            }
            turn_verbs.push(cmd.verb)
            if verdict.action == "deny" {
              t.dispatched_t = Some(clock.now())
              t.error = "denied: " + verdict.reason
              t.skipped = true
              confirmed.push(cmd.raw + " (denied: " + verdict.reason + ")")
              println("  DENIED \{cmd.raw}: \{verdict.reason}")
              let m : Map[String, Json] = {
                "line": Json::string(cmd.raw),
                "reason": Json::string(verdict.reason),
              }
              tele.event("denied", m)
              timings.push(t)
              gate.commit(cmd, verdict)
              continue
            }
            let mut res_error = ""
            let events : Array[OSEvent] = []
            match cmd.verb {
              "say" => {
                println("say: \"\{cmd.text}\"")
                said.push(cmd.text)
              }
              "done" =>
                done_summary = Some(
                  if trim_str(cmd.text).is_empty() {
                    "done"
                  } else {
                    cmd.text
                  },
                )
              "note" => tasks.note_active(cmd.text)
              "task" => {
                let msg = tasks.apply(cmd)
                println("  task \{cmd.op}: \{msg}")
              }
              "inspect" =>
                res_error = "inspect is not available in this build (no screenshot crop)"
              "copy" => res_error = "copy needs the Freefall app client"
              "point_at" => println("  point: \{cmd.label}")
              "open" =>
                if live {
                  res_error = "open needs the Freefall app client"
                }
              other =>
                if is_input_verb(other) {
                  let evs = plan_events(cmd, held)
                  if live {
                    match post_live_events(evs, turn_frame, true) {
                      LiveOk =>
                        for ev in evs {
                          events.push(ev)
                        }
                      LiveKilled => {
                        kill_switch = true
                        println("KILL SWITCH: Esc x2, stopping")
                      }
                      LiveError(e) => res_error = e
                    }
                  } else {
                    for ev in evs {
                      events.push(ev)
                    }
                  }
                }
            }
            if res_error.is_empty() && !events.is_empty() && !cfg.quiet {
              let mut first = true
              for ev in events {
                if first {
                  first = false
                }
                println("  -> " + ev.describe())
              }
            }
            t.dispatched_t = Some(clock.now())
            let mut status = if !res_error.is_empty() {
              "error: " + res_error
            } else if !live && !events.is_empty() {
              "ok, simulated"
            } else if kill_switch {
              "stopped"
            } else {
              "ok"
            }
            if verdict.action == "confirm" {
              status += if !live { ", would ask user" } else { "" }
            }
            confirmed.push(cmd.raw + " (" + status + ")")
            gate.commit(cmd, verdict)
            if !res_error.is_empty() {
              t.error = res_error
              feedback.push(cmd.raw + " failed: " + res_error)
              println("  ERROR \{cmd.raw}: \{res_error}")
            }
            if cmd.verb == "done" {
              done_queued = true
            }
            timings.push(t)
          }
        }
      }
    }
    let on_chunk : async (String) -> Unit = raw_chunk => {
      let now = clock.now()
      if trust_broken || kill_switch {
        return
      }
      let chunk = sg.feed_plain(raw_chunk)
      match sg.diverged_reason() {
        Some(why) => {
          println("reply not trusted: \{why}; stopping this turn")
          let m : Map[String, Json] = {
            "turn": Json::number(turn.to_double()),
            "why": Json::string(why),
          }
          tele.event("stream_diverged", m)
          feedback.push(
            "Your reply started over with different lines after some had already run. Look at the new screenshot and plan from there.",
          )
          trust_broken = true
          return
        }
        None => ()
      }
      if chunk.is_empty() {
        return
      }
      if line_start is None && !trim_str(chunk).is_empty() {
        line_start = Some(now)
      }
      if chunk.contains("\n") {
        let parsed = parser.feed(chunk)
        let ls = line_start
        handle_parsed(parsed, now, ls)
        line_start = if trim_str(parser.buffer).is_empty() {
          None
        } else {
          Some(now)
        }
      } else {
        let _ = parser.feed(chunk)
      }
    }
    println(
      "turn " +
      turn.to_string() +
      ": frame #" +
      turn_frame.seq.to_string() +
      " " +
      turn_frame.width.to_string() +
      "x" +
      turn_frame.height.to_string() +
      " -> " +
      provider_name(provider),
    )
    let turn_fields : Map[String, Json] = {
      "turn": Json::number(turn.to_double()),
      "frame_seq": Json::number(turn_frame.seq.to_double()),
      "frame_t": Json::number(frame_t),
      "request_t": Json::number(request_t),
      "context": Json::string(context),
    }
    tele.event("turn", turn_fields)
    let stream_res = provider_stream(
      provider,
      messages,
      Some(turn_frame),
      cfg.max_tokens,
      pt,
      on_chunk,
    )
    let mut turn_failed = false
    let mut failure_msg = ""
    match stream_res {
      Ok(_) => ()
      Err(err) => {
        turn_failed = true
        failure_msg = err.message
        println("provider error: \{failure_msg}")
        let m : Map[String, Json] = { "error": Json::string(failure_msg) }
        tele.event("provider_error", m)
      }
    }
    if turn_failed {
      // Retry once when nothing ran and the error looks transient.
      let err_info : ProviderErrorInfo = {
        message: failure_msg,
        status: if failure_msg.contains("HTTP 429") {
          Some(429)
        } else if failure_msg.contains("HTTP 500") {
          Some(500)
        } else if failure_msg.contains("HTTP 502") {
          Some(502)
        } else if failure_msg.contains("HTTP 503") {
          Some(503)
        } else if failure_msg.contains("HTTP 504") {
          Some(504)
        } else {
          None
        },
        retry_after: None,
      }
      let delay = if blip_retried || n_cmds > 0 {
        None
      } else {
        blip_delay(err_info)
      }
      match delay {
        Some(w) => {
          blip_retried = true
          println("model call failed; trying this turn once more in \{w} s")
          let m : Map[String, Json] = {
            "turn": Json::number(turn.to_double()),
            "error": Json::string(failure_msg),
            "wait_s": Json::number(w),
          }
          tele.event("turn_retry", m)
          @async.sleep((w * 1000.0).to_int())
          turn -= 1
          continue
        }
        None => {
          result.commands += n_cmds
          result.status = "error"
          result.error = failure_msg
          match next_step_hint(err_info) {
            Some(hint) => result.error = hint + " (\{failure_msg})"
            None => ()
          }
          result.turns = turn
          result.timings = timings
          break
        }
      }
    }
    blip_retried = false
    // Flush the last line if the reply ended without a newline.
    if pt.truncated && !trim_str(parser.buffer).is_empty() {
      cut = trim_str(parser.buffer)
      parser.buffer = ""
      println(
        "reply cut at the token limit: '\{cut.substring(start=0, end=if cut.length() > 80 { 80 } else { cut.length() })}' did not run",
      )
      let m : Map[String, String] = { "raw": cut }
      let jm : Map[String, Json] = { "raw": Json::string(cut) }
      let _ = m
      tele.event("reply_cut", jm)
      feedback.push(
        "Your reply was cut off at the token limit, so its last line did not run. Resend that command, and keep replies shorter.",
      )
    } else if !trust_broken {
      let tail = parser.flush()
      if tail.length() > 0 {
        handle_parsed(tail, clock.now(), line_start)
      }
    }
    if sg.missing() > 0 {
      println(
        "reply incomplete: \{sg.missing()} chunk(s) arrived after a gap that never filled",
      )
      let m : Map[String, Json] = {
        "turn": Json::number(turn.to_double()),
        "waiting": Json::number(sg.missing().to_double()),
      }
      tele.event("stream_gap", m)
      feedback.push(
        "Part of your reply was lost in transit; the lines after it did not run.",
      )
    }
    result.commands += n_cmds
    let ttft_ms : Double? = match pt.first_token_at {
      Some(t) => Some((t - pt.request_start) * 1000.0)
      None => None
    }
    let turn_done_fields : Map[String, Json] = {
      "turn": Json::number(turn.to_double()),
      "commands": Json::number(n_cmds.to_double()),
      "text": Json::string(sg.text),
      "ttft_ms": opt_num(ttft_ms),
      "input_tokens": opt_int(pt.input_tokens),
      "output_tokens": opt_int(pt.output_tokens),
      "repeated_chunks": Json::number(sg.repeats.to_double()),
      "reordered_chunks": Json::number(sg.reordered.to_double()),
      "restarts": Json::number(sg.restarts.to_double()),
    }
    tele.event("turn_done", turn_done_fields)
    if !skipped.is_empty() {
      feedback.push(
        "The \{skipped.length()} line(s) after the rejected line did not run. Look at the new screenshot and plan from there.",
      )
    }
    if n_cmds == 0 && cut.is_empty() && skipped.is_empty() && !trust_broken {
      feedback.push(
        "Your last reply had no valid command lines. Reply with commands only.",
      )
      if parser.prose.length() > 0 {
        let last = parser.prose[parser.prose.length() - 1]
        let shown = if last.length() > 160 {
          last.substring(start=0, end=160)
        } else {
          last
        }
        println("model prose (ignored): '\{shown}'")
      }
    }
    if kill_switch {
      result.status = "stopped"
      result.summary = "stopped by kill switch"
      result.turns = turn
      let m : Map[String, Json] = {
        "turn": Json::number(turn.to_double()),
        "reason": Json::string("Esc x2"),
      }
      tele.event("killed", m)
      break
    }
    result.turns = turn
    let asked = started_as_asked(turn_verbs, done_summary)
    if asked {
      result.status = "asked"
      if said.length() > 0 {
        result.summary = said[said.length() - 1]
      }
      let m : Map[String, Json] = {
        "turn": Json::number(turn.to_double()),
        "said": Json::string(result.summary),
      }
      tele.event("asked", m)
      break
    }
    match done_summary {
      Some(summary) => {
        result.status = "done"
        result.summary = summary
        break
      }
      None => ()
    }
    // End of turn: reset per-turn done state for next turn.
    done_summary = None
  }
  result.turns = turn
  // Release any keys / mouse button still held.
  let released = release_all(held)
  if released.length() > 0 {
    if live {
      let _ = post_live_events(released, base_frame, false)
    }
    let sb = StringBuilder()
    let mut first = true
    for ev in released {
      if !first {
        sb.write_char(' ')
      }
      first = false
      sb.write_string(ev.describe())
    }
    println("released held input: \{sb.to_string()}")
  }
  result.timings = timings
  for t in timings {
    tele.event("timing", timing_event_fields(t))
  }
  let done_fields : Map[String, Json] = {
    "status": Json::string(result.status),
    "summary": Json::string(result.summary),
    "turns": Json::number(turn.to_double()),
    "commands": Json::number(result.commands.to_double()),
    "error": Json::string(result.error),
  }
  tele.event("run_done", done_fields)
  result
}

///|
fn timing_event_fields(t : ActionTiming) -> Map[String, Json] {
  let c = t.clocks()
  let fields : Map[String, Json] = Map::new()
  fields["turn"] = Json::number(t.turn.to_double())
  fields["index"] = Json::number(t.index.to_double())
  fields["command"] = Json::string(t.command)
  fields["frame_t"] = opt_num(t.frame_t)
  fields["request_t"] = opt_num(t.request_t)
  fields["headers_t"] = opt_num(t.headers_t)
  fields["line_start_t"] = opt_num(t.line_start_t)
  fields["line_done_t"] = opt_num(t.line_done_t)
  fields["dispatched_t"] = opt_num(t.dispatched_t)
  fields["app_response_t"] = opt_num(t.app_response_t)
  fields["feedback_t"] = opt_num(t.feedback_t)
  fields["verdict"] = Json::string(t.verdict)
  fields["risk"] = opt_num(t.risk)
  fields["risk_backend"] = Json::string(t.risk_backend)
  fields["error"] = Json::string(t.error)
  fields["skipped"] = Json::boolean(t.skipped)
  fields["clocks"] = Json::object({
    "observation": opt_num(c.observation),
    "transport": opt_num(c.transport),
    "inference": opt_num(c.inference),
    "dispatch": opt_num(c.dispatch),
    "app_response": opt_num(c.app_response),
    "feedback": opt_num(c.feedback),
    "line": opt_num(c.line),
    "total": opt_num(c.total),
  })
  fields
}

///|
fn opt_num(v : Double?) -> Json {
  match v {
    Some(x) => Json::number(x)
    None => Json::null()
  }
}

///|
fn opt_int(v : Int32?) -> Json {
  match v {
    Some(x) => Json::number(x.to_double())
    None => Json::null()
  }
}

///|
fn started_as_asked(verbs : Array[String], done_summary : String?) -> Bool {
  if done_summary is Some(_) {
    return false
  }
  let mut has_say = false
  for v in verbs {
    if v == "say" {
      has_say = true
    } else if v != "note" && v != "task" {
      return false
    }
  }
  has_say
}

///|
fn is_input_verb(verb : String) -> Bool {
  match verb {
    "move"
    | "click"
    | "double"
    | "drag"
    | "scroll"
    | "type"
    | "press"
    | "hold"
    | "release"
    | "wait" => true
    _ => false
  }
}
