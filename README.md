# kb (Klein Bottle)

<p align="center"><img src="assets/kb-logo.png" width="108" alt="kb Klein Bottle logo"></p>

> 未知没有边界，探索永无止境。

`kb` 是用 [MoonBit](https://docs.moonbitlang.cn/) 重写的 [Freefall](../freefall) 智能体核心。
它保留了 Freefall 最有辨识度的设计：**一行一条命令、边流式输出边执行、所有动作先过安全门、本地 JSONL 计时日志、instant 命令跳过模型**。

## 最重要的约束：只允许 DeepSeek

为了避免意外产生其他 LLM API 的超额费用，`kb` 在代码层面只保留两个 provider：

| 启用 | 说明 |
|---|---|
| `deepseek:<model>` | 默认 `deepseek:deepseek-flash`，使用 `DEEPSEEK_API_KEY`。仅调用 DeepSeek Chat Completions（流式 SSE）。 |
| `fake:demo` / `fake:<name>` | 完全离线的脚本 provider，不联网、不需要 key。用于演示和测试。 |

**禁用**：OpenAI、Anthropic/Claude、Gemini/Google、OpenRouter、Vercel AI Gateway、ChatGPT/Codex、Ollama、LM Studio、vLLM、OpenAI-compatible、OpenAI Realtime、Gemini Live、Gemini Computer Use，以及所有远程 decider（`openai:*`、`gemini-decision`、`structured:*`、`jev` 等）。

封锁在任何网络请求或遥测写入之前生效：传入被禁用的 `--provider` 或 `--decider` 会直接以退出码 2 结束，并打印明确原因。环境变量 `KB_PROVIDER` / `FREEFALL_PROVIDER` 同样受此限制。`kb doctor` 会展示当前封锁状态。

## 当前实现范围

已实现（MoonBit 核心 + 社区库 `justjavac/screenshots`、`mizchi/image`、`justjavac/ffi` 与官方 `moonbitlang/async`）：

- **命令语法**：`move / click / double / drag / scroll / type / press / hold / release / wait / inspect / say / done / note / task / open / point / copy`、别名、项目符号/编号/反引号/代码块/智能引号/函数调用写法 `click(10, 20, right, x2)`。
- **流式解析**：`LineParser` 在文本流到达时立刻切出完整命令行；`StreamGuard` 去重、乱序重排、重启检测与分歧熔断。
- **DeepSeek 0–1000 网格**：DeepSeek 使用 `norm1000` 坐标空间，解析时在网格上校验后转换成截图像素并重写命令行。
- **DeepSeek 流式客户端**：`https://api.deepseek.com/chat/completions`，`stream: true`、`thinking: {"type":"disabled"}`、`temperature: 0.2`、`stream_options.include_usage`；支持图片帧 `image_url`（data URL）；错误信息在输出前擦除 API key 与 `sk-...` 形态 token。
- **即时命令**：`scroll down 2`、`scroll down a page`、`next tab`、`zoom in`、`press cmd+t`、`click`、`double click`、`right click`、`type hello`、`open Safari`、`open github.com/trending`、`again`、`a little more`、浏览器内 `find / back / forward / reload / new tab`、`undo` 等，不调用模型直接进入同一套安全门与执行器。
- **安全门**：
  - 规则拒绝：危险 shell 文本（`rm -rf`、`sudo`、`curl ... | sh`、PowerShell 编码命令等）、关闭检查后启动另一个 agent。
  - 组合键确认：删除类、退出/关闭类、发送类、Windows 危险系统快捷键。
  - 风险启发式：多语言高风险词（发送、删除、购买、支付、密码、发布、转账等）、阈值默认 `0.6`、按 Return/Space 或含空格输入时「焦点未知」保底确认。
  - `--no-confirm` 关闭普通确认，但退出/关闭快捷键仍然确认；`deny` 规则永远生效。
- **Dry-run 执行器**：把命令翻译成 OS 事件（`mouse_move`、`mouse_down/up`、`scroll`、`key_down/up`、`unicode`、`sleep`）打印出来，**不注入任何输入**。结束时自动释放仍按住的键/鼠标。
- **多轮循环**：反馈、已确认命令、任务/笔记、held 状态进入下一轮上下文；`done` 结束、仅 `say` 结束为 `asked`、超过 `max-turns` 为 `max_turns`、超时为 `timeout`；可重试的 429/5xx/网络 blip 自动重试一次。
- **本地计时日志与回放**：每轮/每条命令记录 observation / transport / inference / line / dispatch 等时钟到 `runs/<session>.jsonl`，`kb replay` 打印事件与计时表。
- **`kb doctor`**：检查 provider 封锁、DeepSeek key 是否设置（只显示变量名，不显示值）、base URL、平台、运行目录；`--ping` 发送一个极小的 DeepSeek 请求验证 key 与网络。
- **可选截图输入**：`--image FILE` 读取 JPEG/PNG 真实宽高并作为每轮图片附给 DeepSeek（也可用 `KB_IMAGE`）。未提供时使用 `--viewport WxH` 虚拟屏幕（默认 1280×720）。
- **真实屏幕捕获（社区库）**：`--capture` 每轮调用 `justjavac/screenshots`（Windows GDI BitBlt / macOS CoreGraphics / Linux X11）抓取整个虚拟桌面到临时 PNG，再用 `mizchi/image` 纯 MoonBit 解码 PNG、按 `--max-edge`（默认 1280）双线性缩放、按 `--jpeg-quality`（默认 70）编码 JPEG，删除临时文件后作为 data URL 发给规划模型。`--live` 会自动开启捕获。
- **真实鼠标键盘注入（自实现 C FFI，Windows）**：`--live` 经交互确认（输入 `yes`，或 `--yes-live` 跳过）后，通过 `src/native_live.c` 调用 Win32 `SetCursorPos` / `SendInput` 执行移动、点击（左/右/中）、双击、拖拽、滚轮、组合键、Unicode 文本等；每条命令仍逐条经过安全门与风险确认，结束时释放仍按住的键和鼠标。`GetAsyncKeyState` 轮询实现 Esc 两次终止（每个事件前及等待期间每 50ms 检查）。
- **实时语音与 Skydive 风格 Computer Use（0.3.0，Windows 优先）**：`kb-agent` 常驻会话进程（NDJSON stdio）、本地 `kb-voice`（Windows SAPI 中文离线识别，partial + final + 音量）、置顶点击穿透且不进入截图的 Companion Overlay、实时状态 Logo 流转、语音/打字同一会话、任务中改口（steering）、barge-in 打断、真实键鼠接管暂停、5 秒确认倒计时、`Ctrl+Shift+Space` 麦克风热键、`Esc×2`/托盘 Stop。详见 [`docs/REALTIME.md`](docs/REALTIME.md)。

**尚未移植 / 本构建明确不提供**（与 Freefall / Skydive 的差距）：

- macOS Swift 应用、Windows/Linux Rust 客户端、多显示器/单窗口选择、`--exclude-app` 隐藏应用捕获（当前捕获整个虚拟桌面，坐标按虚拟桌面线性映射）。
- 实时层目前是 **Windows 优先**：`kb-agent` 子进程桥、`kb-voice` 和 Companion Overlay 的 POSIX 实现尚未接入（macOS/Linux 仍可构建主窗口、使用旧版 Task/Run dry-run CLI 与状态 Logo 预览）；TTS 协议已留在 helper 中但尚未接入 UI 策略；DeepSeek 只提供文本/视觉 Chat API，不是 Skydive 的原生音视频实时流；"边说边投机输入并回退修正"尚未实现（partial 目前只做实时字幕和控制词观察）。
- MCP server、WebSocket brain server（`serve`）、Guide 圈画标注工具（Overlay 目前显示状态/字幕/音量条/确认提示）、辅助功能元素表（`#N` 行会按 Freefall 规则被拒绝并提示用坐标）、应用记忆/例程/更新器/模型目录、Background 模式。
- 真实输入注入目前**仅 Windows**：macOS/Linux 上 `native_live.c` 是返回错误的 stub，`--live` 会报告错误且不注入。`inspect`/`copy` 仍返回不支持；`open` 在 live 下仅支持通过 ShellExecute 打开 URL/应用名。
- 用户接管依赖全局低级键鼠钩子（Windows 已实现，忽略 kb 自身注入事件和 kb 窗口内输入）；Esc 两次由 UI 轮询检测，不是系统级热键。
- 远程安全判定模型：仅保留 Freefall 的**离线 local 启发式**，因此也天然满足「不调用其他 LLM API」。
- 任务列表目前保存在内存中（不落 SQLite）；`runs/` 中的 JSONL 计时日志保持本地。

## 跨平台桌面 UI（MoUI + Skia）

`ui/` 是一个独立的 MoonBit 模块（`retfings/kb_ui`），用社区项目 **MoUI 0.11.2 + Skia** 实现一套代码运行在 **Windows / macOS / Linux** 的原生桌面面板（详见 [`ui/README.md`](ui/README.md)）：

- **实时语音 & Computer Use 面板（Skydive-style）**：`kb-ui` 启动 `kb-agent` 和 `kb-voice` 子进程（stdio NDJSON），提供 Talk / Stop listening（`Ctrl+Shift+Space`）、Pause / Resume、Stop（`Esc×2`）、实时打字发送、Live control 开关、实时字幕、确认倒计时（Approve / Cancel）、活动日志；默认 dry-run/offline fake，开启 Live control 后经安全门执行真实输入
- **Companion Overlay**：屏幕顶部居中置顶、点击穿透、不进截图的状态卡片（状态 Logo + 标题 + 字幕 + 聆听音量条 + 热键提示），随真实事件在 Idle / Listening / Thinking / Working / Paused / Done / Can't find Search 间切换
- **状态 Logo（参考 Skydive）**：Idle / Listening / Thinking / Working / Paused / Can't find Search / Done 七种状态图标（MoUI Canvas 矢量绘制，同时导出 `assets/states/kb-*.svg/png/ico`）；运行结束会切到 Done 或 Can't find Search，其余状态可在界面里点击 `Use` 预览并设为当前状态
- **系统托盘小图标（Windows）**：通知区域显示 kb 图标（`Shell_NotifyIconW`），可设置“跟随状态”或“经典 Klein Bottle logo”或隐藏；左键把 kb 窗口带到前台，右键菜单 Open kb / Talk·Mute / Pause·Resume / Stop task / Exit；关闭窗口默认隐藏到托盘继续运行（托盘菜单 Exit 才真正退出）；可勾选 “Start kb when Windows starts” 写入当前用户开机启动项，登录后自动显示托盘图标；设置保存到 `%LOCALAPPDATA%\kb\ui-settings.txt`
- 经典 Klein Bottle **logo**（`assets/kb-logo.svg` / `kb-logo.png`）+ 应用图标 `assets/kb.ico` / `assets/kb-tray.png`
- Provider 封锁状态、`DEEPSEEK_API_KEY` 是否设置（不显示值）、平台、runs 目录、kb CLI 路径
- 旧版任务输入框 + "Run dry-run" 仍保留：默认 Offline demo（`fake:demo`），取消勾选后调用 DeepSeek；输出区显示日志、计时表与退出码
- 实时面板默认 dry-run；勾选 `Live control (real input)` 才会注入真实输入（仅 Windows），并受安全门、确认倒计时和 `Esc×2`/Stop 保护
- 独立模块，不影响根 `kb` CLI 的构建与测试

```powershell
# 在仓库根目录先构建 CLI
moon build --release
# Windows
.\ui\scripts\run_windows.ps1
```

```sh
# macOS / Linux
sh ui/scripts/run_macos.sh
sh ui/scripts/run_linux.sh
```

> 为什么最终选 MoUI？调研时实测：`NoahLiu/native-gui@0.3.4` 在当前 MSVC 下缺 C 符号无法编译，`lepus-apps/lepus@0.2.5` 依赖旧版 `moon.mod.json` 无法安装，`justjavac/webview` 缺少 Linux 动态库；MoUI 0.11.2 的 `windows_skia` 在本机可直接构建运行，并官方支持 Windows / macOS / Linux / Web。

## 快速开始

安装 MoonBit 工具链（已包含 `moon`），然后：

```powershell
# 在 PowerShell 中
$env:DEEPSEEK_API_KEY = "..."
moon test                      # 29 个测试
moon build --release           # 产物：_build/native/release/build/cmd/main/main.exe
moon run src/cmd/main -- version
```

```bash
# 在 bash 中
export DEEPSEEK_API_KEY=...
moon test
moon run src/cmd/main -- run --text 'Reply with done "ok" and nothing else.' --max-turns 1 --max-tokens 100
```

> 注意：不要把 key 写进文件或提交到仓库。`kb` 不会把 key 写入日志或错误信息。

### 离线演示（不花钱、不联网）

```powershell
moon run src/cmd/main -- run --provider fake:demo --text "hi"
moon run src/cmd/main -- run --provider fake:scripted --fake-script .\my_script.txt --text "two turns"
```

脚本文件用单独一行 `---` 分隔多轮回复（最后一轮会重复），支持 UTF-8 BOM。

### 检查环境

```powershell
moon run src/cmd/main -- doctor
moon run src/cmd/main -- doctor --ping
moon run src/cmd/main -- doctor --ping --ping-spec deepseek:deepseek-flash
```

### 使用 DeepSeek 规划（dry-run）

```powershell
moon run src/cmd/main -- run --provider deepseek:deepseek-flash `
  --text "帮我看看屏幕上有什么，然后点一下中间的按钮" `
  --max-turns 3 --max-tokens 300 --quiet
```

带截图（请求会以 `data:image/...;base64,...` 附在最后一条 user 消息里）：

```powershell
# 固定图片
moon run src/cmd/main -- run --provider deepseek:deepseek-flash --text "..." --image screen.jpg
# 每轮抓取真实屏幕（仍为 dry-run，不注入任何输入）
moon run src/cmd/main -- run --capture --provider deepseek:deepseek-flash --text "..."
```

真实注入（Windows；会先要求输入 `yes`，脚本/测试可加 `--yes-live`）：

```powershell
moon run src/cmd/main -- run --live --provider deepseek:deepseek-flash --text "打开设置并关闭蓝牙"
```

自定义 base URL（例如代理/兼容网关，仍然只会走 DeepSeek 格式）：

```powershell
$env:KB_DEEPSEEK_BASE_URL = "https://api.deepseek.com"
```

### 即时命令 / 解析器 / 回放

```powershell
moon run src/cmd/main -- instant "scroll down 2"
moon run src/cmd/main -- instant "open github.com/trending"
moon run src/cmd/main -- parse "click(10, 20, right, x2)"
moon run src/cmd/main -- parse "press cmd+shift+t" --space pixels
moon run src/cmd/main -- replay runs/            # 目录中最新的 jsonl
moon run src/cmd/main -- replay runs/kb-xxx.jsonl
```

`run --text "scroll down"` 会先在客户端命中 instant 命令，直接打印 `instant: scroll ...`，然后仍通过安全门与 dry-run 执行器运行（provider 显示为 `fake:instant`，不会调用模型）。`click` 这类依赖指针的即时命令在没有指针信息时会报错并返回 1，而不是擅自猜测位置。

### 退出码

| 命令 | 0 | 1 | 2 |
|---|---|---|---|
| `run` | `done` / `asked` / `max_turns` | 模型错误、超时、被安全门终止的 `stopped` 等 | 参数/配置错误、provider 或 decider 被禁用、`--live` 未确认、无 `--text` |
| `doctor` | 配置与检查通过（`--ping` 全部成功） | 存在问题或 ping 失败 | 未知参数 |
| `instant` | 命中并给出命令 | 计划失败（如 `click` 无指针） | 参数错误 |
| `replay` | 完整重放 | 无日志/损坏/未终止的最后一行 | — |

## 环境变量

| 变量 | 作用 |
|---|---|
| `DEEPSEEK_API_KEY` | DeepSeek API key（唯一使用的 key） |
| `KB_DEEPSEEK_BASE_URL` / `DEEPSEEK_BASE_URL` | DeepSeek base URL，默认 `https://api.deepseek.com` |
| `KB_PROVIDER` / `FREEFALL_PROVIDER` | 默认 `deepseek:deepseek-flash`；被禁用的 vendor 会被拒绝 |
| `KB_DECIDER` / `FREEFALL_DECIDER` | 默认 `local`；非本地 decider 会被拒绝 |
| `KB_RUNS_DIR` / `FREEFALL_RUNS_DIR` | JSONL 日志目录，默认 `runs` |
| `KB_PLATFORM` / `FREEFALL_PLATFORM` | `windows`（默认由 `OS` 环境变量推断）/ `macos` / `linux`，影响快捷键确认与提示词 |
| `KB_COORDINATE_SPACE` / `FREEFALL_COORDINATE_SPACE` | `auto`（默认）\| `pixels` \| `norm1000` |
| `KB_MAX_TURNS` / `KB_MAX_TOKENS` / `KB_MAX_SECONDS` | 运行限制默认值（CLI 参数优先） |
| `KB_RISK_THRESHOLD` / `KB_RISK_CHECK` | 安全门阈值（默认 0.6）/ `mutating` \| `off` |
| `KB_NO_CONFIRM`, `KB_QUIET` | 设为 `1` 时生效 |
| `KB_VIEWPORT_WIDTH`, `KB_VIEWPORT_HEIGHT` | 虚拟截图尺寸，默认 1280×720 |
| `KB_CAPTURE` | 设为 `1` 时等同 `--capture` |
| `KB_MAX_EDGE`, `KB_JPEG_QUALITY` | 真实截图缩放长边（默认 1280）与 JPEG 质量（默认 70） |
| `KB_IMAGE` / `KB_SCREENSHOT` | 默认附加图片路径 |
| `KB_FAKE_SCRIPT_FILE`（或 `FREEFALL_FAKE_SCRIPT_FILE`） | 离线脚本 provider 的多轮回复文件 |
| `KB_FAKE_CHUNK_MS`, `KB_FAKE_TTFT_MS`, `KB_FAKE_CHUNK` | 模拟流式分块延迟、首 token 延迟、分块大小 |
| `KB_LANGUAGE` / `FREEFALL_STT_LANGUAGE` | 用户语言提示（写入系统提示词） |

## 社区库与自实现 FFI 的取舍

动手前先检索了 mooncakes 社区（`moon search`）中与 computer-use 相关的包，能用的尽量用社区实现：

| 用途 | 选择 | 许可证 | 说明 |
|---|---|---|---|
| 异步运行时 / HTTP 流式 SSE / 文件 / stdio | `moonbitlang/async@0.22.11`（官方） | Apache-2.0 | DeepSeek SSE 流式读取、JSONL 读写、终端确认输入、异步测试 |
| 真实屏幕捕获 | `justjavac/screenshots@0.1.2` | MIT | `capture_to_file(AllDisplays, path)`：Windows 用 GDI `BitBlt`，macOS 用 CoreGraphics，Linux 用 X11，直接输出 PNG。避免自己重写 GDI/BitBlt 与 PNG 编码 |
| PNG 解码 / 缩放 / JPEG 编码 | `mizchi/image@0.5.0`（依赖 `mizchi/zlib`） | Apache-2.0 | 纯 MoonBit：`decode_image`、`resize(..., Bilinear)`、`encode_jpeg(quality, Yuv420)`，替代 Freefall 的 Pillow 管道 |
| C FFI 字符串转换 | `justjavac/ffi@0.2.6` | MIT | `to_wstr` 生成 UTF-16LE 宽字符串，供截图路径与 live Unicode 文本注入使用 |
| 全局鼠标/键盘注入 | **没有找到合适的社区包 → 自实现 `src/native_live.c`** | MIT | 见下 |

搜索过的关键词包括 `windows`、`win32` FFI、`input`、`mouse`、`keyboard`、`sendinput`、`desktop`、`automation`、`screenshot`、`capture`、`cursor`、`rpa`、`simulate`、`global_hotkey` 等。结果：

- `moonbitstack/moonapp`、`Milky2018/window`、`Nanaloveyuki/orby`、`laplaceliu/tycho_window` 是**窗口/事件循环**库（接收本应用窗口的输入事件），不做系统级输入注入。
- `justjavac/camera`、`moonbit-community/microphone`、`moonbit-community/global_hotkey`、`justjavac/clipboard` 等分别覆盖摄像头、麦克风、全局热键、剪贴板，不提供鼠标键盘注入。
- `eisem/mooninput` 是 Linux evdev/uinput，`sennenki/console`、`tui` 系列是终端输入解析，均不适用于 Windows 桌面控制。
- 因此 live 输入用一层很小的 C FFI（`src/native_live.c`，约 250 行）直接调用 `user32`：`SetCursorPos`（按帧坐标相对虚拟桌面线性映射）、`SendInput`（鼠标左右中键、`MOUSEEVENTF_WHEEL/HWHEEL`、键盘 VK + extended 标志、`KEYEVENTF_UNICODE` 文本）、`GetAsyncKeyState(VK_ESCAPE)` 做双击 Esc 终止轮询、`GetSystemMetrics` 取虚拟屏幕尺寸。MoonBit 侧 `src/live.mbt` 负责 key 名到 VK 码的映射、逐事件调用和错误处理。
- 其他已发现、适合后续补齐 Freefall 功能的社区库（本轮未引入）：`colmugx/mcp`（MCP server/client）、`moonbitstack/moonhttp` / `moonfetch`（WebSocket/HTTP server）、`moonbit-community/toml`（`freefall.toml` 配置）、`mizchi/sqlite`（持久化任务）、`moonbit-community/global_hotkey`（全局快捷键）、`gmlewis/image` / `shunge/image`（备选图像解码）。

## 架构

MoonBit 侧只有一个库包 `retfings/kb`（`src/`）和一个可执行包 `src/cmd/main`：

```
moon.mod                     模块定义（retfings/kb；依赖 moonbitlang/async、justjavac/screenshots、
                             mizchi/image、justjavac/ffi）
src/
  types.mbt                  Message / Frame / Command / Verdict / Parsed
  keys.mbt                   key 规范化与组合键解析
  strutil.mbt                字符串、数字、引号、空白处理
  links.mbt                  instant_link / link_error
  tlds_data.mbt              IANA 根域 TLD 全量列表（与 freefall/tlds.py 一致）
  commands.mbt               行命令语法、LineParser、0-1000 网格换算
  stream_guard.mbt           流式去重/乱序/重启/分歧保护
  instant.mbt                即时命令匹配与规划
  risk.mbt                   离线风险启发式（多语言词表）
  gate.mbt                   安全门：规则、组合键、阈值、确认状态、typed line
  events.mbt                 命令 -> OS 事件（dry-run 与 live 共享）
  capture.mbt                真实截图 -> PNG -> 缩放 -> JPEG -> Frame（社区库）
  live.mbt                   事件 -> 真实输入（自实现 Win32 C FFI 的 MoonBit 封装）
  native_live.c              user32 FFI stub（SetCursorPos / SendInput / GetAsyncKeyState）
  prompt.mbt                 系统提示词与每轮上下文
  providers.mbt              provider 抽象、DeepSeek SSE、fake、base64、脱敏
  config.mbt                 配置加载、provider/decider 封锁
  telemetry.mbt              会话时钟、ActionTiming、JSONL、计时表
  brain.mbt                  多轮规划循环、任务/笔记/反馈、安全门与执行
  ops.mbt                    replay、doctor 文案
  *_wbtest.mbt               单元测试与异步集成测试
  cmd/main/main.mbt          CLI：run / doctor / replay / instant / parse / providers / version
  cmd/agent/main.mbt         常驻实时会话进程 kb-agent（NDJSON stdio）
ui/                          MoUI + Skia 跨平台桌面面板（独立模块 retfings/kb_ui）
  app/                       Model/Msg/view、logo Canvas、native_runner.c、native_tray.c、native_agent.c、native_overlay.c
  windows_skia/ macos_skia/ linux_skia/   三平台入口
  scripts/                   run_windows.ps1 / run_macos.sh / run_linux.sh
tools/voice/                 kb-voice.exe：本地 Windows SAPI 语音 helper（VoiceHelper.cs、build-voice.ps1、test-voice.ps1）
docs/REALTIME.md             实时语音/Computer Use 架构、协议与限制
scripts/agent_smoke.py       kb-agent 协议冒烟测试
assets/
  kb-logo.svg / kb-logo.png / kb-tray.png   Klein Bottle logo 与托盘图标
```

## 设计要点

- **逐行即执行**：`provider_stream` 通过异步回调把每个文本增量交给 `StreamGuard` → `LineParser`，完整命令行立即进入安全门和执行器，不等整段回复结束。
- **单轮命令计数与计时**：每条命令记录 `line_start/line_done/dispatched` 等会话时钟，写入 JSONL；`replay` 还原 `turn`、`turn_done`、`run_done` 与计时表。
- **DeepSeek 细节对齐 Freefall**：`coordinate_space = norm1000`，系统提示词改为 0–1000 网格说明；请求关闭 thinking 避免首条命令被延迟/耗尽 `max_tokens`。
- **错误可读**：4xx/5xx 会解析 JSON 错误并带上状态码与 `Retry-After`（若有）；429/5xx/网络类 blip 在本轮尚无命令执行时重试一次；401/403 给出重新设置 key 的提示；错误消息绝不包含 key 明文。
- **不假装能做的事**：非 Windows 上 live stub 返回错误并如实报告；`inspect/copy`、live 下的 `open` 明确返回当前构建不支持；元素行 `#N` 明确拒绝并让模型回到坐标。

## 测试

```powershell
moon test
```

当前 29 个测试覆盖：命令解析/拒绝/围栏/norm1000、StreamGuard、即时命令与 URL 规则、风险词与安全门（含删除/关闭/发送组合键、多语言风险词、确认关闭后仍确认关闭快捷键、held 状态）、provider 与 decider 封锁、base64/base URL/脱敏、DeepSeek 请求体（网格、thinking disabled、图片 data URL、max_tokens）、fake 脚本多轮与 BOM、Windows VK 映射，blip 重试提示，以及 4 个异步 brain 集成测试（demo 全流程与 JSONL、危险输入拒绝后继续、`asked` 提前结束、确认判定与 `max_turns`）。

UI 另有 2 个测试（`cd ui && moon test app --target native`：C runner 真调用 kb CLI 跑通 fake:demo、Model 更新）。

实时层冒烟测试（不联网、dry-run）：

```powershell
python scripts\agent_smoke.py
powershell -NoProfile -ExecutionPolicy Bypass -File tools\voice\test-voice.ps1
```

`agent_smoke.py` 覆盖配置、中文快捷指令、听写输入不误确认、`press alt+f4` 确认流、fake planner 完整 demo；`test-voice.ps1` 用系统 Huihui TTS 合成“向下滚动”再喂给本地 SAPI 识别器验证中文 final 结果。

真实 DeepSeek 路径已通过 `doctor --ping` 与一次流式 `run`（`say` + `done`）人工验证；测试套件本身不访问网络、不花费额度。`--capture` 已在本机 Windows 上验证真实抓屏 -> 缩放 -> JPEG（`fake:demo`，不向模型发送）；`--live --yes-live` 用仅含 `done` 的脚本验证了 live 模式与拒绝未确认的启动，没有在自动化测试中注入真实鼠标键盘以免干扰桌面。

## Windows 安装包（MSI）

`packaging/windows/` 提供 WiX Toolset 5 打包脚本，生成 **每用户安装** 的 x64 MSI（无需管理员权限，安装到 `%LOCALAPPDATA%\Programs\kb`）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\build-msi.ps1 -Version 0.3.0
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\check-msi.ps1 -Msi packaging\windows\out\kb-0.3.0-x64.msi
```

产物：`packaging/windows/out/kb-0.3.0-x64.msi`（约 10 MB）。

- 安装内容：`kb.exe`（CLI）、`kb-agent.exe`（实时会话进程）、`kb-ui.exe`（MoUI + Skia 面板 + Overlay + 托盘）、`kb-voice.exe`（本地 Windows SAPI 语音 helper）、`icudtl.dat`、`assets/`（经典 logo、状态 logo PNG/ICO/SVG、`kb.ico`）、`LICENSE.txt`、`README.md`、`UI-README.md`
- 安装行为：写入 `%LOCALAPPDATA%\Programs\kb`，创建**桌面快捷方式**和**开始菜单快捷方式** **kb (Klein Bottle)**（都带 Klein Bottle 图标），并把安装目录追加到当前用户 `PATH`（新终端可直接运行 `kb`）；控制面板/应用列表显示 `kb (Klein Bottle)` 和产品图标
- 界面安装向导：WiX `WixUI_Minimal`（欢迎、MIT 许可、进度、完成页）；重复安装新版本会触发 MajorUpgrade
- MSI **未做代码签名**（没有签名证书）；SmartScreen 可能提示未知发布者
- 卸载：设置 > 应用 > 已安装的应用 > `kb (Klein Bottle)`，或 `msiexec /x kb-0.3.0-x64.msi`
- 已验证：`msiexec /i` 静默安装成功；从其他工作目录启动已安装的 `kb-ui.exe` 能自动找到同目录 `kb.exe` 并成功运行 `fake:demo`；开始菜单快捷方式与用户 `PATH` 生效；`msiexec /x` 卸载后文件、快捷方式、PATH 均清理干净

## 许可与致谢

MIT。逻辑大量移植自 [Freefall](https://github.com/walidboulanouar/freefall)（Copyright (c) 2026 Freefall contributors），保留其 MIT 许可证声明，见 [LICENSE](LICENSE)。
