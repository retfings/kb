///|
struct TurnFlags {
  mut done_queued : Bool
  mut rejected : Bool
  mut had_cmd : Bool
}

///|
/// Run or reject parsed planner lines until done/rejected/cancelled.
async fn dispatch_parsed(
  agent : Agent,
  exec : Exec,
  parsed : Array[@kb.Parsed],
  flags : TurnFlags,
) -> Unit {
  for p in parsed {
    if agent.cancel || agent.stopping || agent.paused {
      break
    }
    if flags.done_queued || flags.rejected {
      continue
    }
    match p {
      Cmd(cmd) => {
        flags.had_cmd = true
        exec.run_cmd(agent, cmd)
        if @kb.command_verb(cmd) == "done" {
          flags.done_queued = true
        }
      }
      Rej(r) => {
        exec.feedback.push("rejected '\{r.raw}': \{r.reason}")
        emit_action(agent, r.raw, "rejected", r.reason)
        flags.rejected = true
      }
    }
  }
}

///|
async fn run_local_exec(
  agent : Agent,
  task : String,
  lines : Array[String],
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
async fn run_planner(agent : Agent, task : String) -> String {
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
    if @kb.now_s() > 0.0 && turn >= max_turns {
      break
    }
    turn += 1
    let base = @kb.Frame::new(agent.viewport_w, agent.viewport_h, 0.0, 0)
    let frame = match @kb.make_turn_frame(cfg, base, turn, @kb.now_s()) {
      Ok(f) => f
      Err(e) => {
        error_msg = e
        status = "error"
        break
      }
    }
    exec.frame = frame
    let (_, messages) = @kb.make_turn_messages(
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
      agent.platform,
      cfg.language,
    )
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
    let flags : TurnFlags = {
      done_queued: false,
      rejected: false,
      had_cmd: false,
    }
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
      dispatch_parsed(agent, exec, parser.feed(chunk), flags)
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
          let w = stream_task.try_wait() catch { _ => Some(()) }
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
      if @kb.is_transient_error(error_msg) &&
        stream_retries < 2 &&
        !flags.had_cmd {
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
    if !flags.rejected {
      dispatch_parsed(agent, exec, parser.flush(), flags)
    }
    match exec.done_summary {
      Some(_) => {
        done = true
        status = "done"
        break
      }
      None => ()
    }
    if !flags.had_cmd && !flags.rejected {
      exec.feedback.push(
        "Your last reply had no valid command lines. Reply with commands only.",
      )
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
    let msg = if error_msg.is_empty() {
      "任务未完成（达到最大步数）"
    } else {
      error_msg
    }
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
          emit_state(
            agent, "thinking", "正在读取当前屏幕和前台窗口…",
          )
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
