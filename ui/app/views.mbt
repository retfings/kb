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
  let requested = provider_for_agent(model)
  let kb_found = !model.kb_path.is_empty()
  let _ = model.refresh_tick

  let logo : @moui.View[Msg] = state_icon(model.state, 104.0)
  let title_col : @moui.View[Msg] = @views.column(
    [
      left_title("kb  (Klein Bottle)"),
      @views.text("未知没有边界，探索永无止境").caption(),
      @views.text(
        "MoonBit computer-use agent core | multi-provider (DeepSeek / Qwen / OpenAI / Gemini Live / fake) | cross-platform UI (MoUI + Skia)",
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
        "Provider registry: DeepSeek / Qwen / OpenAI / Gemini / Grok / Azure / Doubao / Baidu / Nova / fake",
        tone=@views.BadgeTone::Success,
      ),
      @views.badge(
        if model.rt.live {
          "LIVE control enabled"
        } else {
          "Realtime dry-run default"
        },
        tone=if model.rt.live {
          @views.BadgeTone::Danger
        } else {
          @views.BadgeTone::Warning
        },
      ),
      @views.badge("Platform: " + platform, tone=@views.BadgeTone::Neutral),
      @views.badge("v0.4.0", tone=@views.BadgeTone::Accent),
    ],
    width=840.0,
    spacing=8.0,
    row_spacing=8.0,
  )

  let status_children : Array[@moui.View[Msg]] = [
    left_title("Status"),
    left_text(
      "Provider registry: Chat Completions vendors (deepseek, qwen, doubao, zhipu, moonshot, openai, gemini OpenAI-compatible, openai-compatible via KB_BASE_URL), realtime WebSocket vendors (gemini-live, gemini-3.8-live, openai-realtime, openai-live, qwen-realtime, grok-voice, nova-sonic, azure-voice-live, doubao-realtime, baidu-realtime) and offline fake. Select the realtime model in the Model field above or via KB_PROVIDER; remote deciders remain disabled.",
      800.0, true,
    ),
    left_text(
      "Configured realtime provider: " +
      model.rt.provider +
      "   |   requested: " +
      requested +
      (if provider_has_key(requested) {
        "  [key ready]"
      } else if provider_allowed(requested) {
        "  [key missing]"
      } else {
        "  [unknown provider]"
      }),
      800.0,
      true,
    ),
    left_text(
      "API keys (values hidden): DeepSeek=" +
      key_status(["DEEPSEEK_API_KEY", "KB_DEEPSEEK_API_KEY"]) +
      " · Qwen=" +
      key_status(["DASHSCOPE_API_KEY", "QWEN_API_KEY"]) +
      " · OpenAI=" +
      key_status(["OPENAI_API_KEY"]) +
      " · Gemini=" +
      key_status(["GEMINI_API_KEY", "GOOGLE_API_KEY"]) +
      " · others via KB_API_KEY / vendor env",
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
  let follow_variant = variant_if(model.tray_mode == "state")
  let classic_variant = variant_if(model.tray_mode == "classic")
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
              "Offline demo for legacy Run dry-run (fake:demo | no key | no network | no cost)",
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
    "Cross-platform: MoUI + Skia renderer (Windows / macOS / Linux). Realtime computer use defaults to dry-run; enable Live control to inject real input on Windows with confirmation. Legacy CLI dry-run and replay remain available below.",
    840.0, true,
  )

  let content : @moui.View[Msg] = @views.column(
    [
      header,
      badges,
      realtime_card(model),
      status_card,
      states_card,
      task_card,
      output_card,
      footer,
    ],
    spacing=14.0,
    align=@views.CrossAlign::Start,
  )
  @views.center(
    @views.scroll_view(content, width=860.0, height=660.0, shows_indicator=true),
  )
}

///|
fn variant_if(primary : Bool) -> @views.ButtonVariant {
  if primary {
    @views.ButtonVariant::Primary
  } else {
    @views.ButtonVariant::Outline
  }
}
