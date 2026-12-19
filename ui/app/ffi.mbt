///|
/// kb (Klein Bottle) cross-platform desktop shell built with MoUI.
/// The UI is pure MoonBit + MoUI views; long-running agent work is delegated
/// to the `kb` CLI process. The shell also owns the Windows tray icon and the
/// Skydive-style state logos (Idle / Listening / Thinking / Working / Paused /
/// Can't find / Done).
#borrow(kb_path, task, provider, extra)
extern "C" fn run_kb_ffi(
  kb_path : Bytes,
  task : Bytes,
  provider : Bytes,
  extra : Bytes,
  max_turns : Int32,
) -> Bytes = "kb_ui_run"

///|
extern "C" fn resolve_cli_ffi() -> Bytes = "kb_ui_resolve_cli"

///|
extern "C" fn last_exit_ffi() -> Int32 = "kb_ui_last_exit_code"

///|
#borrow(icon_path, tooltip, title)
extern "C" fn tray_update_ffi(
  icon_path : Bytes,
  tooltip : Bytes,
  title : Bytes,
) -> Int32 = "kb_tray_update"

///|
extern "C" fn tray_hide_ffi() -> Int32 = "kb_tray_hide"

///|
extern "C" fn tray_shutdown_ffi() -> Int32 = "kb_tray_shutdown"

///|
#borrow(rel)
extern "C" fn asset_path_ffi(rel : Bytes) -> Bytes = "kb_ui_asset_path"

///|
extern "C" fn settings_load_ffi() -> Bytes = "kb_ui_settings_load"

///|
#borrow(state, tray_mode)
extern "C" fn settings_save_ffi(state : Bytes, tray_mode : Bytes) -> Int32 = "kb_ui_settings_save"

///|
extern "C" fn resolve_tool_ffi(which : Int32) -> Bytes = "kb_ui_resolve_tool"

///|
extern "C" fn agent_start_ffi() -> Int32 = "kb_ui_agent_start"

///|
extern "C" fn voice_start_ffi() -> Int32 = "kb_ui_voice_start"

///|
#borrow(line)
extern "C" fn proc_send_ffi(idx : Int32, line : Bytes) -> Int32 = "kb_ui_proc_send"

///|
extern "C" fn proc_poll_ffi(idx : Int32) -> Bytes = "kb_ui_proc_poll"

///|
extern "C" fn proc_alive_ffi(idx : Int32) -> Int32 = "kb_ui_proc_alive"

///|
extern "C" fn runtime_shutdown_ffi() -> Unit = "kb_ui_runtime_shutdown"

///|
#borrow(state, icon_path, caption, hint)
extern "C" fn overlay_update_ffi(
  state : Bytes,
  icon_path : Bytes,
  caption : Bytes,
  hint : Bytes,
  level : Int32,
  listening : Int32,
  live : Int32,
) -> Int32 = "kb_overlay_update"

///|
extern "C" fn overlay_show_ffi() -> Int32 = "kb_overlay_show"

///|
extern "C" fn overlay_hide_ffi() -> Int32 = "kb_overlay_hide"

///|
extern "C" fn overlay_shutdown_ffi() -> Int32 = "kb_overlay_shutdown"

///|
extern "C" fn tray_poll_events_ffi() -> Int32 = "kb_tray_poll_events"

///|
#borrow(call_closure)
#owned(tick)
extern "C" fn poll_timer_start_ffi(
  call_closure : FuncRef[(() -> Unit) -> Unit],
  interval_ms : Double,
  tick : () -> Unit,
) -> UInt64 = "kb_tray_poll_timer_start"

///|
extern "C" fn poll_timer_cancel_ffi(handle : UInt64) -> Unit = "kb_tray_poll_timer_cancel"

///|
fn decode_utf8(b : Bytes) -> String {
  @utf8.decode_lossy(b[:])
}
