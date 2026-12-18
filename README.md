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
- **实时语音与 Skydive 风格 Computer Use（0.3.1，Windows 优先）**：`kb-agent` 常驻会话进程（NDJSON stdio）、本地 `kb-voice`（Windows SAPI 中文离线识别，partial + final + 音量）、置顶点击穿透且不进入截图的 Companion Overlay、实时状态 Logo 流转、语音/打字同一会话、任务中改口（steering）、barge-in 打断、真实键鼠接管暂停、5 秒确认倒计时、`Ctrl+Shift+Space` 麦克风热键、`Esc×2`/托盘 Stop。详见 [`docs/REALTIME.md`](docs/REALTIME.md)。

**尚未移植 / 本构建明确不提供**（与 Freefall / Skydive 的差距）：

- macOS Swift 应用、Windows/Linux Rust 客户端、多显示器/单窗口选择、`--exclude-app` 隐藏应用捕获（当前捕获整个虚拟桌面，坐标按虚拟桌面线性映射）。
- 实时层目前是 **Windows 优先**：`kb-agent` 子进程桥、`kb-voice` 和 Companion Overlay 的 POSIX 实现尚未接入（macOS/Linux 仍可构建主窗口、使用旧版 Task/Run dry-run CLI 与状态 Logo 预览）；TTS 协议已留在 helper 中但尚未接入 UI 策略；DeepSeek 只提供文本/视觉 Chat API，不是 Skydive 的原生音视频实时流；"边说边投机输入并回退修正"尚未实现（partial 目前只做实时字幕和控制词观察）。
- MCP server、WebSocket brain server（`serve`）、Guide 圈画标注工具（Overlay 目前显示状态/字幕/音量条/确认提示）、辅助功能元素表（`#N` 行会按 Freefall 规则被拒绝并提示用坐标）、应用记忆/例程/更新器/模型目录、Background 模式。
- 真实输入注入目前**仅 Windows**：macOS/Linux 上 `native_live.c` 是返回错误的 stub，`--live` 会报告错误且不注入。`inspect`/`copy` 仍返回不支持；`open` 在 live 下仅支持通过 ShellExecute 打开 URL/应用名。
- 用户接管依赖全局低级键鼠钩子（Windows 已实现，忽略 kb 自身注入事件和 kb 窗口内输入）；Esc 两次由 UI 轮询检测，不是系统级热键。
- 远程安全判定模型：仅保留 Freefall 的**离线 local 启发式**，因此也天然满足「不调用其他 LLM API」。
- 任务列表目前保存在内存中（不落 SQLite）；`runs/` 中的 JSONL 计时日志保持本地。

## 对标 Skydive：功能差距、MoonBit 库调研与实现原则

### 复用原则：不重复造轮子，实在没有就自己动手实现 FFI

1. 新增系统能力前，先搜索 mooncakes 生态（`moon search` / `moon view` / 阅读源码与 API 文档），优先复用能编译、许可证兼容、且与 MoUI 事件循环兼容的 MoonBit 库；
2. 库只有数据模型/设备枚举、缺关键能力，或与现有运行时冲突（例如托盘库自带阻塞 pump、与 MoUI 消息循环冲突）、或当前工具链编译失败时，明确记录原因，不强行引入；
3. 确实没有合适库时，再用**最小化的 C / C# FFI** 自行实现，并封装在稳定的边界后面（`ui/app/native_*.c`、`src/native_live.c`、`src/cmd/agent/native_agent.c`、`tools/voice/`），业务层保持纯 MoonBit；
4. 自研 FFI 要尽量小、可替换，并写清测试方式；一旦生态出现成熟库，可以平滑替换。

### Skydive 功能差距矩阵（2026-12 对照）

| 能力 | Skydive | kb 0.3.1 现状 | 差距 / 下一步 |
|---|---|---|---|
| 唤起与悬浮界面 | 顶部居中 orb/panel，可拖拽、紧凑模式，`Ctrl+Space` 风格热键 | 顶部居中 Companion Overlay（置顶、点击穿透、不进截图）+ `Ctrl+Shift+Space` 全局热键（`justjavac/global_hotkey`）+ 主窗口 + 托盘 | 尚无拖拽、紧凑/折叠、多位置记忆；Overlay 控件不可点击（Stop 走热键/主窗口/托盘） |
| 语音 + 打字混合 | 同一会话内随时切换，说话/打字都能追加指令 | 已支持：实时输入框 + 本地 SAPI 语音识别 + 任务中 steering；语音/打字共享 `kb-agent` | 语音目前仅 Windows + zh-CN 识别器；缺设备/语言/识别器选择器 |
| 边说边做 / 投机执行 | 模型原生流式音视频，用户未说完就开始动作，听写文字分块落入并自动修正 | ASR partial 实时展示；final 触发本地快捷指令或流式 planner；DeepSeek 返回按行立即执行；支持 barge-in / 改口 / 暂停 | **未实现**：按稳定 partial 投机执行、听写分块写入与 final 差异回退修正 |
| 持续屏幕感知 | 整个桌面实时视频流持续送入模型 | live planner 每轮 `capture_screen_frame` 截图并送 DeepSeek 视觉；Overlay 不进入截图；执行动作后下一轮再截图 | **未实现**：10–15fps 本地采集、帧差/变化区域检测、自适应上传变化帧；目前是每轮静态截图 |
| 屏幕反馈 / 标注 | 屏上文字、圈画、箭头、标注，点击穿透 Overlay | 状态 Logo、字幕、音量条、确认提示、热键提示 | **未实现**：目标框/ghost cursor、圈画/箭头/Guide 教学模式、文字样式自定义 |
| 安全确认 | 实时安全栈；发送消息、永久删除等操作前暂停几秒供审阅 | 安全门（拒绝/风险词/关闭与系统组合键 + 5 秒 Approve/Cancel 倒计时）+ 任务/命令风险重评；语音可“确认/取消” | 基本对齐；后续可加敏感窗口/密码框识别与更细的隐私模式 |
| 用户接管与急停 | 移动鼠标或打字暂停；Stop 取消；Esc×2 停止 | 真实物理鼠标/键盘钩子暂停（忽略 kb 注入事件和 kb 窗口内输入）；UI/托盘 Stop；`Esc×2`；`Ctrl+Shift+Space` 切换麦克风 | 基本对齐；缺“空闲后自动恢复任务”的可选策略 |
| 屏上回答 vs 语音播报 | 主要为屏上文字/标注，低延迟 | 屏上字幕为主；`kb-voice` 已提供 SAPI `speak` 协议，尚未接入 UI 播报策略 | TTS 策略、打断播报与音频播放（计划用 `moon_rodio` 或系统 TTS FFI） |
| 隐私 | 音视频不保存；安全触发时保留转写/摘要/动作记录 | 本地 SAPI 音频不上传不落盘；截图仅随规划请求发给 DeepSeek，临时 PNG 立即删除；Overlay 排除截图；界面日志仅内存 | 可加转写/动作日志保留开关与脱敏导出；系统级截图权限引导（macOS） |
| 模型驱动方式 | GPT-6 系列原生实时音视频模型 | DeepSeek Chat（文本 + 视觉图片 + SSE）或离线 fake；本地语音前端补偿 | **结构性差距**：DeepSeek 当前无原生实时音视频 API；靠本地流式前端/帧差采样/流式命令缓解，保留 `RealtimeModel` 替换边界 |
| 跨平台 | macOS 26+ | UI 模块 Windows/macOS/Linux；实时层（agent 桥/语音/Overlay/键鼠钩子）目前 Windows 实现，POSIX 为 stub | macOS/Linux 的音频采集、Overlay、键鼠注入/权限待实现 |
| 历史/用量 | ChatGPT 账号与用量额度 | 本地无账号/无额度；CLI `runs/*.jsonl` 与 `kb replay`；UI 内存活动日志 | 不需要账号体系；可选本地历史列表/回放面板 |
| 引导/指认/教学 | 圈出控件、写提示、分步教学 | CLI 有 `point_at` 命令但未接入 Overlay；无 Guide 模式 | 依赖标注层与目标定位（OCR/Accessibility/视觉） |

### MoonBit 生态调研结果与采用决策

| 能力 | 找到的 MoonBit 库 | 评估与决策 |
|---|---|---|
| 截图 / 图像处理 | `justjavac/screenshots@0.1.2`、`mizchi/image@0.5.0` | **已采用**：真实整屏截图 + PNG 解码/缩放/JPEG 编码 |
| 全局热键 | `justjavac/global_hotkey@0.1.6`、`moonbit-community/proton_global_hotkey@0.12.0` | **本轮已采用 `justjavac/global_hotkey`**：自带跨平台热键线程与 polling API，替代自写的 `RegisterHotKey`；移除 `native_tray.c` 中的热键注册 |
| 开机自启动 | `moonbit-community/proton_auto_launch@0.12.0`、`justjavac/auto_launch@0.1.7` | **本轮已采用 `proton_auto_launch`**（`identifier="kb"`，Windows 写 HKCU Run 的 `kb` 值、macOS 写 LaunchAgent、Linux 写 XDG autostart）；`justjavac/auto_launch@0.1.7` 在当前工具链因 `to_repr` 编译失败故未用 |
| Windows GUI 子系统 | `justjavac/windows_subsystem@0.1.6` | **本轮已采用**：给 `kb-ui.exe` 添加 `/SUBSYSTEM:WINDOWS`，启动不再弹出控制台窗口（已验证 PE subsystem=2） |
| 系统托盘 | `justjavac/tray@0.1.10`、`moonbit-community/tray@0.1.14` | **未采用**：托盘库需要自己的消息 pump/事件循环，与 MoUI 原生消息循环及状态图标/右键菜单/隐藏到托盘逻辑冲突；保留小型自研 Win32 FFI（`native_tray.c`），macOS/Linux 后续另接 |
| 通知 | `justjavac/notification@0.1.5`、`moonbit-community` 对应包 | 本轮不需要系统通知（确认/状态直接走 Overlay/UI）；后续后台完成提醒可接入 |
| 剪贴板 | `justjavac/clipboard@0.1.7`（Windows/macOS/Linux 文本读写） | 候选：实现 `copy`/`paste` 等命令时优先采用；目前未接入 |
| 音频采集/播放 | `Milky2018/moon_cpal@0.11.8`（WASAPI/CoreAudio/ALSA/JACK 输入输出流）、`Milky2018/moon_rodio@0.3.8`（`MicrophoneBuilder`、`OutputStreamBuilder`、`Sink`、解码器）、`justjavac/microphone@0.1.3`（仅设备枚举/配置，不含 PCM 流） | 本轮 Windows 语音使用 SAPI helper（识别器直接消费默认麦克风，流式 partial+final，无需额外模型）；**后续跨平台音频采集/TTS 播放优先用 `moon_rodio`/`moon_cpal`**；单独 `justjavac/microphone` 不够用 |
| 语音活动检测 VAD | `wangguanghua2099/moon-silero-vad@0.1.0`（纯 MoonBit 流式状态机 core；Windows x64 适配器要求 ONNX Runtime C API 23 DLL + Silero v4 ONNX 模型，均需自备） | 候选：下一阶段做本地流式 VAD/barge-in 时接入；当前 SAPI 自带 `SpeechDetected`/hypothesis |
| 本地语音识别 STT | `mizchi/whisper@0.3.2`（whisper.cpp 绑定；需自行编译链接 whisper.cpp 静态库 + 下载 ggml 模型，API 为 WAV 文件级转写，非低延迟流式）；`sherpa-onnx` 无 MoonBit 包 | 未作为 Windows MVP：模型/链接成本高且非流式；当前用 `tools/voice` C# SAPI FFI helper（zh-CN partial+final+命令语法）；未来跨平台/高精度方案：`moon_cpal/moon_rodio` 采集 + `moon-silero-vad` 分帧 + `mizchi/whisper` 分块转写 |
| TTS 合成 | 未找到本地 TTS MoonBit 库；播放有 `moon_rodio` | Windows 由 `kb-voice` 内部调用系统 `SpeechSynthesizer`（协议 `speak` 已预留，未接 UI 策略）；跨平台可后续用系统 TTS FFI + `moon_rodio` 播放 |
| ONNX / OCR | `matrixlt/onnx@0.2.0`（纯 MoonBit ONNX 推理）、`HuLunTunTao/moon-ort@0.2.0`（ONNX Runtime 动态加载）、`V1GreenSummer/paddleocr@0.1.1`（中文 OCR，基于 `moon-ort`，模型不自带） | 候选：用本地 OCR/文本定位做屏幕 grounding、降低视觉延迟与 token 成本；本轮未接入 |
| 辅助功能树 | `Milky2018/moon_accesskit@0.4.4`（AccessKit 数据模型 + consumer，**不含 UIA/AX/AT-SPI 平台采集 provider**） | 没有可直接读取其他应用控件树的 MoonBit 库；未来需要平台 FFI（UIA / macOS AX / AT-SPI）或继续纯截图规划 |
| Overlay / 点击穿透 / 全局输入钩子 | 未找到合适 MoonBit 库（MoUI/window 支持普通窗口；proton/tray 也不是桌面级标注 Overlay） | **自研最小 FFI**：`native_overlay.c`（置顶/点击穿透/排除截图）、`native_tray.c`（低级键鼠接管钩子）；POSIX 后续按平台原生 API 实现 |

### 本轮实际迁移的库

- `ui/moon.mod` 新增：`justjavac/global_hotkey@0.1.6`、`moonbit-community/proton_auto_launch@0.12.0`、`justjavac/windows_subsystem@0.1.6`
- `ui/app/native_tray.c` 删除自写的 `RegisterHotKey` 热键注册与 HKCU Run 注册表读写代码（改由库负责；托盘、钩子、Overlay 等无替代部分继续保留自定义 FFI）
- 实机验证：热键触发进入 Listening；勾选/取消自启分别写入/删除 `HKCU\...\Run` 的 `kb` 值（带引号 exe 路径）；`kb-ui.exe` PE subsystem 为 GUI(2)，启动无控制台窗口；`moon test` 29/29、UI 测试 3/3 通过

### 下一步实现方式（按优先级）

1. **跨平台音频采集 + VAD + 流式 STT**：引入 `moon_rodio`/`moon_cpal` 采集 PCM → 重采样 16k mono → `moon-silero-vad` 分段 → `mizchi/whisper`（或平台系统 STT）分块识别；模型与 ONNX Runtime/whisper.cpp 库按需下载（不塞进 MSI），Windows 可保留 SAPI 作为零依赖默认后端；
2. **持续视觉采样**：在截图线程做 10–15fps 本地采集与帧差，仅把变化帧（动作后立即补帧）送给 DeepSeek，降低重复截图与视觉 token；
3. **投机听写**：稳定 partial 前缀触发低风险输入，维护已输入缓冲，final 与已输入做 diff 后用退格/替换修正；
4. **Overlay 标注层**：在 `native_overlay.c` 或独立透明窗口增加目标框/箭头/圈画/ghost cursor，支持 Guide 模式；Overlay 继续排除截图；
5. **本地 grounding 增强**：评估 `paddleocr` + `moon-ort` 做中文屏幕 OCR 定位；需要控件树时再为 UIA/AX/AT-SPI 写 FFI（参考 `moon_accesskit` 数据模型）；
6. **TTS 与剪贴板/通知**：接入已有 SAPI `speak` 或跨平台 TTS + `moon_rodio` 播放；`copy`/`paste` 用 `justjavac/clipboard`；后台完成提醒可用 `justjavac/notification`。

## 跨平台桌面 UI（MoUI + Skia）

`ui/` 是一个独立的 MoonBit 模块（`retfings/kb_ui`），用社区项目 **MoUI 0.11.2 + Skia** 实现一套代码运行在 **Windows / macOS / Linux** 的原生桌面面板（详见 [`ui/README.md`](ui/README.md)）：

- **实时语音 & Computer Use 面板（Skydive-style）**：`kb-ui` 启动 `kb-agent` 和 `kb-voice` 子进程（stdio NDJSON），提供 Talk / Stop listening（`Ctrl+Shift+Space`）、Pause / Resume、Stop（`Esc×2`）、实时打字发送、Live control 开关、实时字幕、确认倒计时（Approve / Cancel）、活动日志；默认 dry-run/offline fake，开启 Live control 后经安全门执行真实输入
- **Companion Overlay**：屏幕顶部居中置顶、点击穿透、不进截图的状态卡片（状态 Logo + 标题 + 字幕 + 聆听音量条 + 热键提示），随真实事件在 Idle / Listening / Thinking / Working / Paused / Done / Can't find Search 间切换
- **状态 Logo（参考 Skydive）**：Idle / Listening / Thinking / Working / Paused / Can't find Search / Done 七种状态图标（MoUI Canvas 矢量绘制，同时导出 `assets/states/kb-*.svg/png/ico`）；运行结束会切到 Done 或 Can't find Search，其余状态可在界面里点击 `Use` 预览并设为当前状态
- **系统托盘小图标（Windows）**：通知区域显示 kb 图标（`Shell_NotifyIconW`），可设置“跟随状态”或“经典 Klein Bottle logo”或隐藏；左键把 kb 窗口带到前台，右键菜单 Open kb / Talk·Mute / Pause·Resume / Stop task / Exit；关闭窗口默认隐藏到托盘继续运行（托盘菜单 Exit 才真正退出）；可勾选 “Start kb when Windows starts” 通过 `moonbit-community/proton_auto_launch` 写入当前用户开机启动项（Windows HKCU Run / macOS LaunchAgent / Linux XDG autostart），登录后自动显示托盘图标；设置保存到 `%LOCALAPPDATA%\kb\ui-settings.txt`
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
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\build-msi.ps1 -Version 0.3.1
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\check-msi.ps1 -Msi packaging\windows\out\kb-0.3.1-x64.msi
```

产物：`packaging/windows/out/kb-0.3.1-x64.msi`（约 10 MB）。

- 安装内容：`kb.exe`（CLI）、`kb-agent.exe`（实时会话进程）、`kb-ui.exe`（MoUI + Skia 面板 + Overlay + 托盘）、`kb-voice.exe`（本地 Windows SAPI 语音 helper）、`icudtl.dat`、`assets/`（经典 logo、状态 logo PNG/ICO/SVG、`kb.ico`）、`LICENSE.txt`、`README.md`、`UI-README.md`
- 安装行为：写入 `%LOCALAPPDATA%\Programs\kb`，创建**桌面快捷方式**和**开始菜单快捷方式** **kb (Klein Bottle)**（都带 Klein Bottle 图标），并把安装目录追加到当前用户 `PATH`（新终端可直接运行 `kb`）；控制面板/应用列表显示 `kb (Klein Bottle)` 和产品图标
- 界面安装向导：WiX `WixUI_Minimal`（欢迎、MIT 许可、进度、完成页）；重复安装新版本会触发 MajorUpgrade
- MSI **未做代码签名**（没有签名证书）；SmartScreen 可能提示未知发布者
- 卸载：设置 > 应用 > 已安装的应用 > `kb (Klein Bottle)`，或 `msiexec /x kb-0.3.1-x64.msi`
- 已验证：`msiexec /i` 静默安装成功；从其他工作目录启动已安装的 `kb-ui.exe` 能自动找到同目录 `kb.exe` 并成功运行 `fake:demo`；开始菜单快捷方式与用户 `PATH` 生效；`msiexec /x` 卸载后文件、快捷方式、PATH 均清理干净

## 许可与致谢

MIT。逻辑大量移植自 [Freefall](https://github.com/walidboulanouar/freefall)（Copyright (c) 2026 Freefall contributors），保留其 MIT 许可证声明，见 [LICENSE](LICENSE)。
