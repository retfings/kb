///|
/// Baidu RTC 大模型实时互动 WebSocket adapter.
///
/// Protocol (prefix-based text frames, see cloud.baidu.com/doc/RTC/s/Jmakuvimy):
/// - client -> server text: `[T]:<prompt>`
/// - client -> server image (base64 chunks): `[E]:[IMG]:<chunk>`
/// - server -> client streaming ASR/LLM/TTS events: `[Q]:...`, `[A]:...`, `[E]:...`
///   where `[A]:[M]:` is a partial LLM answer and `[A]:<text>` is the final answer.
///
/// The endpoint and credentials are passed as URL query parameters; build the
/// URL with `KB_BAIDU_REALTIME_URL` or BAIDU_RTC_APP_ID + BAIDU_RTC_AK/SK (or
/// BAIDU_RTC_TOKEN + BAIDU_RTC_INSTANCE_ID). The agent prompt/model is
/// configured in the Baidu RTC console for the interaction app.
async fn rt_baidu_turn(
  conn : @websocket.Conn,
  p : RealtimeProvider,
  sys : String,
  user : String,
  frame : Frame?,
  timing : ProviderTiming,
  on_chunk : async (String) -> Unit,
) -> Result[Unit, ProviderErrorInfo] {
  let _ = sys
  let _ = p
  match frame {
    Some(f) =>
      match f.image_b64 {
        Some(b64) =>
          if !b64.is_empty() {
            let cs = b64.to_array()
            let chunk = 8192
            let mut i = 0
            while i < cs.length() {
              let end = if i + chunk < cs.length() {
                i + chunk
              } else {
                cs.length()
              }
              let sb = StringBuilder()
              sb.write_string("[E]:[IMG]:")
              for j in i..<end {
                sb.write_char(cs[j])
              }
              conn.send_text(sb.to_string()) catch {
                e =>
                  return Err(
                    rt_err("baidu send image failed: " + e.to_string()),
                  )
              }
              i = end
            }
          }
        None => ()
      }
    None => ()
  }
  conn.send_text("[T]:" + user) catch {
    e => return Err(rt_err("baidu send text failed: " + e.to_string()))
  }
  let mut finished = false
  while !finished {
    let msg = match rt_recv_text_opt(conn, 30000) {
      Ok(Some(t)) => t
      Ok(None) => return Err(rt_err("baidu realtime response timed out"))
      Err(e) => return Err(e)
    }
    let text = trim_str(msg)
    if text.has_prefix("[A]:") {
      // Keep multi-line LLM answers intact (kb command replies are multi-line).
      let body = text.substring(start=4)
      if body.has_prefix("[M]:") || body.has_prefix("[H]:") {
        continue
      }
      if !body.is_empty() {
        rt_emit(timing, on_chunk, body)
        finished = true
      }
    } else if text.has_prefix("[E]:") &&
      (text.contains("[LIC]:[MUST]") || text.contains("[RES]:[FAILED]")) {
      return Err(rt_err("baidu realtime license/activation error: " + text))
    } else if text.contains("\n") {
      // Some servers pack multiple prefixed events into one text frame.
      for raw in text.split("\n").to_array() {
        let line = trim_str(raw.to_owned())
        if line.has_prefix("[A]:") {
          let body = line.substring(start=4)
          if !(body.has_prefix("[M]:") || body.has_prefix("[H]:")) &&
            !body.is_empty() {
            rt_emit(timing, on_chunk, body)
            finished = true
            break
          }
        }
      }
    }
  }
  Ok(())
}
