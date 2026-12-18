///|
/// kb (Klein Bottle) cross-platform desktop shell built with MoUI.
/// The UI itself is pure MoonBit + MoUI views; long-running agent work is
/// delegated to the `kb` CLI process so the UI stays platform-neutral
/// (Windows / macOS / Linux) and never injects input on its own.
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
pub struct Model {
  task : String
  kb_path : String
  offline_fake : Bool
  output : String
  last_exit : Int32
  last_status : String
  refresh_tick : Int32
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
}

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
fn with_model(
  m : Model,
  task? : String,
  kb_path? : String,
  offline_fake? : Bool,
  output? : String,
  last_exit? : Int32,
  last_status? : String,
  refresh_tick? : Int32,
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
  { task, kb_path, offline_fake, output, last_exit, last_status, refresh_tick, }
}

///|
pub fn Model::new() -> Model {
  let kb = resolve_kb_path()
  let kb_shown = if kb.is_empty() { "" } else { kb }
  {
    task: "Say hello in one short sentence, then finish with done \"ok\".",
    kb_path: kb_shown,
    offline_fake: true,
    output: "Welcome to kb (Klein Bottle).\n\n" +
    "- The UI is built with MoUI + Skia and runs on Windows, macOS and Linux.\n" +
    "- Only DeepSeek and the offline fake provider are enabled in kb.\n" +
    "- This panel runs `kb run` in dry-run mode: it never injects mouse or keyboard input.\n" +
    "- Keep the offline demo checked to use fake:demo (no API key, no cost).\n",
    last_exit: 0,
    last_status: "Ready",
    refresh_tick: 0,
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
    return with_model(
      model,
      output="kb CLI not found.\n\nBuild the CLI first (moon build src/cmd/main) or set KB_CLI / the CLI path field.\n",
      last_exit=127,
      last_status="kb CLI missing",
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
  with_model(
    model,
    kb_path=kb,
    output=body,
    last_exit=code,
    last_status=if code == 0 { "Run finished" } else { "Run failed" },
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
  }
}

///|
fn draw_logo(ctx : @paint.PaintContext, rect : @core.Rect) -> Unit {
  let ox = rect.origin.x
  let oy = rect.origin.y
  let w = rect.size.width
  let h = rect.size.height
  let bg_rect = @core.Rect::new(x=ox, y=oy, width=w, height=h)
  let bg = @core.Brush::linear_gradient(
    start=@core.Point::new(x=ox, y=oy),
    end=@core.Point::new(x=ox + w, y=oy + h),
    start_color=@core.Color::rgba(r=0.16, g=0.27, b=0.50),
    end_color=@core.Color::rgba(r=0.06, g=0.10, b=0.22),
  )
  @paint.fill_rounded_rect(
    ctx,
    @core.RoundedRect::new(rect=bg_rect, radius=24.0),
    bg,
  )
  // A Klein-bottle / figure-eight loop drawn with cubic Béziers.
  let p = fn(x : Double, y : Double) {
    @core.Point::new(x=ox + w * x, y=oy + h * y)
  }
  let verbs : Array[@core.PathVerb] = [
    @core.PathVerb::MoveTo(p(0.22, 0.52)),
    @core.PathVerb::CubicTo(p(0.22, 0.24), p(0.43, 0.20), p(0.50, 0.50)),
    @core.PathVerb::CubicTo(p(0.57, 0.78), p(0.78, 0.74), p(0.78, 0.48)),
    @core.PathVerb::CubicTo(p(0.78, 0.24), p(0.60, 0.20), p(0.50, 0.36)),
    @core.PathVerb::CubicTo(p(0.40, 0.52), p(0.28, 0.62), p(0.20, 0.56)),
  ]
  let klein_loop = @core.PathSpec::new(
    verbs~,
    stroke=Some(@core.Brush::solid(@core.Color::rgba(r=1.0, g=0.83, b=0.40))),
    stroke_width=7.0,
    stroke_cap=Some(@core.StrokeCap::Round),
    stroke_join=Some(@core.StrokeJoin::Round),
  )
  @paint.draw_path(ctx, klein_loop)
  @paint.fill_rounded_rect(
    ctx,
    @core.RoundedRect::new(
      rect=@core.Rect::new(
        x=ox + w * 0.69,
        y=oy + h * 0.70,
        width=w * 0.15,
        height=h * 0.15,
      ),
      radius=w * 0.075,
    ),
    @core.Brush::solid(@core.Color::rgba(r=0.98, g=0.45, b=0.34)),
  )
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
pub fn view(model : Model) -> @moui.View[Msg] {
  let provider = configured_provider()
  let allowed = provider_allowed(provider)
  let has_key = key_present()
  let platform = platform_label()
  let runs_dir = runs_dir_label()
  let kb_found = !model.kb_path.is_empty()
  let _ = model.refresh_tick

  let logo : @moui.View[Msg] = @views.canvas(
    measure=fn(_c) { @core.Size::new(width=104.0, height=104.0) },
    draw=fn(ctx, rect) { draw_logo(ctx, rect) },
    semantics_label="kb Klein Bottle logo",
  )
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
        "Provider lock: DeepSeek + fake only",
        tone=@views.BadgeTone::Success,
      ),
      @views.badge(
        "Dry-run only from this panel",
        tone=@views.BadgeTone::Warning,
      ),
      @views.badge("Platform: " + platform, tone=@views.BadgeTone::Neutral),
      @views.badge("v0.1.1", tone=@views.BadgeTone::Accent),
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
          lines=14,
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
    [header, badges, status_card, task_card, output_card, footer],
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
