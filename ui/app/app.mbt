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
extern "C" fn autostart_get_ffi() -> Int32 = "kb_ui_autostart_get"

///|
extern "C" fn autostart_set_ffi(enable : Int32) -> Int32 = "kb_ui_autostart_set"

///|
/// Skydive-style logo states. `SearchError` is the "Can't find Search" state.
pub(all) enum KbState {
  Idle
  Listening
  Thinking
  Working
  Paused
  SearchError
  Done
}

///|
fn all_states() -> Array[KbState] {
  [Idle, Listening, Thinking, Working, Paused, SearchError, Done]
}

///|
fn state_key(state : KbState) -> String {
  match state {
    Idle => "idle"
    Listening => "listening"
    Thinking => "thinking"
    Working => "working"
    Paused => "paused"
    SearchError => "error"
    Done => "done"
  }
}

///|
fn state_from_key(key : String) -> KbState? {
  match key {
    "idle" => Some(Idle)
    "listening" => Some(Listening)
    "thinking" => Some(Thinking)
    "working" => Some(Working)
    "paused" => Some(Paused)
    "error" => Some(SearchError)
    "done" => Some(Done)
    _ => None
  }
}

///|
fn state_label(state : KbState) -> String {
  match state {
    Idle => "Idle"
    Listening => "Listening"
    Thinking => "Thinking"
    Working => "Working"
    Paused => "Paused"
    SearchError => "Can't find Search"
    Done => "Done"
  }
}

///|
fn state_desc(state : KbState) -> String {
  match state {
    Idle => "Follows your cursor"
    Listening => "Rings follow your voice"
    Thinking => "A light shimmer"
    Working => "Flies, leaves a trail"
    Paused => "Amber and still"
    SearchError => "One shake, plain words"
    Done => "Landed, verified"
  }
}

///|
fn state_base_color(state : KbState) -> @core.Color {
  match state {
    Paused => @core.Color::rgba(r=0.96, g=0.71, b=0.24)
    SearchError => @core.Color::rgba(r=0.94, g=0.29, b=0.47)
    _ => @core.Color::rgba(r=1.0, g=0.415, b=0.27)
  }
}

///|
fn state_tone(state : KbState) -> @views.BadgeTone {
  match state {
    Done => @views.BadgeTone::Success
    SearchError => @views.BadgeTone::Danger
    Paused => @views.BadgeTone::Warning
    Idle => @views.BadgeTone::Neutral
    _ => @views.BadgeTone::Accent
  }
}

///|
pub struct Model {
  task : String
  kb_path : String
  offline_fake : Bool
  output : String
  last_exit : Int32
  last_status : String
  refresh_tick : Int32
  state : KbState
  tray_mode : String
  autostart : Bool
}

///|
pub(all) enum Msg {
  SetTask(String)
  SetKbPath(String)
  ToggleFake(Bool)
  RunTask
  Refresh
  ClearOutput
  SetOutput(String)
  SetState(KbState)
  SetTrayMode(String)
  ToggleTray(Bool)
  ToggleAutostart(Bool)
}

///|
let tray_status_ref : Ref[String] = Ref("Tray: not initialized")

///|
fn env_first(names : Array[String], default : String) -> String {
  for n in names {
    match @env.get_env_var(n) {
      Some(v) => if !v.is_empty() { return v }
      None => ()
    }
  }
  default
}

///|
fn decode_utf8(b : Bytes) -> String {
  @utf8.decode_lossy(b[:])
}

///|
fn resolve_kb_path() -> String {
  decode_utf8(resolve_cli_ffi())
}

///|
fn configured_provider() -> String {
  env_first(["KB_PROVIDER", "FREEFALL_PROVIDER"], "deepseek:deepseek-flash")
}

///|
fn provider_allowed(provider : String) -> Bool {
  let low = provider.to_lower()
  low.has_prefix("deepseek:") ||
  low == "deepseek" ||
  low.has_prefix("fake:") ||
  low == "fake"
}

///|
fn key_present() -> Bool {
  match @env.get_env_var("DEEPSEEK_API_KEY") {
    Some(k) => !k.is_empty()
    None => false
  }
}

///|
fn platform_label() -> String {
  match env_first(["KB_PLATFORM", "FREEFALL_PLATFORM"], "") {
    "" =>
      match @env.get_env_var("OS") {
        Some(os) =>
          if os.to_lower().contains("windows") {
            "windows"
          } else if os.to_lower().contains("mac") {
            "macos"
          } else {
            "linux"
          }
        None => "windows"
      }
    p => p.to_lower()
  }
}

///|
fn runs_dir_label() -> String {
  env_first(["KB_RUNS_DIR", "FREEFALL_RUNS_DIR"], "runs")
}

///|
fn trim_task(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  let cs = s.to_array()
  while a < b &&
        (cs[a] == ' ' || cs[a] == '\t' || cs[a] == '\n' || cs[a] == '\r') {
    a += 1
  }
  while b > a &&
        (
          cs[b - 1] == ' ' ||
          cs[b - 1] == '\t' ||
          cs[b - 1] == '\n' ||
          cs[b - 1] == '\r'
        ) {
    b -= 1
  }
  let sb = StringBuilder()
  for i in a..<b {
    sb.write_char(cs[i])
  }
  sb.to_string()
}

///|
fn load_ui_settings() -> (KbState, String) {
  let mut state = Idle
  let mut tray_mode = "state"
  let raw = decode_utf8(settings_load_ffi())
  for line in raw.split("\n").to_array() {
    let l = line.to_owned()
    match l.find("=") {
      Some(i) => {
        let key = l.substring(start=0, end=i)
        let value = l.substring(start=i + 1)
        if key == "state" {
          match state_from_key(value) {
            Some(s) => state = s
            None => ()
          }
        } else if key == "tray" {
          if value == "state" || value == "classic" || value == "off" {
            tray_mode = value
          }
        }
      }
      None => ()
    }
  }
  (state, tray_mode)
}

///|
fn save_ui_settings(state : KbState, tray_mode : String) -> Unit {
  let _ = settings_save_ffi(
    @ffi.to_cstr(state_key(state)),
    @ffi.to_cstr(tray_mode),
  )
  ()
}

///|
fn sync_tray(state : KbState, tray_mode : String) -> Unit {
  if tray_mode == "off" {
    let _ = tray_hide_ffi()
    tray_status_ref.val = "Tray: hidden (setting is off)"
  } else {
    let rel = if tray_mode == "classic" {
      "kb.ico"
    } else {
      "states/kb-" + state_key(state) + ".ico"
    }
    let path = decode_utf8(asset_path_ffi(@ffi.to_cstr(rel)))
    if path.is_empty() {
      tray_status_ref.val = "Tray: icon file not found (assets/" +
        rel +
        "). Rebuild/reinstall to include assets/states."
      return
    }
    let tooltip = "kb — " + state_label(state) + " — " + state_desc(state)
    let rc = tray_update_ffi(
      @ffi.to_cstr(path),
      @ffi.to_cstr(tooltip),
      @ffi.to_cstr("kb — Klein Bottle"),
    )
    if rc == 0 {
      tray_status_ref.val = "Tray: active — " +
        state_label(state) +
        " icon in the notification area. The icon only exists while kb-ui.exe is running: closing the window hides kb to the tray, left-click restores it, right-click -> Exit quits. Turn on Start kb when Windows starts to keep the tray icon after sign-in."
    } else if rc == -2 {
      tray_status_ref.val = "Tray: could not load icon assets/" + rel
    } else if rc == -4 {
      tray_status_ref.val = "Tray: Shell_NotifyIcon failed (explorer not ready?)"
    } else {
      tray_status_ref.val = "Tray: unavailable on this platform (native tray is Windows-only for now)"
    }
  }
}

///|
/// Initialize the system tray icon from the persisted UI settings. Called by
/// the platform entrypoint before the MoUI event loop starts.
pub fn start_shell() -> Unit {
  let (state, tray_mode) = load_ui_settings()
  sync_tray(state, tray_mode)
}

///|
/// Shut down tray resources (called at process exit; optional).
pub fn stop_shell() -> Unit {
  let _ = tray_shutdown_ffi()
}

///|
fn with_model(
  m : Model,
  task? : String,
  kb_path? : String,
  offline_fake? : Bool,
  output? : String,
  last_exit? : Int32,
  last_status? : String,
  refresh_tick? : Int32,
  state? : KbState,
  tray_mode? : String,
  autostart? : Bool,
) -> Model {
  let task = match task {
    Some(v) => v
    None => m.task
  }
  let kb_path = match kb_path {
    Some(v) => v
    None => m.kb_path
  }
  let offline_fake = match offline_fake {
    Some(v) => v
    None => m.offline_fake
  }
  let output = match output {
    Some(v) => v
    None => m.output
  }
  let last_exit = match last_exit {
    Some(v) => v
    None => m.last_exit
  }
  let last_status = match last_status {
    Some(v) => v
    None => m.last_status
  }
  let refresh_tick = match refresh_tick {
    Some(v) => v
    None => m.refresh_tick
  }
  let state = match state {
    Some(v) => v
    None => m.state
  }
  let tray_mode = match tray_mode {
    Some(v) => v
    None => m.tray_mode
  }
  let autostart = match autostart {
    Some(v) => v
    None => m.autostart
  }
  {
    task,
    kb_path,
    offline_fake,
    output,
    last_exit,
    last_status,
    refresh_tick,
    state,
    tray_mode,
    autostart,
  }
}

///|
pub fn Model::new() -> Model {
  let kb = resolve_kb_path()
  let (state, tray_mode) = load_ui_settings()
  {
    task: "Say hello in one short sentence, then finish with done \"ok\".",
    kb_path: kb,
    offline_fake: true,
    output: "Welcome to kb (Klein Bottle).\n\n" +
    "- The UI is built with MoUI + Skia and runs on Windows, macOS and Linux.\n" +
    "- Only DeepSeek and the offline fake provider are enabled in kb.\n" +
    "- This panel runs `kb run` in dry-run mode: it never injects mouse or keyboard input.\n" +
    "- Keep the offline demo checked to use fake:demo (no API key, no cost).\n" +
    "- Logo states: Idle / Listening / Thinking / Working / Paused / Can't find Search / Done.\n",
    last_exit: 0,
    last_status: "Ready",
    refresh_tick: 0,
    state,
    tray_mode,
    autostart: autostart_get_ffi() != 0,
  }
}

///|
fn run_task(model : Model) -> Model {
  let kb = if model.kb_path.is_empty() {
    resolve_kb_path()
  } else {
    model.kb_path
  }
  let task = trim_task(model.task)
  let task_final = if task.is_empty() {
    "Say hello in one short sentence, then finish with done \"ok\"."
  } else {
    task
  }
  let provider = if model.offline_fake {
    "fake:demo"
  } else {
    "deepseek:deepseek-flash"
  }
  if kb.is_empty() {
    sync_tray(SearchError, model.tray_mode)
    save_ui_settings(SearchError, model.tray_mode)
    return with_model(
      model,
      output="kb CLI not found.\n\nBuild the CLI first (moon build src/cmd/main) or set KB_CLI / the CLI path field.\n",
      last_exit=127,
      last_status="kb CLI missing",
      state=SearchError,
    )
  }
  let out = run_kb_ffi(
    @ffi.to_cstr(kb),
    @ffi.to_cstr(task_final),
    @ffi.to_cstr(provider),
    @ffi.to_cstr(""),
    3,
  )
  let code = last_exit_ffi()
  let text = decode_utf8(out)
  let shown = if text.is_empty() { "(no output)\n" } else { text }
  let offline_note = if model.offline_fake {
    ">>> offline fake demo: no API key, no network, no cost\n\n"
  } else {
    ">>> DeepSeek API: this may use your API quota (DEEPSEEK_API_KEY)\n\n"
  }
  let header = ">>> provider=" +
    provider +
    "  dry-run  max-turns=3\n" +
    offline_note
  let body = header +
    shown +
    (if text.has_suffix("\n") { "" } else { "\n" }) +
    "[exit code " +
    code.to_string() +
    "]\n"
  let next_state = if code == 0 { Done } else { SearchError }
  sync_tray(next_state, model.tray_mode)
  save_ui_settings(next_state, model.tray_mode)
  with_model(
    model,
    kb_path=kb,
    output=body,
    last_exit=code,
    last_status=if code == 0 { "Run finished" } else { "Run failed" },
    state=next_state,
  )
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  match msg {
    SetTask(s) => with_model(model, task=s)
    SetKbPath(s) => with_model(model, kb_path=s)
    ToggleFake(v) => with_model(model, offline_fake=v)
    RunTask => run_task(model)
    Refresh => {
      let kb = resolve_kb_path()
      with_model(
        model,
        kb_path=if kb.is_empty() { model.kb_path } else { kb },
        last_status="Status refreshed",
        refresh_tick=model.refresh_tick + 1,
      )
    }
    ClearOutput =>
      with_model(model, output="", last_status="Output cleared", last_exit=0)
    SetOutput(s) => with_model(model, output=s)
    SetState(st) => {
      sync_tray(st, model.tray_mode)
      save_ui_settings(st, model.tray_mode)
      with_model(model, state=st, last_status="State set to " + state_label(st))
    }
    SetTrayMode(mode) => {
      let m = if mode == "off" || mode == "classic" || mode == "state" {
        mode
      } else {
        "state"
      }
      sync_tray(model.state, m)
      save_ui_settings(model.state, m)
      with_model(model, tray_mode=m, last_status="Tray icon: " + m)
    }
    ToggleTray(v) => {
      let m = if v {
        if model.tray_mode == "off" {
          "state"
        } else {
          model.tray_mode
        }
      } else {
        "off"
      }
      sync_tray(model.state, m)
      save_ui_settings(model.state, m)
      with_model(model, tray_mode=m, last_status="Tray icon: " + m)
    }
    ToggleAutostart(v) => {
      let rc = autostart_set_ffi(if v { 1 } else { 0 })
      let ok = rc == 0
      with_model(
        model,
        autostart=if ok { v } else { model.autostart },
        last_status=if ok {
          if v {
            "Autostart enabled"
          } else {
            "Autostart disabled"
          }
        } else {
          "Autostart could not be changed"
        },
      )
    }
  }
}

///|
fn rp(rect : @core.Rect, x : Double, y : Double) -> @core.Point {
  @core.Point::new(
    x=rect.origin.x + rect.size.width * x,
    y=rect.origin.y + rect.size.height * y,
  )
}

///|
fn droplet_verbs(rect : @core.Rect, scale : Double) -> Array[@core.PathVerb] {
  let cx = 0.55
  let cy = 0.60
  let p = fn(x : Double, y : Double) {
    rp(rect, cx + (x - cx) * scale, cy + (y - cy) * scale)
  }
  [
    @core.PathVerb::MoveTo(p(0.28, 0.14)),
    @core.PathVerb::CubicTo(p(0.40, 0.29), p(0.79, 0.38), p(0.79, 0.61)),
    @core.PathVerb::CubicTo(p(0.79, 0.78), p(0.68, 0.88), p(0.55, 0.88)),
    @core.PathVerb::CubicTo(p(0.42, 0.88), p(0.31, 0.78), p(0.31, 0.61)),
    @core.PathVerb::CubicTo(p(0.31, 0.43), p(0.31, 0.28), p(0.28, 0.14)),
    @core.PathVerb::Close,
  ]
}

///|
fn circle_verbs(cx : Double, cy : Double, r : Double) -> Array[@core.PathVerb] {
  let k = 0.5522847498307936 * r
  [
    @core.PathVerb::MoveTo(@core.Point::new(x=cx, y=cy - r)),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx + k, y=cy - r),
      @core.Point::new(x=cx + r, y=cy - k),
      @core.Point::new(x=cx + r, y=cy),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx + r, y=cy + k),
      @core.Point::new(x=cx + k, y=cy + r),
      @core.Point::new(x=cx, y=cy + r),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx - k, y=cy + r),
      @core.Point::new(x=cx - r, y=cy + k),
      @core.Point::new(x=cx - r, y=cy),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx - r, y=cy - k),
      @core.Point::new(x=cx - k, y=cy - r),
      @core.Point::new(x=cx, y=cy - r),
    ),
    @core.PathVerb::Close,
  ]
}

///|
fn solid(c : @core.Color) -> @core.Brush {
  @core.Brush::solid(c)
}

///|
fn fill_round_rect(
  ctx : @paint.PaintContext,
  rect : @core.Rect,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  r : Double,
  color : @core.Color,
) -> Unit {
  let d = if rect.size.width < rect.size.height {
    rect.size.width
  } else {
    rect.size.height
  }
  @paint.fill_rounded_rect(
    ctx,
    @core.RoundedRect::new(
      rect=@core.Rect::new(
        x=rect.origin.x + rect.size.width * x,
        y=rect.origin.y + rect.size.height * y,
        width=rect.size.width * w,
        height=rect.size.height * h,
      ),
      radius=r * d,
    ),
    solid(color),
  )
}

///|
fn draw_state_logo(
  ctx : @paint.PaintContext,
  rect : @core.Rect,
  state : KbState,
) -> Unit {
  let base = state_base_color(state)
  let d = if rect.size.width < rect.size.height {
    rect.size.width
  } else {
    rect.size.height
  }
  // soft glow
  let glow = @core.PathSpec::new(
    verbs=droplet_verbs(rect, 1.12),
    fill=Some(solid(base.with_alpha(0.22))),
  )
  @paint.draw_path(ctx, glow)
  // listening rings behind the droplet
  if state_key(state) == "listening" {
    let center = rp(rect, 0.55, 0.61)
    let ring1 = @core.PathSpec::new(
      verbs=circle_verbs(center.x, center.y, 0.43 * d),
      stroke=Some(solid(base.with_alpha(0.55))),
      stroke_width=0.022 * d,
    )
    @paint.draw_path(ctx, ring1)
    let ring2 = @core.PathSpec::new(
      verbs=circle_verbs(center.x, center.y, 0.52 * d),
      stroke=Some(solid(base.with_alpha(0.28))),
      stroke_width=0.018 * d,
    )
    @paint.draw_path(ctx, ring2)
  }
  // droplet with vertical gradient
  let light = @core.Color::rgba(
    r=base.r + (1.0 - base.r) * 0.28,
    g=base.g + (1.0 - base.g) * 0.28,
    b=base.b + (1.0 - base.b) * 0.28,
  )
  let dark = @core.Color::rgba(
    r=base.r * 0.80,
    g=base.g * 0.80,
    b=base.b * 0.80,
  )
  let fill = @core.Brush::linear_gradient(
    start=rp(rect, 0.45, 0.25),
    end=rp(rect, 0.60, 0.90),
    start_color=light,
    end_color=dark,
  )
  let body = @core.PathSpec::new(
    verbs=droplet_verbs(rect, 1.0),
    fill=Some(fill),
  )
  @paint.draw_path(ctx, body)
  // default shine
  let shine_center = rp(rect, 0.44, 0.46)
  let shine = @core.PathSpec::new(
    verbs=circle_verbs(shine_center.x, shine_center.y, 0.035 * d),
    fill=Some(solid(@core.Color::white().with_alpha(0.36))),
  )
  @paint.draw_path(ctx, shine)
  let white = @core.Color::white().with_alpha(0.94)
  match state {
    Idle => ()
    Listening => {
      let c = rp(rect, 0.55, 0.64)
      let dot = @core.PathSpec::new(
        verbs=circle_verbs(c.x, c.y, 0.04 * d),
        fill=Some(solid(@core.Color::white().with_alpha(0.86))),
      )
      @paint.draw_path(ctx, dot)
    }
    Thinking => {
      // white crescent shimmer
      let c1 = rp(rect, 0.55, 0.645)
      let moon = @core.PathSpec::new(
        verbs=circle_verbs(c1.x, c1.y, 0.105 * d),
        fill=Some(solid(@core.Color::white().with_alpha(0.92))),
      )
      @paint.draw_path(ctx, moon)
      let c2 = rp(rect, 0.585, 0.605)
      let cut = @core.PathSpec::new(
        verbs=circle_verbs(c2.x, c2.y, 0.085 * d),
        fill=Some(solid(base)),
      )
      @paint.draw_path(ctx, cut)
    }
    Working => fill_round_rect(ctx, rect, 0.455, 0.615, 0.19, 0.06, 0.03, white)
    Paused => {
      fill_round_rect(ctx, rect, 0.455, 0.52, 0.055, 0.22, 0.025, white)
      fill_round_rect(ctx, rect, 0.59, 0.52, 0.055, 0.22, 0.025, white)
    }
    SearchError => {
      fill_round_rect(ctx, rect, 0.522, 0.47, 0.056, 0.195, 0.028, white)
      let c = rp(rect, 0.55, 0.75)
      let dot = @core.PathSpec::new(
        verbs=circle_verbs(c.x, c.y, 0.035 * d),
        fill=Some(solid(white)),
      )
      @paint.draw_path(ctx, dot)
    }
    Done => {
      let check = @core.PathSpec::new(
        verbs=[
          @core.PathVerb::MoveTo(rp(rect, 0.445, 0.645)),
          @core.PathVerb::LineTo(rp(rect, 0.525, 0.725)),
          @core.PathVerb::LineTo(rp(rect, 0.665, 0.555)),
        ],
        stroke=Some(solid(white)),
        stroke_width=0.06 * d,
        stroke_cap=Some(@core.StrokeCap::Round),
        stroke_join=Some(@core.StrokeJoin::Round),
      )
      @paint.draw_path(ctx, check)
    }
  }
}

///|
fn left_title(s : String) -> @moui.View[Msg] {
  @views.text(s, align=@core.TextAlign::TextStart).title()
}

///|
fn left_text(s : String, width : Double, wrap : Bool) -> @moui.View[Msg] {
  @views.text(s, align=@core.TextAlign::TextStart, width~, wrap~)
}

///|
fn left_caption(s : String, width : Double, wrap : Bool) -> @moui.View[Msg] {
  @views.text(s, align=@core.TextAlign::TextStart, width~, wrap~).caption()
}

///|
fn state_icon(state : KbState, size : Double) -> @moui.View[Msg] {
  @views.canvas(
    measure=fn(_c) { @core.Size::new(width=size, height=size) },
    draw=fn(ctx, rect) { draw_state_logo(ctx, rect, state) },
    semantics_label="kb " + state_label(state) + " logo",
  )
}

///|
pub fn view(model : Model) -> @moui.View[Msg] {
  let provider = configured_provider()
  let allowed = provider_allowed(provider)
  let has_key = key_present()
  let platform = platform_label()
  let runs_dir = runs_dir_label()
  let kb_found = !model.kb_path.is_empty()
  let _ = model.refresh_tick

  let logo : @moui.View[Msg] = state_icon(model.state, 104.0)
  let title_col : @moui.View[Msg] = @views.column(
    [
      left_title("kb  (Klein Bottle)"),
      @views.text("未知没有边界，探索永无止境").caption(),
      @views.text(
        "MoonBit computer-use agent core | DeepSeek-only | cross-platform UI (MoUI + Skia)",
      ).caption(),
    ],
    spacing=4.0,
    align=@views.CrossAlign::Start,
  )
  let header : @moui.View[Msg] = @views.row([logo, title_col], spacing=18.0)

  let badges : @moui.View[Msg] = @views.wrap(
    [
      @views.badge(
        "State: " + state_label(model.state) + " — " + state_desc(model.state),
        tone=state_tone(model.state),
      ),
      @views.badge(
        "Provider lock: DeepSeek + fake only",
        tone=@views.BadgeTone::Success,
      ),
      @views.badge(
        "Dry-run only from this panel",
        tone=@views.BadgeTone::Warning,
      ),
      @views.badge("Platform: " + platform, tone=@views.BadgeTone::Neutral),
      @views.badge("v0.2.1", tone=@views.BadgeTone::Accent),
    ],
    width=840.0,
    spacing=8.0,
    row_spacing=8.0,
  )

  let status_children : Array[@moui.View[Msg]] = [
    left_title("Status"),
    left_text(
      "Provider lock: only deepseek:<model> and offline fake:<name> are enabled; OpenAI, Anthropic, Gemini, OpenRouter, Ollama, vLLM and every other LLM API are disabled.",
      800.0, true,
    ),
    left_text(
      "Configured provider: " +
      provider +
      (if allowed {
        "  [ok]"
      } else {
        "  [BLOCKED - only deepseek / fake allowed]"
      }),
      800.0,
      true,
    ),
    left_text(
      "DEEPSEEK_API_KEY: " +
      (if has_key {
        "set (value hidden)"
      } else {
        "missing (fake:demo still works)"
      }) +
      "   |   base URL: " +
      env_first(
        ["KB_DEEPSEEK_BASE_URL", "DEEPSEEK_BASE_URL"],
        "https://api.deepseek.com",
      ),
      800.0,
      true,
    ),
    left_text(
      "Runtime: " +
      platform +
      "  |  mode: dry-run (plans and prints OS events, injects nothing)  |  runs dir: " +
      runs_dir,
      800.0,
      true,
    ),
    left_text(
      "kb CLI: " +
      (if kb_found {
        model.kb_path
      } else {
        "not found - build kb (moon build src/cmd/main) or set KB_CLI"
      }),
      800.0,
      true,
    ),
    @views.text("", width=800.0).caption(),
    @views.row(
      [
        left_caption("CLI path", 60.0, false),
        @views.text_field(
          model.kb_path,
          on_input=fn(s) { SetKbPath(s) },
          placeholder="path to kb executable (main.exe / main / kb)",
          variant=@views.TextFieldVariant::Plain,
          width=580.0,
        ),
        @views.button(
          "Refresh",
          on_click=Refresh,
          variant=@views.ButtonVariant::Outline,
        ),
      ],
      spacing=10.0,
    ),
  ]
  let status_card : @moui.View[Msg] = @views.card(
    @views.column(status_children, spacing=6.0, align=@views.CrossAlign::Start),
    width=840.0,
    padding=20.0,
  )

  // Skydive-style state logos: 7 cards in a row + tray icon settings.
  let state_cards : Array[@moui.View[Msg]] = []
  for st in all_states() {
    let current = state_key(st) == state_key(model.state)
    let st_click = st
    let tail = if current {
      @views.badge("Current", tone=@views.BadgeTone::Success)
    } else {
      @views.button(
        "Use",
        on_click=SetState(st_click),
        variant=@views.ButtonVariant::Outline,
        size=@views.ButtonSize::Small,
      )
    }
    let card_content : @moui.View[Msg] = @views.column(
      [
        state_icon(st, 54.0),
        left_text(state_label(st), 90.0, true),
        left_caption(state_desc(st), 90.0, true),
        tail,
      ],
      spacing=3.0,
      align=@views.CrossAlign::Center,
    )
    state_cards.push(@views.card(card_content, width=106.0, padding=8.0))
  }
  let states_wrap : @moui.View[Msg] = @views.wrap(
    state_cards,
    width=800.0,
    spacing=6.0,
    row_spacing=8.0,
  )
  let tray_on = model.tray_mode != "off"
  let follow_variant = if model.tray_mode == "state" {
    @views.ButtonVariant::Primary
  } else {
    @views.ButtonVariant::Outline
  }
  let classic_variant = if model.tray_mode == "classic" {
    @views.ButtonVariant::Primary
  } else {
    @views.ButtonVariant::Outline
  }
  let states_card : @moui.View[Msg] = @views.card(
    @views.column(
      [
        left_title("Logo states & small tray icon"),
        left_caption(
          "Skydive-style kb states: a finished run switches the header and tray icon to Done or Can't find Search; click Use to preview any state (Idle, Listening, Thinking, Working, Paused, Can't find Search, Done) in the header and tray icon.",
          800.0, true,
        ),
        states_wrap,
        @views.divider(),
        left_title("Small icon settings"),
        left_caption(
          "The kb icon in the Windows notification area only exists while kb is running. Closing the window now hides kb to the tray instead of quitting, left-click restores the window, and right-click -> Exit quits for real. The tray icon can follow the current state logo or stay on the classic Klein Bottle logo.",
          800.0, true,
        ),
        @views.row(
          [
            @views.checkbox("Show kb tray icon", checked=tray_on, on_change=fn(
              v,
            ) {
              ToggleTray(v)
            }),
            @views.button(
              "Tray: follow state",
              on_click=SetTrayMode("state"),
              variant=follow_variant,
            ),
            @views.button(
              "Tray: classic logo",
              on_click=SetTrayMode("classic"),
              variant=classic_variant,
            ),
          ],
          spacing=10.0,
        ),
        @views.checkbox(
          "Start kb when Windows starts (keep the tray icon after sign-in)",
          checked=model.autostart,
          on_change=fn(v) { ToggleAutostart(v) },
        ),
        left_caption(tray_status_ref.val, 800.0, true),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=840.0,
    padding=20.0,
  )

  let task_card : @moui.View[Msg] = @views.card(
    @views.column(
      [
        left_title("Task"),
        left_caption(
          "Type a task. Run invokes the MoonBit kb core in dry-run mode and shows its log and timing table.",
          800.0, true,
        ),
        @views.text_area(
          model.task,
          on_input=fn(s) { SetTask(s) },
          placeholder="e.g. scroll down 2  /  open github.com/trending  /  Say hello then done \"ok\"",
          lines=3,
          width=800.0,
        ),
        @views.row(
          [
            @views.checkbox(
              "Offline demo (fake:demo | no key | no network | no cost)",
              checked=model.offline_fake,
              on_change=fn(v) { ToggleFake(v) },
            ),
            @views.spacer(weight=1.0),
            @views.button(
              "Clear output",
              on_click=ClearOutput,
              variant=@views.ButtonVariant::Ghost,
            ),
            @views.button(
              "Run dry-run",
              on_click=RunTask,
              variant=@views.ButtonVariant::Primary,
            ),
          ],
          spacing=12.0,
        ),
      ],
      spacing=10.0,
      align=@views.CrossAlign::Start,
    ),
    width=840.0,
    padding=20.0,
  )

  let exit_tone = if model.last_exit == 0 {
    @views.BadgeTone::Success
  } else {
    @views.BadgeTone::Danger
  }
  let output_card : @moui.View[Msg] = @views.card(
    @views.column(
      [
        @views.row(
          [
            left_title("Output"),
            @views.badge(model.last_status, tone=exit_tone),
            @views.badge("exit " + model.last_exit.to_string(), tone=exit_tone),
          ],
          spacing=8.0,
        ),
        left_caption(
          "Tip: keep Offline demo checked for free scripted runs, or uncheck it to plan with DeepSeek Flash (uses your API key).",
          800.0, true,
        ),
        @views.text_area(
          model.output,
          on_input=fn(s) { SetOutput(s) },
          lines=13,
          variant=@views.TextFieldVariant::Plain,
          width=800.0,
        ),
      ],
      spacing=8.0,
      align=@views.CrossAlign::Start,
    ),
    width=840.0,
    padding=20.0,
  )

  let footer : @moui.View[Msg] = left_caption(
    "Cross-platform: MoUI + Skia renderer (Windows / macOS / Linux). Live input from this shell is intentionally not wired; use the CLI `kb run --live` with confirmation.",
    840.0, true,
  )

  let content : @moui.View[Msg] = @views.column(
    [header, badges, status_card, states_card, task_card, output_card, footer],
    spacing=14.0,
    align=@views.CrossAlign::Start,
  )
  @views.center(
    @views.scroll_view(content, width=860.0, height=660.0, shows_indicator=true),
  )
}

///|
pub fn program() -> @moui.Program[Model, Msg] {
  @moui.Program::simple(init=Model::new(), update~, view~)
}
