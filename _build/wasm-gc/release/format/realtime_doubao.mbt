///|
/// Volcengine Doubao Seed Realtime 1.0 adapter (JSON WebSocket events).
///
/// Endpoint: `wss://openspeech.bytedance.com/api/v3/realtime` with header
/// `X-Api-Key`. Protocol: one JSON event per text frame.
///
/// Seed Realtime is audio/video-native (there is no text-query event in the
/// official protocol). For kb's text-only planner loop this adapter:
/// 1. sends `session.create` with the wire model (`1.3.0.0`) and instructions
/// 2. uploads the screenshot with `input_image_buffer.append` (base64, <=2 FPS)
/// 3. injects the planner prompt as a user context item (`conversation.item.create`)
/// 4. sends a short silence audio segment + `input_audio_buffer.commit`
/// 5. streams `response.output_text.delta` until `response.done`
///
/// Full-duplex microphone audio/video streaming is not part of the planner
/// loop yet; this adapter keeps the same provider boundary so the audio layer
/// can reuse it later. Voice can be overridden with `KB_DOUBAO_REALTIME_VOICE`.
async fn rt_doubao_turn(
  conn : @websocket.Conn,
  p : RealtimeProvider,
  sys : String,
  user : String,
  frame : Frame?,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  let voice = env_first_nonempty(
    ["KB_DOUBAO_REALTIME_VOICE"],
    "zh_male_xiaotian_jupiter_bigtts",
  )
  let wire_model = if p.model == "doubao-seed-realtime-1.0" ||
    p.model == "doubao-realtime" {
    "1.3.0.0"
  } else {
    p.model
  }
  let frame_format = match frame {
    Some(f) => if f.mime.contains("png") { "PNG" } else { "JPEG" }
    None => "JPEG"
  }
  let instructions = if trim_str(sys).is_empty() {
    "You are the kb computer-use planner. Reply with kb command lines only."
  } else {
    sys
  }
  let session : Map[String, Json] = {
    "model": Json::string(wire_model),
    "instructions": Json::string(instructions),
    "audio": Json::object({
      "input": Json::object({
        "format": Json::object({
          "type": Json::string("pcm"),
          "rate": Json::number(16000.0),
        }),
      }),
      "output": Json::object({
        "format": Json::object({
          "type": Json::string("pcm_s16le"),
          "rate": Json::number(24000.0),
        }),
        "voice": Json::string(voice),
      }),
    }),
  }
  let extension : Map[String, Json] = {
    "video": Json::object({
      "frame_format": Json::string(frame_format),
      "frame_rate": Json::string("2"),
    }),
  }
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("session.create"),
        "event_id": Json::string("kb_create"),
        "session": Json::object(session),
        "extension": Json::object(extension),
      }),
      "session.create",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut created = false
  while !created {
    let ev = match rt_recv_json(conn, 15000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("Doubao SeedRealtime error: " + m))
      None => ()
    }
    if rt_str(ev, "type") == Some("session.created") {
      created = true
    }
  }
  // Optional screenshot / video frame (base64, <= 2 FPS).
  match frame {
    Some(f) =>
      match f.image_b64 {
        Some(b64) =>
          if !b64.is_empty() {
            match
              rt_send(
                conn,
                Json::object({
                  "type": Json::string("input_image_buffer.append"),
                  "event_id": Json::string("kb_image_1"),
                  "image": Json::string(b64),
                  "frame_id": Json::string("frame_1"),
                }),
                "input_image",
              ) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
          }
        None => ()
      }
    None => ()
  }
  // Add the planner prompt as conversation context.
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("conversation.item.create"),
        "event_id": Json::string("kb_context"),
        "items": Json::array([
          Json::object({
            "id": Json::string("kb_user_1"),
            "type": Json::string("message"),
            "role": Json::string("user"),
            "content": Json::array([
              Json::object({
                "type": Json::string("input_text"),
                "text": Json::string(user),
              }),
            ]),
          }),
        ]),
      }),
      "conversation.item.create",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  // Seed Realtime needs upstream audio frames to keep the session alive and
  // trigger endpointing. Send 3 x 20 ms of silent PCM16 (640 bytes each).
  let silence = rt_zero_bytes_b64(640)
  for i in 0..<3 {
    let eid = "kb_audio_" + (i + 1).to_string()
    match
      rt_send(
        conn,
        Json::object({
          "type": Json::string("input_audio_buffer.append"),
          "event_id": Json::string(eid),
          "audio": Json::string(silence),
        }),
        "input_audio",
      ) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    @async.sleep(20)
  }
  match
    rt_send(
      conn,
      Json::object({
        "type": Json::string("input_audio_buffer.commit"),
        "event_id": Json::string("kb_commit"),
      }),
      "input_audio.commit",
    ) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut done = false
  while !done {
    let ev = match rt_recv_json(conn, 30000) {
      Ok(j) => j
      Err(e) => return Err(e)
    }
    match rt_error_message(ev) {
      Some(m) => return Err(rt_err("Doubao SeedRealtime error: " + m))
      None => ()
    }
    let typ = match rt_str(ev, "type") {
      Some(t) => t
      None => ""
    }
    if typ == "response.output_text.delta" {
      match rt_str(ev, "delta") {
        Some(d) => rt_emit(timing, on_chunk, d)
        None => ()
      }
    } else if typ == "response.output_text.done" {
      match rt_str(ev, "text") {
        Some(t) =>
          if timing.first_token_at is None {
            rt_emit(timing, on_chunk, t)
          }
        None => ()
      }
    } else if typ == "response.done" || typ == "response.canceled" {
      done = true
    }
  }
  let _ = rt_send(
    conn,
    Json::object({
      "type": Json::string("session.close"),
      "event_id": Json::string("kb_close"),
    }),
    "session.close",
  )
  let _ = rt_recv_json_opt(conn, 300)
  Ok(())
}
