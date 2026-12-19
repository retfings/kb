///|
/// OpenAI GPT-Live (`gpt-live-1.2`) WebSocket adapter.
///
/// GPT-Live uses a different event protocol from OpenAI Realtime:
/// - connect to `wss://api.openai.com/v1/live/sessions` with no query params
/// - send `session.start` with model/instructions/input history/audio config
/// - after `session.started`, append an opening instruction, stream silence
///   frames with `session.input_audio.append`, then `session.commentary.append`
/// - collect `session.output_transcript.delta` events as the model reply
///
/// For the kb planner (text + optional screenshot) the planner context is sent
/// as text input history; WebSocket GPT-Live accepts audio/text and does not
/// accept image input (images are WebRTC-only). The turn ends after the
/// output transcript stays idle for `KB_OPENAI_LIVE_IDLE_MS` (default 800 ms)
/// or after `KB_OPENAI_LIVE_MAX_MS` (default 20 s).

///|
fn rt_openai_live_voice() -> String {
  env_first_nonempty(["KB_OPENAI_LIVE_VOICE"], "marin")
}

///|
async fn rt_openai_live_turn(
  conn : @websocket.Conn,
  p : RealtimeProvider,
  sys : String,
  user : String,
  frame : Frame?,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  let _ = frame
  let instructions = if trim_str(sys).is_empty() {
    "You are the kb computer-use planner. Reply with kb command lines only."
  } else {
    sys
  }
  let input : Array[Json] = [
    Json::object({
      "type": Json::string("message"),
      "role": Json::string("user"),
      "content": Json::array([
        Json::object({
          "type": Json::string("input_text"),
          "text": Json::string(user),
        }),
      ]),
    }),
  ]
  let session : Map[String, Json] = {
    "model": Json::string(p.model),
    "instructions": Json::string(instructions),
    "input": Json::array(input),
    "audio": Json::object({
      "format": Json::object({
        "type": Json::string("audio/pcm"),
        "rate": Json::number(24000.0),
      }),
      "output": Json::object({ "voice": Json::string(rt_openai_live_voice()) }),
    }),
    "delegation": Json::object({ "type": Json::string("client") }),
  }
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("session.start"),
        "event_id": Json::string("kb_start"),
        "session": Json::object(session),
      }),
      "session.start",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut started = false
  while !started {
    let ev = match rt_recv_json(conn, 15000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("GPT-Live error: " + m))
      None => ()
    }
    if rt_str(ev, "type") == Some("session.started") {
      started = true
    }
  }
  // Ask GPT-Live to answer the planner prompt right away (text-prompt flow),
  // then send commentary to begin the spoken response.
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("session.instructions.append"),
        "event_id": Json::string("kb_open"),
        "delegation_id": Json::null(),
        "content": Json::string(
          "Immediately answer the user's last message with the kb command lines, without waiting for the caller to speak, then pause and listen.",
        ),
      }),
      "session.instructions.append",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  // 20 ms of silent PCM16 mono at 24 kHz = 960 zero bytes.
  let silence = rt_zero_bytes_b64(960)
  let idle_ms = env_int(["KB_OPENAI_LIVE_IDLE_MS"], 800)
  let max_ms = env_int(["KB_OPENAI_LIVE_MAX_MS"], 20000)
  let started_at = now_s()
  let mut last_text_at = 0.0
  let mut got_text = false
  let mut commentary_sent = false
  let mut done = false
  while !done {
    match
      rt_send(
        conn,
        Json::object({
          "type": Json::string("session.input_audio.append"),
          "audio": Json::string(silence),
        }),
        "input_audio",
      ) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    match rt_recv_json_opt(conn, 20) {
      Err(e) => return Err(e)
      Ok(None) => ()
      Ok(Some(ev)) => {
        match rt_error_message(ev) {
          Some(m) => return Err(rt_err("GPT-Live error: " + m))
          None => ()
        }
        let typ = match rt_str(ev, "type") {
          Some(t) => t
          None => ""
        }
        if typ == "session.instructions.appended" {
          let client_event_id = rt_str(ev, "client_event_id")
          if client_event_id == Some("kb_open") && !commentary_sent {
            commentary_sent = true
            match
              rt_send(
                conn,
                Json::object({
                  "type": Json::string("session.commentary.append"),
                  "event_id": Json::string("kb_go"),
                  "delegation_id": Json::null(),
                  "content": Json::string(
                    "Begin now, following the instructions provided.",
                  ),
                }),
                "session.commentary.append",
              ) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
          }
        } else if typ == "session.output_transcript.delta" {
          match rt_str(ev, "delta") {
            Some(d) =>
              if !d.is_empty() {
                rt_emit(timing, on_chunk, d)
                last_text_at = now_s()
                got_text = true
              }
            None => ()
          }
        } else if typ == "session.closed" {
          done = true
        }
      }
    }
    // Pace the audio stream and poll between frames.
    @async.sleep(20)
    let now = now_s()
    if got_text && now - last_text_at >= idle_ms.to_double() / 1000.0 {
      done = true
    }
    if now - started_at >= max_ms.to_double() / 1000.0 {
      done = true
    }
  }
  let _ = rt_send(
    conn,
    Json::object({ "type": Json::string("session.close") }),
    "session.close",
  )
  let _ = rt_recv_json_opt(conn, 300)
  Ok(())
}
