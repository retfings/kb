---
name: kb-e2e-rsi
description: "Run the kb offline E2E/RSI loop: drive the real kb-ui app on Windows (model switch, greeting, state cards, Run dry-run, error diagnostics, close-to-tray/Exit, persisted non-idle startup), score the repeatable benchmark in scripts/e2e_benchmark.py, fix product issues with regression tests, and update README/reports. Use when asked to verify kb end-to-end, run/interpret the E2E benchmark, or iterate on UI/tray/overlay/realtime regressions."
---

# kb E2E / RSI（递归自我改进）工作流

面向 `kb` 仓库（MoonBit CLI + kb-agent/kb-voice + MoUI/Skia 桌面 UI）的可重复端到端验证与迭代流程。默认中文回复。核心原则：**真实启动、真实点击、离线可重复、先修根因再加回归测试、用基准分数验证每轮改进**。

## 何时使用

- 用户要求「跑一遍 E2E / 点一遍 UI / 找产品问题并修复 / RSI / benchmark」。
- 修改了 `ui/app/*`（`views.mbt`、`realtime_card.mbt`、`model.mbt`、`runtime.mbt`、`native_tray.c`、`native_overlay.c`、`native_agent.c`、`settings.mbt`）或 `kb-agent` / `kb-voice` 协议后。
- 打包 MSI 前后需要确认安装版 `kb-ui.exe` 真实可交互、无卡死。

## 硬性约束（避免踩坑）

1. **绝不调用付费模型**：环境中可能存在真实的 `DEEPSEEK_API_KEY`。启动 UI 后先通过 Model 输入框切到 `fake:demo` 再点 Apply model / Send；CLI 检查一律 `--provider fake:demo`。启动时 UI 与 `kb-agent` 只会做 `config` 握手（不发模型请求），不要把真实 provider 用于打字/问候。
2. **先备份并恢复设置**：基准脚本会停止现有 `kb-ui.exe` / `kb-agent.exe` / `kb-voice.exe`，备份并恢复 `%LOCALAPPDATA%\kb\ui-settings.txt`。手动测试后也要恢复/清理该文件，避免把 `state=working` 等残留给用户。
3. **判断「未响应」不要只看 `Get-Process Responding`**：用 `SendMessageTimeoutW(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, ...)` 同时探测主窗口（`MBWWindowClass`）和 Overlay（`KbCompanionOverlayClass`），并确认两者 `GetWindowThreadProcessId` 返回同一线程 id。
4. **主窗口查找用 `FindWindowW("MBWWindowClass", null)`**：`Get-Process kb-ui` 的 `MainWindowHandle/MainWindowTitle` 在 Overlay 可见时会指向 `kb Companion`（`KbCompanionOverlayClass`），不是主窗口。
5. **Win32 窗口只能在主线程创建**：Overlay / 托盘轮询定时器必须挂在主线程拥有消息循环的托盘宿主窗口上（`SetTimer(g_tray_hwnd, ...)` + `WM_TIMER`），不能用 `CreateTimerQueueTimer` 在 timer-queue 工作线程里创建 Overlay（会死锁/无响应）。读取持久化非空闲状态（`state=working`）启动就是该回归的守门检查。
6. **托盘 Exit 必须真退出**：MoUI 的窗口过程会把 `WM_CLOSE` 当作关闭请求并返回 0；`kb-ui` 的托盘子类化在关闭时隐藏到托盘而不是销毁。Exit 必须走 `g_pending_exit` → `kb_tray_poll_events()` 返回 bit 16 → `stop_shell(); @env.exit(0)`；`kb_try_hook_main` 要防止重复子类化（`prev == kb_main_subclass_proc` 时递归挂死）。
7. **布局/文案会影响点击坐标**：基准用固定窗口位置 `(40,40) 1120x880`，按钮坐标是像素锚点。任何 badge/标题/说明文字长度变化都可能换行并整体下移卡片，导致点击落空。改完文案后必须重跑 `python scripts/e2e_benchmark.py --suite ui`，看 `runs/e2e-benchmark/latest.md` 和截图证据，同步更新 `scripts/e2e_benchmark.py` 与本文件的坐标表。保持 badge 文案简短（例如 `Providers: DeepSeek / Qwen / Doubao / Zhipu / Moonshot / OpenAI / Gemini / realtime / fake` 只占两行）。
8. **清理调试代码**：修 bug 时临时加的日志/FFI（如 `kb_dbg_log`）提交前必须删干净（`git diff` 检查）。

## 基准测试（`scripts/e2e_benchmark.py`）

离线、确定性、满分 100，JSON + Markdown + 截图证据，默认输出到 `runs/e2e-benchmark/`（已在 `.gitignore`）：

```powershell
python scripts\e2e_benchmark.py                  # 全量：CLI 40 分 + UI 60 分（Windows），约 50s
python scripts\e2e_benchmark.py --suite ui       # 只跑 UI E2E（RSI 快速循环），约 36s
python scripts\e2e_benchmark.py --suite cli      # 只跑离线 CLI/契约组
python scripts\e2e_benchmark.py --no-history     # 不写入 history.jsonl
python scripts\e2e_benchmark.py --ui-exe <path> --kb-exe <path>
```

产物：`runs/e2e-benchmark/<UTC>/report.{json,md}`、`<UTC>/shots/*.png`、`latest.{json,md}`、`history.jsonl`（每轮一行分数，用于观察 RSI 曲线）。退出码仅在全部执行项通过（100 分）时为 0。

### 检查项与权重

CLI/契约组（40 分，跨平台）：

| id | 权重 | 验证内容 |
|---|---|---|
| `cli_unit_tests` | 8 | 根目录 `moon test`（当前 32/32） |
| `ui_unit_tests` | 8 | `cd ui && moon test app --target native`（当前 4/4） |
| `agent_smoke` | 8 | `python scripts/agent_smoke.py`（`OK: kb-agent smoke test passed`） |
| `realtime_smoke` | 8 | `python scripts/realtime_smoke.py`（≥10 条 `OK:` 协议路径） |
| `cli_offline_contract` | 8 | `kb version`=0.4.0、`kb run --provider fake:demo --text hi --max-turns 1` 含 `result: done`、`kb instant "scroll down 2"` |

UI E2E 组（60 分，仅 Windows，驱动真实 `kb-ui.exe`）：

| id | 权重 | 验证内容 |
|---|---|---|
| `ui_launch_idle` | 5 | 干净 idle 启动：主窗口响应、Overlay 隐藏、托盘子窗与主窗口同线程、agent log 有 `ready`+`config` |
| `ui_model_switch_fake` | 8 | Model 输入框改为 `fake:demo` → Apply model → agent log `config ok provider=fake:demo` |
| `ui_greeting_roundtrip` | 8 | 输入「你好」→ Send → log 有 `in text` / `transcript final=你好` / `say` / `done`；`ui-settings.txt` 持久化 `state=done`；Overlay 可见、响应、与主窗口同线程 |
| `ui_state_use` | 8 | 状态卡片 Use：Paused → Done → Idle 写回 `ui-settings.txt`；Overlay 随状态显示/隐藏；全程不卡死 |
| `ui_run_dryrun` | 8 | 滚到底→Clear output→Run dry-run：`state=done` 持久化 + 输出区域像素变化（exit 0 渲染）+ 响应 |
| `ui_error_diagnostics` | 8 | Model 填 `bogus:model` → agent log `config ok=false unknown provider`；Error/诊断面板；`Copy diagnostics` 剪贴板含 `kb-ui v0.4.0` / `provider_input=bogus:model` / `unknown provider`；`Dismiss` 正常 |
| `ui_close_tray_exit` | 8 | `WM_CLOSE` 仅隐藏到托盘（进程存活）；托盘右键菜单 Exit 后 `kb-ui/kb-agent/kb-voice` 全部退出 |
| `ui_nonidle_startup` | 7 | 预置 `state=working` 启动：主窗口与 Overlay 均响应且同线程，设置不被冲掉 |

### Windows 自动化细节（当前布局的锚点）

- 进程 DPI-aware（`SetProcessDPIAware()`）；窗口移动到 `(40,40)`、大小 `1120x880`；**屏幕坐标 = 窗口截图坐标 + (40,40)**。截图用 Pillow `ImageGrab.grab(bbox=window_rect)`。
- 窗口类名：主窗口 `MBWWindowClass`（标题 `kb — Klein Bottle`），Overlay `KbCompanionOverlayClass`（`kb Companion`），托盘宿主 `KbTrayHostWindowClass`（隐藏，`kb-ui` 同线程）。
- 顶部视图（启动后位于滚动顶）：
  - Model 输入框：截图 `(300,530)` → 屏幕 `(340,570)`；用剪贴板 `Ctrl+A`/`Ctrl+V` 替换（`WM_CHAR` 可打中文但替换整段更可靠）
  - Apply model：屏幕 `(1017,570)`
  - 实时输入框：屏幕 `(400,687)`（可 `PostMessageW(hwnd, WM_CHAR=0x0102, ord(ch), 1)` 输入中文）；Send：屏幕 `(957,687)`
  - 注意：`(400,687)` 未聚焦到输入框时可能落在 Pause 按钮上（会把状态切到 Paused），坐标错了先看 `01-launch-idle.png` / `02-model-fake.png`。
- 底部视图（滚轮 `-1200` × 10 到底）：Clear output 屏幕 `(945,200)`；Run dry-run 屏幕 `(1060,200)`（避免点到滚动条区域 x>1080）。
- 状态卡片视图：先滚轮 `+1200` × 10 到顶，再滚轮 `-3600` 一次。Use 按钮屏幕坐标：Paused `(715,425)`、Done `(995,446)`、Idle `(154,446)`。
- 错误面板：在顶部改 `bogus:model` 并 Apply 后，滚轮 `-500` 再 `-200`。Copy diagnostics 屏幕 `(185,819)`；Dismiss 屏幕 `(341,819)`。
- 托盘菜单模拟：`SetCursorPos(700,420)` → 向托盘宿主 `PostMessageW(tray, 0x8041, 1, 0x0205)`（`WM_APP+0x41`，wParam=1，lParam=`WM_RBUTTONUP`）→ 等 0.75s → 直接 `SetCursorPos(755,557)` + `mouse_event` 点 Exit（不要先 focus 主窗口，否则菜单会被关掉）。
- 正常关闭：`PostMessageW(main, 0x0010, 0, 0)`（`WM_CLOSE`）应只隐藏主窗口，进程仍存活。
- Agent 日志：`%LOCALAPPDATA%\kb\logs\agent-<pid>.jsonl`（每行 `{"ts","dir":"in|out","msg":{...}}`），基准通过日志断言配置/问候/错误事件；`%LOCALAPPDATA%\kb\ui-settings.txt` 用于断言状态持久化（注意兼容 CRLF，`load_ui_settings` 已 trim）。

### 手动探查助手

`scripts/ui_probe.ps1` 是同一套 Win32 手法的 PowerShell 工具，用于新增/校准基准步骤时探索坐标：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui_probe.ps1 focus
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui_probe.ps1 info
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui_probe.ps1 click -X 340 -Y 570
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui_probe.ps1 replace -Text 'fake:demo'
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui_probe.ps1 scroll -X 600 -Y 500 -Delta -3600
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\ui_probe.ps1 screenshot -Out runs\shot.png
```

## RSI 循环（每轮照做）

1. **运行基准**：`python scripts\e2e_benchmark.py`（快速迭代可先 `--suite ui`），记录分数与失败项 id。
2. **读取证据**：打开 `runs/e2e-benchmark/latest.md`、对应 `<UTC>/report.json` 的 `hint` 与 `shots/*.png`；需要日志聚类时跑 `python scripts\auto_iterate.py` 生成 `runs/iteration_report.md`。
3. **根因修复**：优先修产品代码（线程/定时器/窗口过程/协议/状态持久化/文案耦合），不要为了让测试通过而弱化检查；同步补回归测试（根 `moon test` 或 `ui/app/app_wbtest.mbt`）。
4. **重建与验证**：
   - `moon fmt --check`（或 `moon fmt` 后 `moon check`）
   - `moon test`、`moon build --release`、`moon build src/cmd/agent --target native`
   - `cd ui && moon check --target native && moon test app --target native && moon build --release windows_skia --target native`
   - `python scripts\agent_smoke.py`、`python scripts\realtime_smoke.py`
   - 重新 `python scripts\e2e_benchmark.py`，确认分数回到 100 且 `history.jsonl` 记录改进轨迹。
5. **安装包与文档**：若涉及交付，重建 MSI（`packaging\windows\build-msi.ps1 -Version 0.4.0`）、`check-msi.ps1`、`msiexec /i ... /qn /norestart` 静默重装，再用安装目录的 `kb-ui.exe`/`kb.exe` 跑一遍基准；更新 `README.md` / `ui/README.md` 的测试数量与基准结果；提交并推送。

## 已修复问题速查（供回归定位）

- 托盘右键 Exit 不退出：`WM_CLOSE` 被 MoUI/kb-to-tray 吞掉；改为 `g_pending_exit` + poll flags bit16 → `stop_shell(); @env.exit(0)`；`kb_try_hook_main` 防重复子类化。
- 持久化非空闲状态启动卡死（`kb-ui.exe is not responding`）：`poll_timer_start_ffi` 走 `CreateTimerQueueTimer`，在 timer-queue 线程 `overlay_show_ffi` 创建窗口；改为托盘宿主窗口主线程 `SetTimer`（`kb_tray_poll_timer_start` / `kb_tray_poll_timer_cancel`），`kb_tray_hide` 也确保主线程窗口存在。
- `ui-settings.txt` 为 CRLF 时状态静默回退 Idle：`load_ui_settings` 对 key/value 做 `trim_task`。
- 旧文案与硬编码：UI 顶部/欢迎语/实时卡片仍写「Only DeepSeek / Gemini Live」等旧列表；旧版 Run dry-run 取消 Offline demo 时硬编码 `deepseek:deepseek-flash` 而不跟随 Model 输入框；已改为 `provider_for_agent(model)` 并更新文案（注意保持 badge 文案简短以维持布局）。

## 完成后汇报

- 列出本轮实际跑过的检查与分数（如「全量 13/13，100/100，约 52s；history 84 → 100」）。
- 说明发现的产品问题、根因修复、新增回归测试与截图/报告路径。
- 如更新了 MSI/安装版，附安装与安装版 E2E 验证结果。
