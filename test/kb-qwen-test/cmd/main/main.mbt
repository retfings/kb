///|
/// kb-live — first MoonBit implementation slice.
///
/// Run in PowerShell:
///   $env:DASHSCOPE_API_KEY = "your-api-key"
///   $env:QWEN_WS_URL = "wss://<workspace>.cn-beijing.maas.aliyuncs.com/api-ws/v1/realtime?model=qwen3.8-omni-flash-realtime"
///   moon run --target native .
///
/// This slice establishes the persistent Realtime WebSocket session.
/// It is intentionally a connection/protocol smoke test; live FFmpeg
/// microphone and desktop frame pipes are not wired in yet.

///|
fn required_env(name : String) -> String raise {
  match @env.get_env_var(name) {
    Some(value) =>
      if value == "" {
        fail("Environment variable is empty: " + name)
      } else {
        value
      }
    None => fail("Missing environment variable: " + name)
  }
}

///|
async fn read_event(ws : @websocket.Conn) -> String {
  let message = ws.recv()
  message.text.read_all()
}

///|
async fn main {
  println("")
  println("  _  __")
  println(" | |/ /")
  println(" | ' / ")
  println(" | . \\ ")
  println(" |_|\\_\\")
  println("")
  println(" KB LIVE")
  println(" Qwen Omni Realtime")
  println("")

  let api_key = required_env("DASHSCOPE_API_KEY")
  let url = required_env("QWEN_WS_URL")

  println("[KB] Provider : Qwen Omni Realtime")
  println("[KB] Transport: WebSocket")
  println("[KB] Connecting...")

  let headers : Map[@http.CaseInsensitiveString, String] = Map([
    (@http.CaseInsensitiveString("Authorization"), "Bearer " + api_key),
  ])
  let ws = @websocket.connect(url, headers~)
  defer ws.close()

  println("[KB] WebSocket connected")

  let created = read_event(ws)
  println("[QWEN] " + created)
  if !created.contains("session.created") {
    fail("Expected session.created; check endpoint, model ID, and API key.")
  }

  // Qwen Omni Realtime: audio response + server-side VAD.
  let update = "{\"type\":\"session.update\",\"session\":{\"modalities\":[\"text\",\"audio\"],\"voice\":\"Tina\",\"turn_detection\":{\"type\":\"server_vad\"},\"instructions\":\"You are kb, a concise real-time desktop assistant. This first build has not connected screen or microphone capture yet. Do not claim to see or hear the user.\"}}"
  ws.send_text(update)

  let updated = read_event(ws)
  println("[QWEN] " + updated)

  if updated.contains("\"type\":\"error\"") ||
    updated.contains("\"type\": \"error\"") {
    fail("Qwen rejected session.update.")
  }
  if !updated.contains("session.updated") {
    fail("Expected session.updated; inspect the event above.")
  }

  println("")
  println("[KB] Realtime session established.")
  println("[KB] Waiting for server events...")
  println("[KB] Ctrl+C to exit.")
  println("")

  for ;; {
    let event = read_event(ws)
    println("[QWEN] " + event)
    if event.contains("\"type\":\"error\"") ||
      event.contains("\"type\": \"error\"") {
      println("[KB] Provider error event received.")
    }
  }
}
