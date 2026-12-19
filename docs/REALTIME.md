# Realtime voice & computer use (Skydive-style)

`kb 0.4.0` adds the first realtime slice of the Skydive-style experience:

- a top-center, always-on-top, click-through **Companion overlay** (state logo,
  caption, audio-level rings/bars, hotkey hint), excluded from screen capture
  (`WDA_EXCLUDEFROMCAPTURE`) so the agent never sees its own UI;
- a long-lived **`kb-agent`** session process (NDJSON over stdio) that owns the
  state machine, local quick commands, the streaming DeepSeek/fake planner, the
  safety gate, live input and confirmation flow;
- a local Windows SAPI speech helper **`kb-voice`** (System.Speech, offline,
  zh-CN recognizer by default) with partial hypotheses, final transcripts and
  audio level events;
- live state-logo transitions driven by real events:
  `Idle → Listening → Thinking → Working → Paused → Done / Can't find Search`;
- voice/typing in the same session, mid-task steering, barge-in, user takeover
  pause, confirmation countdown, Stop / Esc×2, system tray controls and
  `Ctrl+Shift+Space` mic toggle.

## Processes

```text
kb-ui.exe (MoUI + Skia + Companion overlay + tray + hooks)
   │  NDJSON stdio
   ├── kb-agent.exe   session state machine + planner + safety + executor
   └── kb-voice.exe   local SAPI speech recognition (Windows)
```

`kb-ui` spawns the helpers hidden with pipes (`ui/app/native_agent.c`); no
network port is opened. Events are polled at 20 Hz through a Windows timer-queue
subscription.

Library reuse: global hotkey uses `justjavac/global_hotkey`, auto-launch uses
`moonbit-community/proton_auto_launch`, clipboard diagnostics uses
`justjavac/clipboard`, and the Windows UI entry uses
`justjavac/windows_subsystem` (no console window). Tray/overlay/low-level input
hooks/SAPI helper remain minimal custom FFI because no fitting MoonBit library
exists or the tray library conflicts with MoUI's event loop; see the survey
table in the root `README.md`.

Provider layer (`kb 0.4.0`): planner/agent can use Chat Completions vendors
through `src/providers_registry.mbt` + `provider_types.mbt` / `chat_provider.mbt`
(deepseek, qwen, doubao, zhipu, moonshot, openai, gemini OpenAI-compatible,
openai-compatible, fake) and
realtime WebSocket vendors through `src/realtime_provider.mbt` plus the
protocol-specific adapter files: `realtime_openai_live.mbt` (openai-live /
GPT-Live-1.2 `/v1/live/sessions`), `realtime_doubao.mbt` (doubao-realtime /
Seed Realtime 1.0 JSON WebSocket), `realtime_baidu.mbt` (baidu-realtime /
`[T]:` / `[E]:[IMG]:` / `[A]:` text-prefix WebSocket). Gemini Live / Gemini 3.8
Live use BidiGenerateContent; OpenAI Realtime, Grok Voice 3.0, Nova 2 Sonic
(via an OpenAI-Realtime-compatible LiteLLM gateway), Azure Voice Live and
Qwen Omni Realtime share the OpenAI-compatible event loop. `kb providers` and
`kb doctor` print the full realtime capability catalog; `kb-agent` config
messages switch providers live; the UI Model field edits `vendor:model` and
Apply model sends config.

Logging and diagnostics: `kb-agent` appends every input/output event as JSONL
to `%LOCALAPPDATA%\kb\logs\agent-<pid>.jsonl` (override `KB_AGENT_LOG`), adds
`hint` + `log_path` to error events, and retries transient model failures up to
twice with backoff. The UI shows an Error/诊断 panel with `Copy diagnostics`;
`scripts/auto_iterate.py` builds `runs/iteration_report.md` from agent logs and
CLI runs for the next fix iteration.

## kb-agent protocol

Input (one JSON object per line on stdin):

| type | fields | meaning |
|---|---|---|
| `config` | `provider?`, `live?`, `platform?`, `confirmations?` | switch provider/live mode; provider lock enforced |
| `text` / `submit` / `steer` | `text` | typed or final voice instruction; if busy acts as steering |
| `partial` | `text` | transcript partial (echoed as `transcript`) |
| `listen.start` / `listen.stop` | — | mic state mirrors |
| `interrupt` | — | barge-in: pause/cancel current task |
| `pause` / `resume` | — | pause and resume |
| `stop` / `cancel` | — | stop task, pending confirm and release held input |
| `confirm` | `id?`, `approve` | answer a confirmation request |
| `ping` | — | health check |
| `shutdown` | — | graceful exit |

Output events:

- `ready`: version, provider, platform, live, protocol
- `config`: `ok`, `error`, provider/live state
- `state`: `state`, `caption`, `seq`, `listening`, `live`, `provider`
- `transcript`: `final` or `partial`
- `say`: on-screen reply text
- `action`: `line`, `status` (`start|ok|denied|rejected|error|killed`), `detail`, `mode`
- `confirm.request` / `confirm.resolved`: interactive approval
- `done`: `summary`
- `error`: readable message

### Local quick path

Before calling a model, `kb-agent` handles:

- Chinese/English control words: 停止/暂停/继续/取消/确认, stop/pause/resume/cancel
- `instant_match` / `instant_plan` commands (`scroll down 2`, `open github.com/...`, ...)
- Chinese quick commands: 向下滚动 / 向上滚动 (with 1-9 / 两 / 三 multipliers),
  输入/打字/键入 `<text>`, 打开 `<url>`, keyboard shortcuts (回车, 删除, 复制, 粘贴,
  撤销, 保存, 新标签页, 关闭标签页, 关闭窗口, 切换窗口, 显示桌面, 静音, 音量 ± ...)
- raw command lines typed directly (`scroll ...`, `press alt+f4`, `type "..."`,
  `done "..."`, ...) — useful for tests and power users
- greetings (你好 / hello) for an offline zero-model demo

Anything else goes to the streaming planner (`DeepSeek` or `fake:demo`) using
`build_context`, `LineParser`, `StreamGuard`, `SafetyGate`, `plan_events` and
`post_live_events`. Each parsed command executes as soon as its line arrives.
Provider streaming runs in a child async task so a new instruction or `stop`
cancels it promptly.

### Confirmation and steering

- Risk assessment starts from `SafetyGate` (rules/deny/dangerous shell/close or
  system combos), but Skydive-style routine clicks and dictation text stay
  fluid: the legacy risk score is re-evaluated against the command plus the
  user's task (not previous `say` text), and plain single-line `type` is allowed
  unless the task/text is risky.
- A needed confirmation emits `confirm.request` and pauses with a **5 second**
  UI countdown (`Approve` / `Cancel`, or say 确认 / 取消). Timeout cancels.
- New text/voice while busy sets steering: the in-flight stream is cancelled
  and the new instruction replaces the task.
- Speech start while thinking/working sends `interrupt` (barge-in) and pauses.
- Real physical mouse movement or keyboard input while working (outside kb's own
  window, injected events ignored) triggers `pause` (user takeover).
- `Esc` twice within 1 second or the tray/UI Stop sends `stop`; Stop also stops
  listening and hides the overlay.

## kb-voice helper

Windows-only local helper compiled with the built-in .NET Framework `csc`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\voice\build-voice.ps1
```

- Uses the installed SAPI desktop recognizer (zh-CN `MS-2052-80-DESK` on this
  machine) with a dictation grammar plus a `kb-commands` grammar for control
  phrases and common commands.
- Emits `ready`, `state`, `speech.start`, `level`, `hypothesis`, `final`,
  `speech.rejected`, `error`.
- Commands: `{"cmd":"start"}`, `{"cmd":"stop"}`, `{"cmd":"speak","text":"..."}`,
  `{"cmd":"shutdown"}`.
- Test hooks: `--wav FILE --once` (or env `KB_VOICE_WAV` + `KB_VOICE_ONCE=1`)
  feeds a WAV file through the same recognition pipeline without a microphone.
  `tools/voice/test-voice.ps1` synthesizes a phrase with Huihui TTS and checks
  the final transcript.
- Requires a Windows speech recognizer and .NET Framework 4.x (both present on
  Windows 10/11 by default; a missing recognizer surfaces as a readable error).

## Controls

| Control | Action |
|---|---|
| `Ctrl+Shift+Space` | toggle local microphone listening (also works from tray/UI Talk) |
| Talk / Stop listening | same as hotkey |
| Pause / Resume | pause and resume the current task |
| Stop / `Esc` ×2 | stop task + listening + hide overlay |
| Tray menu | Open kb / Talk·Mute / Pause·Resume / Stop task / Exit |
| Tray click / window close | show window; close hides to tray while tray icon is enabled |

Overlay hints show the relevant controls and the confirmation countdown.

## Limitations / next steps

- The SAPI helper, process bridge (`native_agent.c` POSIX branch) and companion
  overlay are Windows-first stubs on macOS/Linux for now; those platforms keep
  the main window UI and legacy CLI dry-run/replay, without realtime voice.
- Live input injection remains Windows-only (existing `native_live.c` backend).
- `kb-voice` runs local SAPI recognition; full-duplex microphone PCM streaming
  and model audio playback are not wired yet. The realtime WebSocket providers
  (`gemini-live`, `openai-realtime`, `qwen-realtime`) currently implement the
  planner text+screenshot streaming turn protocol; continuous audio/video
  streaming needs the PCM capture/playback layer (`moon_cpal`/`moon_rodio`).
  Partial hypotheses are shown in the UI; speculative typing with
  reconciliation is not implemented yet.
- TTS is exposed by the helper protocol (`speak`) but not wired into the UI
  policy yet; on-screen captions/overlay are the primary feedback.
- Only the first custom model rate/speculative loop is in place; frame-diff
  continuous vision sampling is still the next milestone.
- Automatic log iteration currently means structured JSONL logs + automatic
  transient-error retries + `scripts/auto_iterate.py` report generation; a fully
  autonomous self-modifying fix loop is intentionally not enabled.
