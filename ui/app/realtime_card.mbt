///|
fn realtime_card(model : Model) -> @moui.View[Msg] {
  let rt = model.rt
  let state_badge = @views.badge(
    "State: " + state_label(rt.state),
    tone=state_tone(rt.state),
  )
  let agent_badge = @views.badge(
    rt.agent_status,
    tone=if rt.agent_ok {
      @views.BadgeTone::Success
    } else {
      @views.BadgeTone::Warning
    },
  )
  let voice_badge = @views.badge(
    if rt.listening {
      "Mic: listening"
    } else if rt.voice_ok {
      "Mic: ready"
    } else {
      "Mic: offline"
    },
    tone=if rt.listening {
      @views.BadgeTone::Accent
    } else if rt.voice_ok {
      @views.BadgeTone::Success
    } else {
      @views.BadgeTone::Neutral
    },
  )
  let mode_badge = @views.badge(
    if rt.live {
      "LIVE · real input"
    } else {
      "dry-run"
    },
    tone=if rt.live {
      @views.BadgeTone::Danger
    } else {
      @views.BadgeTone::Warning
    },
  )
  let provider_badge = @views.badge(
    "Realtime model: " + rt.provider,
    tone=@views.BadgeTone::Neutral,
  )
  let talk_label = if rt.listening {
    "Stop listening (Ctrl+Shift+Space)"
  } else {
    "Talk (Ctrl+Shift+Space)"
  }
  let talk_variant = variant_if(!rt.listening)
  let you_text = if !rt.transcript_partial.is_empty() {
    "You (partial): " + rt.transcript_partial
  } else if !rt.transcript_final.is_empty() {
    "You: " + rt.transcript_final
  } else {
    "You: —"
  }
  let kb_text = if !rt.say_text.is_empty() {
    "kb: " + rt.say_text
  } else if !rt.caption.is_empty() {
    "kb: " + rt.caption
  } else {
    "kb: —"
  }
  let status_line = rt.voice_status +
    "  |  " +
    rt.agent_status +
    "  |  " +
    hotkey_status_ref.val
  let children : Array[@moui.View[Msg]] = [
    left_title("Realtime voice & computer use (Skydive-style)"),
    left_caption(
      "Press Talk or Ctrl+Shift+Space and speak, or type below. kb streams Idle → Listening → Thinking → Working → Done, accepts mid-task steering, pauses when you move the mouse or type outside kb (user takeover), and stops on Esc×2. Voice capture/ASR is local (Windows SAPI zh-CN). Realtime planning auto-selects a model whose API key is present (deepseek / qwen / doubao / zhipu / moonshot / openai / gemini / realtime vendors), falls back to fake:demo without keys, and captures the screen for planning while input stays dry-run unless Live control is on. Edit Model and click Apply model to switch provider:model.",
      800.0, true,
    ),
    @views.wrap(
      [state_badge, agent_badge, voice_badge, mode_badge, provider_badge],
      width=800.0,
      spacing=8.0,
      row_spacing=8.0,
    ),
    @views.row(
      [
        left_caption("Model", 46.0, false),
        @views.text_field(
          rt.provider_input,
          on_input=fn(s) { SetProviderInput(s) },
          placeholder="vendor:model e.g. deepseek:deepseek-flash / qwen-realtime:qwen3.8-omni-flash-realtime / gemini-3.8-live / openai-live:gpt-live-1.2 / grok-voice:grok-voice-3.0 / fake:demo",
          variant=@views.TextFieldVariant::Plain,
          width=620.0,
        ),
        @views.button(
          "Apply model",
          on_click=ApplyProvider,
          variant=@views.ButtonVariant::Outline,
        ),
      ],
      spacing=8.0,
    ),
    @views.row(
      [
        @views.button(talk_label, on_click=ToggleVoice, variant=talk_variant),
        @views.button(
          if rt.state == Paused {
            "Resume"
          } else {
            "Pause"
          },
          on_click=PauseResume,
          variant=@views.ButtonVariant::Outline,
        ),
        @views.button(
          "Stop (Esc×2)",
          on_click=StopAll,
          variant=@views.ButtonVariant::Outline,
        ),
        @views.checkbox("Live control (real input)", checked=rt.live, on_change=fn(
          v,
        ) {
          ToggleLive(v)
        }),
      ],
      spacing=10.0,
    ),
    @views.row(
      [
        @views.text_field(
          rt.rt_input,
          on_input=fn(s) { SetRealtimeInput(s) },
          placeholder="Speak or type: 向下滚动 / 打开 github.com/trending / 你好 / press alt+f4",
          variant=@views.TextFieldVariant::Plain,
          width=650.0,
        ),
        @views.button(
          "Send",
          on_click=SendRealtimeInput,
          variant=@views.ButtonVariant::Primary,
        ),
      ],
      spacing=10.0,
    ),
    left_text(you_text, 800.0, true),
    left_text(kb_text, 800.0, true),
    left_caption(status_line, 800.0, true),
  ]
  if !rt.takeover_note.is_empty() {
    children.push(left_text("! " + rt.takeover_note, 800.0, true))
  }
  if !rt.agent_error.is_empty() || !rt.voice_error.is_empty() {
    children.push(@views.divider())
    children.push(left_title("Error / 诊断"))
    if !rt.agent_error.is_empty() {
      children.push(left_text("Agent: " + rt.agent_error, 800.0, true))
    }
    if !rt.voice_error.is_empty() {
      children.push(left_text("Voice: " + rt.voice_error, 800.0, true))
    }
    if !rt.error_hint.is_empty() {
      children.push(left_text("建议: " + rt.error_hint, 800.0, true))
    }
    children.push(
      @views.row(
        [
          @views.button(
            "Copy diagnostics",
            on_click=CopyDiagnostics,
            variant=@views.ButtonVariant::Outline,
          ),
          @views.button(
            "Dismiss",
            on_click=DismissError,
            variant=@views.ButtonVariant::Ghost,
          ),
          left_caption(
            if rt.log_path.is_empty() {
              "日志: 尚未连接 kb-agent"
            } else {
              "日志: " + rt.log_path
            },
            420.0,
            true,
          ),
        ],
        spacing=10.0,
      ),
    )
  }
  if rt.confirm_active {
    let secs = ((rt.confirm_ticks + 19) / 20).to_string()
    children.push(@views.divider())
    children.push(
      left_text(
        "确认请求 (" +
        secs +
        "s): " +
        rt.confirm_line +
        "  —  " +
        rt.confirm_reason,
        800.0,
        true,
      ),
    )
    children.push(
      @views.row(
        [
          @views.button(
            "Approve",
            on_click=ConfirmApprove(true),
            variant=@views.ButtonVariant::Primary,
          ),
          @views.button(
            "Cancel",
            on_click=ConfirmApprove(false),
            variant=@views.ButtonVariant::Outline,
          ),
          left_caption(
            "也可直接说“确认” / “取消”", 400.0, false,
          ),
        ],
        spacing=10.0,
      ),
    )
  }
  children.push(@views.divider())
  children.push(
    left_caption(
      if rt.log_path.is_empty() {
        "Activity log (JSONL agent log path becomes available when kb-agent is ready)"
      } else {
        "Activity log · local JSONL: " + rt.log_path
      },
      800.0,
      true,
    ),
  )
  children.push(
    @views.text_area(
      rt.log_text,
      on_input=fn(_s) { Noop },
      lines=7,
      variant=@views.TextFieldVariant::Plain,
      width=800.0,
    ),
  )
  @views.card(
    @views.column(children, spacing=8.0, align=@views.CrossAlign::Start),
    width=840.0,
    padding=20.0,
  )
}
