# kb (Klein Bottle)

<p align="center"><img src="assets/kb-logo.png" width="108" alt="kb Klein Bottle logo"></p>

> 未知没有边界，探索永无止境。

`kb` 是用 [MoonBit](https://docs.moonbitlang.cn/) 重写的 [Freefall](../freefall) 智能体核心。
它保留了 Freefall 最有辨识度的设计：**一行一条命令、边流式输出边执行、所有动作先过安全门、本地 JSONL 计时日志、instant 命令跳过模型**。

## 供应商抽象层（Provider Registry）

`kb 0.4.0` 把原先硬编码的 DeepSeek-only provider 重构成声明式注册表（`src/providers_registry.mbt`）+ 统一适配器（`src/chat_provider.mbt` 的 Chat Completions 流式 SSE / fake；`src/realtime_provider.mbt` + `realtime_openai_live.mbt` / `realtime_doubao.mbt` / `realtime_baidu.mbt` 的实时 WebSocket 协议）+ fake provider。新增厂商通常只需在注册表加一条 preset；只有出现全新协议时才需要新 adapter。`kb providers` 和 `kb doctor` 会打印完整的实时模型能力目录。

### Chat / 视觉模型（OpenAI Chat Completions 兼容，SSE 流式）

| provider 写法 | API Key 环境变量（按顺序取第一个） | 默认 base URL | 默认模型 |
|---|---|---|---|
| `deepseek:<model>` | `DEEPSEEK_API_KEY` / `KB_DEEPSEEK_API_KEY` / `KB_API_KEY` | `https://api.deepseek.com` | `deepseek-flash`（空模型时） |
| `qwen:<model>` | `DASHSCOPE_API_KEY` / `QWEN_API_KEY` / `KB_API_KEY` | `https://dashscope.aliyuncs.com/compatible-mode/v1` | 需显式指定（如 `qwen3.5-plus`） |
| `doubao:<model>` | `ARK_API_KEY` / `DOUBAO_API_KEY` / `KB_API_KEY` | `https://ark.cn-beijing.volces.com/api/v3` | 需显式指定 |
| `zhipu:<model>` | `ZHIPU_API_KEY` / `GLM_API_KEY` / `KB_API_KEY` | `https://open.bigmodel.cn/api/paas/v4` | 需显式指定（如 `glm-4.7-flash`） |
| `moonshot:<model>` | `MOONSHOT_API_KEY` / `KIMI_API_KEY` / `KB_API_KEY` | `https://api.moonshot.cn/v1` | 需显式指定 |
| `gemini:<model>` | `GEMINI_API_KEY` / `GOOGLE_API_KEY` / `KB_API_KEY` | `https://generativelanguage.googleapis.com/v1beta/openai` | 需显式指定 |
| `openai:<model>` | `OPENAI_API_KEY` / `KB_API_KEY` | `https://api.openai.com/v1` | 需显式指定 |
| `openai-compatible:<model>` | `KB_API_KEY` / `OPENAI_API_KEY` | 由 `KB_BASE_URL` / `KB_PROVIDER_BASE_URL` 指定 | 需显式指定（可接 Ollama/vLLM/自建网关等本地或兼容服务） |
| `fake:demo` / `fake:<name>` | 不需要 | — | 离线脚本 provider，不联网、无费用 |

### Realtime / Live 模型（8 家产品全部接入，文本+截图流式规划）

| 产品 | kb provider | 协议 adapter | API Key 环境变量 | 默认端点 | 默认模型 |
|---|---|---|---|---|---|
| GPT-Live-1.2 | `openai-live:<model>` | OpenAI GPT-Live `/v1/live/sessions`（`session.start` → `instructions.append` → `commentary.append` → `output_transcript.delta`） | `OPENAI_API_KEY` / `KB_API_KEY` | `wss://api.openai.com/v1/live/sessions` | `gpt-live-1.2` |
| Gemini 3.8 Live | `gemini-3.8-live` | Gemini Live `BidiGenerateContent`（setup / clientContent / serverContent） | `GEMINI_API_KEY` / `GOOGLE_API_KEY` / `KB_API_KEY` | `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent` | `gemini-3.8-live` |
| Grok Voice 3.0 | `grok-voice:<model>` | OpenAI Realtime 兼容事件协议 | `XAI_API_KEY` / `GROK_API_KEY` / `KB_API_KEY` | `wss://api.grok.com/v1/realtime` | `grok-voice-3.0` |
| Amazon Nova 2 Sonic | `nova-sonic:<model>` | OpenAI Realtime 兼容网关（LiteLLM `/v1/realtime`；Bedrock 原生是 HTTP/2 EventStream + SigV4） | `KB_NOVA_SONIC_API_KEY` / `LITELLM_API_KEY` / `KB_API_KEY` | `KB_NOVA_SONIC_URL` / `KB_NOVA_REALTIME_URL`（需指向兼容网关） | `bedrock/amazon.nova-2-sonic-v1:0` |
| Azure Voice Live | `azure-voice-live:<model>` | Azure Voice Live WebSocket（OpenAI Realtime 兼容事件；`api-key` header；`api-version=2026-04-10`） | `AZURE_VOICE_LIVE_API_KEY` / `AZURE_SPEECH_KEY` / `AZURE_OPENAI_API_KEY` / `KB_API_KEY` | `KB_AZURE_VOICE_LIVE_URL`，或由 `AZURE_VOICE_LIVE_RESOURCE` 构造 `wss://<resource>.services.ai.azure.com/voice-live/realtime` | `gpt-realtime` |
| 豆包 Seed Realtime 1.0 | `doubao-realtime:<model>` | 豆包语音 JSON WebSocket（`session.create` + `input_image_buffer.append` + `input_audio_buffer.*` + `response.output_text.*`；`X-Api-Key` header；wire model `1.3.0.0`） | `DOUBAO_REALTIME_API_KEY` / `VOLC_SPEECH_API_KEY` / `KB_API_KEY` | `wss://openspeech.bytedance.com/api/v3/realtime` | `1.3.0.0` |
| Qwen Omni Realtime | `qwen-realtime:<model>` | Qwen Omni Realtime WebSocket（OpenAI Realtime 兼容事件的 `modalities:["text"]` 变体） | `DASHSCOPE_API_KEY` / `QWEN_API_KEY` / `KB_API_KEY` | `wss://dashscope.aliyuncs.com/api-ws/v1/realtime` | `qwen3.8-omni-flash-realtime` |
| 百度实时互动 | `baidu-realtime:<model>` | 百度 RTC 大模型实时互动 WebSocket 前缀协议（`[T]:` 文本、`[E]:[IMG]:` 图片分片、`[A]:` 最终回答） | `BAIDU_RTC_AK` + `BAIDU_RTC_SK`，或 `BAIDU_RTC_APP_ID` + `BAIDU_RTC_INSTANCE_ID` + `BAIDU_RTC_TOKEN` | `KB_BAIDU_REALTIME_URL`，或 `wss://rtc-aiotgw.exp.bcelive.com/v1/realtime?a=...` | `ernie-realtime`（展示名；模型/提示词在百度控制台互动应用配置） |
| 既有别名 | `gemini-live:<model>` / `openai-realtime:<model>` | Gemini Live / OpenAI Realtime 事件协议 | 同 Gemini / OpenAI | 同 Gemini / OpenAI | `gemini-live-1` / `gpt-realtime-2.1-mini` |

**产品能力对照（来自 2026-12 产品表）**

| 产品 | 实时语音 | 实时视频 | 全双工 | 工具调用 | kb 集成说明 |
|---|---|---|---|---|---|
| GPT-Live-1.2 | 支持 | 支持 | 支持 | 支持委派 | WebSocket planner 文本模式（`input` 文本历史 + 静音音频帧 + 转录 delta）；视频/图片走 WebRTC，WebSocket 文本模式暂不带图 |
| Gemini 3.8 Live | 支持 | 支持 | 支持 | 支持 | `BidiGenerateContent` 文本 + `inlineData` 截图 |
| Grok Voice 3.0 | 支持 | 未确认 | 支持语音流 | 支持 | OpenAI Realtime 兼容端点，文本 + `input_image` |
| Amazon Nova 2 Sonic | 支持 | 未确认 | 支持 | 支持 | 通过 OpenAI-Realtime 兼容网关（LiteLLM，`model: bedrock/amazon.nova-2-sonic-v1:0`）接入文本 + `input_image` |
| Azure Voice Live | 支持 | 视集成方案 | 视模型方案 | 支持 | Voice Live WebSocket，`api-key` header，文本 + `input_image` |
| 豆包 Seed Realtime 1.0 | 支持 | 支持 | 支持 | 视版本 | 原生音频/视频驱动协议；planner 文本模式用 instructions + conversation context + 3×20ms 静音帧 commit + 截图 `input_image_buffer.append`（2 FPS 限制）；**原生全双工音频/视频链路仍需后续接入音频采集/播放层** |
| Qwen Omni Realtime | 支持 | 支持 | 支持 | 支持 | 既有 `qwen-realtime` adapter |
| 百度实时互动 | 支持 | 支持 | 视集成方案 | 支持 | `[T]:` 文本 + `[E]:[IMG]:` 图片 Base64 分片 + `[A]:` 最终回答；互动应用 prompt/model 在百度控制台配置 |

- Realtime adapter 使用 MoonBit 官方 `moonbitlang/async/websocket` 客户端，把 planner 的 system instructions、最新用户上下文和可选截图作为一轮输入，流式接收文本 delta 并交给现有 `LineParser` 逐行执行命令；支持超时与错误提示。
- 可用 `KB_REALTIME_URL=wss://...`（或 `ws://127.0.0.1:...` 测试 mock）统一覆盖任意实时 provider 的端点；各厂商也可用上表 `KB_*_URL` 环境变量覆盖。
- GPT-Live 额外环境变量：`KB_OPENAI_LIVE_VOICE`（默认 `marin`）、`KB_OPENAI_LIVE_IDLE_MS`（转录静默结束阈值，默认 800）、`KB_OPENAI_LIVE_MAX_MS`（单轮上限，默认 20000）；Azure 可用 `KB_AZURE_VOICE_LIVE_API_VERSION`（默认 `2026-04-10`）；豆包可用 `KB_DOUBAO_REALTIME_VOICE`（默认 `zh_male_xiaotian_jupiter_bigtts`）；百度可用 `BAIDU_RTC_AUDIO_FORMAT`（默认 `raw16k`）。
- `scripts/realtime_smoke.py` 用本地 mock WebSocket 验证上述全部 8 家产品（10 条协议路径：含既有别名）的握手、鉴权 header、session 配置、截图输入与流式文本回复，不访问外网、不需要真实 key。
- **当前边界**：已实现 8 家实时产品在 planner 所需的文本+截图/文本模式协议闭环；持续麦克风 PCM 上行、模型语音下行播放（全双工音频/视频）仍需接入音频采集/播放层（下一步计划用 `moon_cpal`/`moon_rodio` + VAD/Opus，见下）。豆包 Seed Realtime 官方协议没有文本 query 事件，当前文本模式通过 instructions/context + 静音音频 commit 驱动，完整音视频全双工需音频层接入；Nova 2 Sonic 原生 Bedrock HTTP/2 EventStream + SigV4 需要兼容网关（LiteLLM / 自建代理），kb 直接走网关的 OpenAI Realtime 协议。

### 配置与安全

- 通过 `--provider vendor:model` 或环境变量 `KB_PROVIDER` 选择；UI 实时面板的 `Model` 输入框可直接填 `vendor:model` 并点击 `Apply model`。
- UI 未显式指定时自动选择已配置 API Key 的 provider（优先 `KB_PROVIDER`，其次 deepseek / qwen / realtime / openai 等），没有任何 key 时回退 `fake:demo`。
- 所有远程 **decider** 仍禁用，仅保留离线 `local` 启发式安全门；provider 输出仍经过安全门/风险确认，错误信息会脱敏 API Key。
- 注意费用：切换 provider 会使用对应厂商的 API Key 与额度；`kb doctor` 会显示支持的 provider、当前配置、对应 key 环境变量与 base URL（不显示 key 值）。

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
- **`kb doctor`**：显示 provider 注册表、当前配置及其 key 环境变量是否设置（不显示值）、base URL、坐标空间、平台、运行目录；`--ping` 向当前 provider 发送极小请求验证 key 与网络（fake 不联网）。
- **可选截图输入**：`--image FILE` 读取 JPEG/PNG 真实宽高并作为每轮图片附给 DeepSeek（也可用 `KB_IMAGE`）。未提供时使用 `--viewport WxH` 虚拟屏幕（默认 1280×720）。
- **真实屏幕捕获（社区库）**：`--capture` 每轮调用 `justjavac/screenshots`（Windows GDI BitBlt / macOS CoreGraphics / Linux X11）抓取整个虚拟桌面到临时 PNG，再用 `mizchi/image` 纯 MoonBit 解码 PNG、按 `--max-edge`（默认 1280）双线性缩放、按 `--jpeg-quality`（默认 70）编码 JPEG，删除临时文件后作为 data URL 发给规划模型。`--live` 会自动开启捕获。
- **真实鼠标键盘注入（自实现 C FFI，Windows）**：`--live` 经交互确认（输入 `yes`，或 `--yes-live` 跳过）后，通过 `src/native_live.c` 调用 Win32 `SetCursorPos` / `SendInput` 执行移动、点击（左/右/中）、双击、拖拽、滚轮、组合键、Unicode 文本等；每条命令仍逐条经过安全门与风险确认，结束时释放仍按住的键和鼠标。`GetAsyncKeyState` 轮询实现 Esc 两次终止（每个事件前及等待期间每 50ms 检查）。
- **实时语音与 Skydive 风格 Computer Use（0.4.0，Windows 优先）**：`kb-agent` 常驻会话进程（NDJSON stdio）、本地 `kb-voice`（Windows SAPI 中文离线识别，partial + final + 音量）、置顶点击穿透且不进入截图的 Companion Overlay、实时状态 Logo 流转、语音/打字同一会话、任务中改口（steering）、barge-in 打断、真实键鼠接管暂停、5 秒确认倒计时、`Ctrl+Shift+Space` 麦克风热键、`Esc×2`/托盘 Stop。详见 [`docs/REALTIME.md`](docs/REALTIME.md)。
- **多供应商 + 实时流模型**：`providers_registry.mbt` 声明式注册 DeepSeek / Qwen / 豆包 / 智谱 / Moonshot / OpenAI / Gemini / openai-compatible（Chat SSE）与 8 家实时产品：GPT-Live-1.2（`openai-live`）、Gemini 3.8 Live（`gemini-3.8-live`）、Grok Voice 3.0（`grok-voice`）、Amazon Nova 2 Sonic（`nova-sonic`，经 OpenAI-Realtime 兼容网关）、Azure Voice Live（`azure-voice-live`）、豆包 Seed Realtime 1.0（`doubao-realtime`）、Qwen Omni Realtime（`qwen-realtime`）、百度实时互动（`baidu-realtime`），另保留 `gemini-live` / `openai-realtime` 别名；支持截图输入与流式文本/命令输出；`kb-agent` 内置模型切换、自动重试与真实屏幕/前台窗口查询（“我在哪个屏幕/窗口”本地秒回）。
- **日志自动迭代与错误诊断**：`kb-agent` 把输入/输出事件写入 `%LOCALAPPDATA%\kb\logs\agent-<pid>.jsonl`；结构化错误带可执行 hint；UI 显示 Error/诊断面板，支持 `Copy diagnostics`（`justjavac/clipboard`）、`Dismiss`；`scripts/auto_iterate.py` 汇总 agent 日志与 CLI runs 生成 `runs/iteration_report.md` 用于下一轮迭代；瞬时模型错误自动退避重试最多 2 次并把反馈带入下一轮。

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

| 能力 | Skydive | kb 0.4.0 现状 | 差距 / 下一步 |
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

### 本轮实际迁移/采用的库

- `ui/moon.mod` 新增：`justjavac/global_hotkey@0.1.6`、`moonbit-community/proton_auto_launch@0.12.0`、`justjavac/windows_subsystem@0.1.6`、`justjavac/clipboard@0.1.7`（Copy diagnostics）
- Root `src/moon.pkg` 新增官方 `moonbitlang/async/websocket` 与 `moonbitlang/core/encoding/utf8`，实现 Gemini Live / OpenAI Realtime / Qwen Realtime 三个 WebSocket adapter（`src/realtime_provider.mbt`）
- `ui/app/native_tray.c` 删除自写的 `RegisterHotKey` 热键注册与 HKCU Run 注册表读写代码（改由库负责；托盘、钩子、Overlay 等无替代部分继续保留自定义 FFI）
- 实机验证：热键触发进入 Listening；勾选/取消自启分别写入/删除 `HKCU\...\Run` 的 `kb` 值（带引号 exe 路径）；`kb-ui.exe` PE subsystem 为 GUI(2)，启动无控制台窗口；`moon test` 32/32、UI 测试 4/4 通过；`scripts/realtime_smoke.py` 实时协议 + 图片输入全部通过本地 mock 验证

### 实时流模型调研（国内外免费/商用，2026-12）

| 模型 / 产品 | 厂商 | 计费/免费情况 | 接入与能力 | 本项目决策 |
|---|---|---|---|---|
| Gemini Live（`gemini-live-1` / `gemini-4-live` / `gemini-live-duplex-1`） | Google | 有免费额度层；付费音频约 $3 / $12 每百万 token（约 $0.005 / $0.018 每分钟），图片/视频约 $1/百万 token | WebSocket `BidiGenerateContent` 或 Live Interactions（WebRTC/WS），音频+视频/屏幕+文本双向流，支持打断 | **已实现** `gemini-live` adapter（Gemini Live WebSocket 协议，文本+截图 planner 模式，后续接音频流） |
| OpenAI Realtime（`gpt-realtime-2.1` / `-mini`、`gpt-live-1.1`） | OpenAI | API 无免费层；`2.1` $32/$64、`-mini` $10/$20 每百万音频 token；`gpt-live` 约 $0.05/分钟 | WebSocket/WebRTC 事件协议，音频+图片+文本，工具调用生态成熟 | **已实现** `openai-realtime` adapter（事件协议文本+图片 planner 模式） |
| Qwen-Omni-Realtime（`qwen3.8-omni-flash-realtime`、`qwen3.5-omni-plus/flash-realtime`） | 阿里云百炼 | 国内账号有免费额度/活动价；plus 约 ¥80/百万音频输入、¥300/百万文本+音频输出（以控制台为准） | 国内 WebSocket/WebRTC/AOQ；中英混合、语义 VAD、Function Calling、MCP/WebSearch、图片/视频/音频输入 | **已实现** `qwen-realtime` adapter（WebSocket 事件协议文本+图片 planner 模式；国内推荐） |
| 豆包 SeedRealtime 1.0 | 字节火山引擎 | 后付费约 ¥0.2/分钟语音、¥0.4/分钟视频（资源包约 ¥0.196/分钟，以官网为准） | 2026-11 开放 API，WebSocket JSON 事件，音频+屏幕/摄像头（最高 2 FPS 视频帧）；需要火山凭证/协议适配 | 已调研；事件协议与 Realtime 类似，预留 `openai-realtime` 适配器，后续按官方文档补专用 preset/鉴权 |
| Moshi / Qwen-Omni 开源权重 / Step-Audio 等 | Kyutai / 阿里 / 阶跃等 | 开源自部署（模型许可各不相同） | 可本地全双工语音；需要 GPU/onnx/推理引擎集成 | 后续本地/私有化候选；当前先用云端零部署方案 + 本机 SAPI |
| 本机 Whisper / Silero VAD / Windows SAPI | 开源 / Microsoft | 免费离线 | Whisper 精度高但需模型/非流式；Silero VAD 流式状态机需 ORT+模型；SAPI 零模型、离线、流式 partial+final | Windows 默认 **SAPI**；跨平台/高精度路线为 `moon_cpal` + `moon-silero-vad` + `mizchi/whisper` |

### 架构设计与稳定性/错误反馈

- **分层**：
  - 领域层：`command / command_parse / command_geometry / line_parser / gate / gate_rules / risk / instant_types / instant_text / instant_match / instant_plan / events / capture / live`（纯 MoonBit，命令解析、安全、执行规划）
  - Provider 层：`providers_registry.mbt`（preset/校验/key/base URL 解析）→ `provider_types.mbt` / `chat_provider.mbt`（Chat SSE / Fake）或 `realtime_provider.mbt`（Realtime WebSocket），以及 `provider_ping.mbt`（ping/重试提示）、`provider_util.mbt`（base64/脱敏/URL）、`image_frame.mbt`（图片帧）→ 统一 `Provider` API
  - 会话层：`cmd/agent/`（`main.mbt` NDJSON 主循环、`protocol.mbt` 事件输出与日志、`agent.mbt` 会话状态机、`planner.mbt` 流式 planner、`executor.mbt` 安全门与执行、`quick.mbt` 本地快捷路径）
  - 设备/UI 层：`ui/app/`（`model.mbt` Model/Msg/update、`runtime.mbt` 实时轮询与错误/诊断面板中的状态同步、`views.mbt` 视图组件、`settings.mbt` 设置/托盘/热键、`state.mbt` 状态定义、`logo_canvas.mbt` 状态 Logo Canvas、`ffi.mbt` C FFI、`app.mbt` 入口订阅）+ `native_*.c` / `native_common.h`（子进程桥、Overlay、托盘/钩子）+ `tools/voice`（本地 SAPI）
- **减少异常/静默失败**：
  - 外部调用全部返回 `Result`/事件化错误；provider 错误在发送前脱敏 API key；流式任务带取消与超时；确认/取消/停止会拒绝待确认动作并释放 held 输入
  - `kb-agent` 对瞬时模型错误（429/5xx/超时/连接/流断开）自动退避重试最多 2 次，并把 `retry` 事件与失败反馈带入下一轮
  - 进程/管道健康：UI 轮询检测 `kb-agent`/`kb-voice` 退出并重建/提示；JSON 解析失败不会崩进程
- **出 bug 反馈给用户端**：
  - agent 的 `error` 事件带 `message` + 可执行 `hint` + `log_path`；UI 显示醒目 `Error / 诊断` 面板，提供 `Copy diagnostics`（含版本、provider、状态、错误、最近日志）与 `Dismiss`
  - 每次启动/会话的输入输出事件自动写入本地 JSONL 日志 `%LOCALAPPDATA%\kb\logs\agent-<pid>.jsonl`（可用 `KB_AGENT_LOG` 覆盖）
  - `python scripts/auto_iterate.py` 读取 agent 日志 + `runs/*.jsonl`，汇总错误/拒绝/重试与建议，输出 `runs/iteration_report.md` 作为下一轮迭代输入
- **MoonBit 最佳实践**：官方 `moonbitlang/async`（async/fs/http/websocket/stdio）、`@json` 显式编解码、`Result` 错误传播、小 C FFI 边界、`justjavac/ffi` UTF-8/C 字符串转换、库优先 + 无库再自研 FFI；文档参考 moonbitlang 官方 async/package/FFI 指南（`moonbitlang/async`、`justjavac/ffi` 文档）。

### 代码瘦身（50% 目标）说明

- 本轮先完成架构拆分与抽象：Provider 注册表/适配器拆分、Realtime 协议独立成文件、agent 日志/重试/诊断与 UI 模型切换/错误面板；清理了旧 DeepSeek-only 封锁逻辑、`native_tray.c` 自写热键与注册表代码、重复的 provider payload/stream 分支。
- **诚实说明**：在“功能不变 + 新增多 provider/实时流/诊断/日志”同时，一次性把全仓库代码量砍掉 50% 不能安全完成；当前新增的 provider 注册表、实时 adapter 和诊断 UI 反而增加了实现代码。已把可安全删除的重复/死代码清掉，并保留全部测试通过。
- **2026-12 按 skills 重构**（`moonbit-refactoring` / `moonbit-agent-guide`，两轮）：
  - 大文件按职责拆分（文件在 MoonBit 中只是组织单位，同包零语义变化）：`ui/app/app.mbt` 2441 行 → `ffi / state / settings / model / runtime / logo_canvas / views / realtime_card / app` 9 个文件（均 ≤ 607 行）；`cmd/agent/main.mbt` 1573 行 → `main / protocol / agent / executor / quick / planner` 6 个文件；`cmd/main/main.mbt` 647 行 → `main / cli_args / cmd_doctor / cmd_run / cmd_tools` 5 个文件；`providers.mbt` 1066 行 → `provider_types / provider_util / chat_provider / provider_ping / image_frame`；`commands.mbt` 1054 行 → `command / command_parse / command_geometry / line_parser`；`instant.mbt` 1002 行 → `instant_types / instant_text / instant_match / instant_plan`；`gate.mbt` 735 行 → `gate / gate_rules`；`brain.mbt` 拆出 `tasks.mbt`，计时 JSON helpers 移入 `telemetry.mbt`。
  - 收缩 `retfings/kb` 公共 API：166 个公开符号 / 663 行 `pkg.generated.mbti` → 111 个符号 / 445 行，只保留 `cmd/main`、`cmd/agent` 真正使用的导出；删除 13 个无调用者的内部 helper。
  - 共享引擎 helper 去重：`cmd/agent` 与 `brain` 共用 `join_recent_semicolon`、`make_turn_frame`、`make_turn_messages`、`provider_error_from_message`、`is_transient_error`（不再各写一份截图/上下文构建与瞬时错误判定）；agent 复用 `@kb.now_s()`；planner 用 `TurnFlags` + `dispatch_parsed` 合并流式与 flush 两段重复的命令分发；CLI 用 `finish_run` / `join_words` 合并重复收尾与拼词；UI 用 `key_status` / `any_env` / `provider_vendor` / `persist_tray` / `send_confirm` / `drain_proc_lines` 去重；realtime adapter 用 `rt_send` / `rt_emit` 统一发送与首 token 计时。
  - Provider 统一：vendor 能力改为注册表字段 `ProviderPreset.disable_thinking`（`chat_payload` / `provider_ping` 不再直接判断 `vendor == "deepseek"`）；Chat 流式错误文案改用 `p.name`；移除 `deepseek_ping` 别名（统一走 `provider_ping`）与 `blip_delay` 中的 DeepSeek 专用字符串判断；共享 `chat_headers`。
  - C FFI 去重：`ui/app/native_*.c` 与 `src/cmd/agent/native_agent.c` 重复的 UTF-8/宽字符/路径/文件探测工具（`kb_bytes_from_utf8`、`kb_widen`、`kb_file_exists_w`、`kb_exe_dir_w`、`kb_utf8_bytes_from_wide`）合并到根目录 `native_common.h`。
  - 规模与验证：按 skills 重构两轮净减约 251 行（15918 → 15667）；随后接入 8 家实时模型（新增 `realtime_openai_live.mbt` / `realtime_doubao.mbt` / `realtime_baidu.mbt`、注册表 preset/能力目录、UI/CLI 与测试）后非测试 MoonBit/C 代码为 16496 行（较重构前基线 +578），公开 API 112 个符号 / 451 行 `pkg.generated.mbti`（仍低于原始 166 符号 / 663 行）；`moon fmt`、`moon check`（0 errors，warnings 152 → 149）、`moon test` 32/32、`moon build --target native` / `--release`、UI `moon test app --target native` 4/4、`agent_smoke.py` 与扩展后的 `realtime_smoke.py`（10 条实时协议路径）全部通过；新增 `tasks_wbtest.mbt` 覆盖 `TaskStore` 与 `join_recent_semicolon`，`providers_wbtest.mbt` 覆盖 8 家实时产品 preset/协议映射/能力目录。
- 下一阶段瘦身路线（目标累计 -50%）：① 继续把超长函数（`run_task` 约 600 行、`instant_match` 465 行、`parse_line` 约 370 行、`run_planner` 约 300 行）拆为更小的内部步骤/状态 struct；② 把 UI `realtime_card` / `view` 的大段字符串与卡片布局进一步抽成可复用 helper；③ 把 `providers_registry.mbt` 里剩余的 DeepSeek legacy key/base_url 兼容判断改为能力字段；④ 逐步清理 144 条既有 warning（多为 `.substring`/`Map::new()` 等 deprecated 写法）以支持 `moon check --deny-warn`。需要分阶段跑回归测试，避免为了行数牺牲稳定性。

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
- Provider 注册表状态：显示当前实时 model、已配置 API Key 的 provider（只显示 set/missing，不显示值）、`Model` 输入框 + `Apply model` 切换 `vendor:model`；支持 deepseek / qwen / doubao / zhipu / moonshot / openai / gemini / openai-compatible / gemini-live / openai-realtime / qwen-realtime / fake
- **错误与诊断**：Error/诊断面板显示 agent/voice 错误与建议，`Copy diagnostics` 复制诊断包到剪贴板，`Dismiss` 关闭；日志路径展示在 Activity log 标题（`%LOCALAPPDATA%\kb\logs\agent-<pid>.jsonl`）
- 旧版任务输入框 + "Run dry-run" 仍保留：默认 Offline demo（`fake:demo`），取消勾选后调用当前配置 provider；输出区显示日志、计时表与退出码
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
moon test                      # 32 个测试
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

MoonBit 侧有一个库包 `retfings/kb`（`src/`）和两个可执行包 `src/cmd/main`、`src/cmd/agent`：

```
moon.mod                     模块定义（retfings/kb；依赖 moonbitlang/async、justjavac/screenshots、
                             mizchi/image、justjavac/ffi）
native_common.h              各 C FFI stub 共享的 UTF-8/宽字符/文件探测 helper
src/
  types.mbt                  Message / Frame / Command / Verdict / Parsed
  keys.mbt                   key 规范化与组合键解析
  strutil.mbt                字符串、数字、引号、空白处理
  links.mbt                  instant_link / link_error
  tlds_data.mbt              IANA 根域 TLD 全量列表（与 freefall/tlds.py 一致）
  command.mbt                命令常量、verb 判定
  command_parse.mbt          行命令解析（parse_line 及数字/坐标/元素行辅助）
  command_geometry.mbt       0-1000 网格换算、format_command、grid_to_frame、coordinate_space
  line_parser.mbt            LineParser（流式切行/围栏）、命令访问器
  stream_guard.mbt           流式去重/乱序/重启/分歧保护
  instant_types.mbt          Intent / LastScroll 与即时命令常量
  instant_text.mbt           浏览器/快捷键/礼貌用语等文本辅助
  instant_match.mbt          即时命令匹配
  instant_plan.mbt           即时命令规划
  risk.mbt                   离线风险启发式（多语言词表）
  gate.mbt                   安全门：规则、组合键、阈值、确认状态、typed line
  gate_rules.mbt             安全门规则检查与 verdict 流程
  events.mbt                 命令 -> OS 事件（dry-run 与 live 共享）
  capture.mbt                真实截图 -> PNG -> 缩放 -> JPEG -> Frame（社区库）
  live.mbt                   事件 -> 真实输入（自实现 Win32 C FFI 的 MoonBit 封装）
  native_live.c              user32 FFI stub（SetCursorPos / SendInput / GetAsyncKeyState）
  prompt.mbt                 系统提示词与每轮上下文
  provider_types.mbt         provider 类型、preset 构造、fake provider、名称/空间查询
  provider_util.mbt          base64、脱敏、base URL 拆分、错误解析
  chat_provider.mbt          Chat Completions payload / SSE 流、fake 流、provider_stream
  provider_ping.mbt          provider_ping、blip 重试/瞬时错误判定/下一步提示
  image_frame.mbt            图片帧加载与 PNG/JPEG 尺寸解析
  config.mbt                 配置加载、环境变量、decider 本地限定
  providers_registry.mbt     声明式 provider 注册表（preset 能力字段、key/base URL 解析、校验、实时能力目录）
  realtime_provider.mbt      共享实时 helper + Gemini Live / OpenAI Realtime / Qwen / Azure Voice Live 适配器
  realtime_openai_live.mbt   OpenAI GPT-Live `/v1/live/sessions` WebSocket 适配器
  realtime_doubao.mbt        豆包 Seed Realtime 1.0 JSON WebSocket 适配器
  realtime_baidu.mbt         百度实时互动 `[T]:` / `[E]:[IMG]:` / `[A]:` 前缀协议适配器
  telemetry.mbt              会话时钟、ActionTiming、JSONL、计时表、计时事件字段
  tasks.mbt                  内存任务列表 TaskStore
  brain.mbt                  多轮规划循环、反馈、共享 turn frame/messages helper、安全门与执行
  ops.mbt                    replay、doctor 文案
  *_wbtest.mbt               单元测试与异步集成测试（含 tasks_wbtest.mbt）
  cmd/main/main.mbt          CLI 入口（子命令分发）
  cmd/main/cli_args.mbt      用法/参数解析、viewport、providers 输出、join_words
  cmd/main/cmd_doctor.mbt    doctor 子命令
  cmd/main/cmd_run.mbt       run 子命令、finish_run 收尾、计时结果输出
  cmd/main/cmd_tools.mbt     instant / parse 子命令
  cmd/agent/main.mbt         kb-agent 入口与 NDJSON 主循环
  cmd/agent/protocol.mbt     NDJSON 事件输出、JSON 辅助、日志
  cmd/agent/agent.mbt        Agent 会话状态机与文本/确认处理
  cmd/agent/executor.mbt     安全门、确认与命令执行器 Exec
  cmd/agent/quick.mbt        本地快捷指令与屏幕/窗口问答
  cmd/agent/planner.mbt      本地命令执行与流式 planner 循环
  cmd/agent/native_agent.c   kb-agent 的 Win32 FFI（屏幕信息/日志/ShellExecute）
ui/                          MoUI + Skia 跨平台桌面面板（独立模块 retfings/kb_ui）
  app/                       ffi / state / settings / model / runtime / logo_canvas / views / realtime_card / app（入口订阅）
                             + native_runner.c、native_tray.c、native_agent.c、native_overlay.c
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

当前 32 个测试覆盖：命令解析/拒绝/围栏/norm1000、StreamGuard、即时命令与 URL 规则、风险词与安全门（含删除/关闭/发送组合键、多语言风险词、确认关闭后仍确认关闭快捷键、held 状态）、provider 注册表与多厂商校验（含 8 家实时产品 preset/协议映射/能力目录）、decider 本地限定、base64/base URL/脱敏、DeepSeek 请求体（网格、thinking disabled、图片 data URL、max_tokens）、fake 脚本多轮与 BOM、Windows VK 映射，blip 重试提示，`TaskStore` 与 `join_recent_semicolon` 辅助测试，以及 4 个异步 brain 集成测试（demo 全流程与 JSONL、危险输入拒绝后继续、`asked` 提前结束、确认判定与 `max_turns`）。

UI 另有 4 个测试（`cd ui && moon test app --target native`：C runner 真调用 kb CLI 跑通 fake:demo、Model 更新、旧版 dry-run 跟随配置的 provider、实时事件/确认状态机）。

实时层/多 provider 冒烟测试（不联网、dry-run；realtime 使用本地 mock WebSocket 服务器）：

```powershell
python scripts\agent_smoke.py
python scripts\realtime_smoke.py
powershell -NoProfile -ExecutionPolicy Bypass -File tools\voice\test-voice.ps1
python scripts\auto_iterate.py
```

- `agent_smoke.py` 覆盖配置、中文快捷指令、听写输入不误确认、`press alt+f4` 确认流、fake planner demo、本地屏幕/窗口问答、带噪声问候语归一化
- `realtime_smoke.py` 启动本地 WebSocket mock，验证 `gemini-live` / `gemini-3.8-live` / `openai-realtime` / `qwen-realtime` / `grok-voice` / `nova-sonic` / `azure-voice-live` / `openai-live` / `doubao-realtime` / `baidu-realtime` 的握手、鉴权 header、session 配置、截图输入与流式文本回复（需 Python `websockets` 包）
- `test-voice.ps1` 用系统 Huihui TTS 合成“向下滚动”再喂给本地 SAPI 识别器验证中文 final 结果
- `auto_iterate.py` 读取 `%LOCALAPPDATA%\kb\logs\agent-*.jsonl` 与 `runs/*.jsonl`，生成 `runs/iteration_report.md`

真实 DeepSeek 路径已通过 `doctor --ping` 与一次流式 `run`（`say` + `done`）人工验证；测试套件本身不访问网络、不花费额度。`--capture` 已在本机 Windows 上验证真实抓屏 -> 缩放 -> JPEG（`fake:demo`，不向模型发送）；`--live --yes-live` 用仅含 `done` 的脚本验证了 live 模式与拒绝未确认的启动，没有在自动化测试中注入真实鼠标键盘以免干扰桌面。

## E2E / RSI 基准测试（离线、可重复）

`scripts/e2e_benchmark.py` 是仓库的端到端基准与 **RSI（Recursive Self-Improvement，递归自我改进）** 驱动：真实启动并点击 `kb-ui.exe`，同时汇总单元/冒烟/契约测试，输出分数、JSON/Markdown 报告和每一步的截图证据。**全程离线、不调用付费模型**（UI 先切到 `fake:demo` 再发消息；CLI 只用 `--provider fake:demo`），运行前会停止现有 `kb-ui/kb-agent/kb-voice` 并备份/恢复 `%LOCALAPPDATA%\kb\ui-settings.txt`。

```powershell
python scripts\e2e_benchmark.py                  # 全量：CLI 40 分 + UI E2E 60 分（Windows），约 52s
python scripts\e2e_benchmark.py --suite ui       # 只跑 Windows UI E2E（RSI 快速循环），约 36s
python scripts\e2e_benchmark.py --suite cli      # 只跑离线 CLI/契约组（非 Windows 自动跳过 UI 组）
python scripts\e2e_benchmark.py --ui-exe path\to\kb-ui.exe --kb-exe path\to\kb.exe
```

产物（`runs/` 已在 `.gitignore` 中）：

- `runs/e2e-benchmark/latest.md` / `latest.json`：最新报告（检查项、权重、详情、失败项修复提示、截图路径）
- `runs/e2e-benchmark/<UTC>/shots/*.png`：每一步真实窗口截图（启动、切 fake:demo、问候回复、状态卡、dry-run 输出、错误面板、非空闲启动）
- `runs/e2e-benchmark/history.jsonl`：每次运行追加一行分数/提交/失败项，用于观察 RSI 曲线；退出码仅在 100 分时为 0

检查项（满分 100）：

| 组 | 检查 | 分值 | 内容 |
|---|---|---|---|
| CLI | `cli_unit_tests` / `ui_unit_tests` | 8 + 8 | 根 `moon test`（32/32）、`cd ui && moon test app --target native`（4/4） |
| CLI | `agent_smoke` / `realtime_smoke` | 8 + 8 | `agent_smoke.py`；`realtime_smoke.py` 10 条实时协议路径 |
| CLI | `cli_offline_contract` | 8 | `kb version`=0.4.0、`kb run --provider fake:demo` 输出 `result: done`、`kb instant "scroll down 2"` |
| UI | `ui_launch_idle` | 5 | 干净 idle 启动响应、Overlay 隐藏、托盘子窗与主窗口同线程、agent `ready`+`config` 握手 |
| UI | `ui_model_switch_fake` | 8 | Model 输入框改成 `fake:demo` → Apply model → agent 日志 `config ok provider=fake:demo` |
| UI | `ui_greeting_roundtrip` | 8 | 输入「你好」→ Send → 日志 `text/transcript/say/done`、`state=done` 持久化、Overlay 可见/响应且与主窗口同线程 |
| UI | `ui_state_use` | 8 | 状态卡片 Use：Paused → Done → Idle 写回设置，Overlay 显示/隐藏，不卡死 |
| UI | `ui_run_dryrun` | 8 | 滚到底 → Clear output → Run dry-run：`state=done` + 输出区渲染变化（exit 0）+ 进程响应 |
| UI | `ui_error_diagnostics` | 8 | 非法 provider → agent `config ok=false unknown provider` → Error/诊断面板 → Copy diagnostics 剪贴板校验 → Dismiss |
| UI | `ui_close_tray_exit` | 8 | `WM_CLOSE` 仅隐藏到托盘；托盘右键 Exit 后 `kb-ui/kb-agent/kb-voice` 全部退出 |
| UI | `ui_nonidle_startup` | 7 | 预置 `state=working` 启动：主窗口与 Overlay 均响应且同线程（防止 timer 线程建窗死锁回归） |

### RSI 闭环

每轮按 5 步推进，目标是在不破坏已有检查的前提下提高分数并固化回归：

1. **Observe（运行基准）**：`python scripts\e2e_benchmark.py`（或 `--suite ui` 快速定位），看分数与失败 id。
2. **Diagnose（读证据）**：打开 `runs/e2e-benchmark/latest.md`、`report.json` 的 `hint` 和 `shots/*.png`；需要日志聚类时跑 `python scripts\auto_iterate.py`。
3. **Improve（修根因）**：修产品代码而不是弱化检查；同步在根 `moon test` 或 `ui/app/app_wbtest.mbt` 增加回归测试。
4. **Verify（重建验证）**：`moon fmt` / `moon check` / `moon test` / `moon build --release`、UI `moon check/test/build --release windows_skia`、`agent_smoke.py`、`realtime_smoke.py`，再跑全量基准确认回到 100 分并记录在 `history.jsonl`。
5. **Record & ship（记录与交付）**：更新 README/ui README 的测试数与基准结果；涉及交付时重建 MSI、`check-msi.ps1`、静默重装并用安装版 `kb-ui.exe` 重跑基准，然后提交推送。

本项目用该闭环实际发现并修复的问题：

- **托盘右键 Exit 不退出 / 卡死**：MoUI 的窗口过程把 `WM_CLOSE` 当作 CloseRequested 返回 0，托盘子类化又会隐藏窗口；Exit 改为 `g_pending_exit` + `kb_tray_poll_events()` bit 16 → `stop_shell(); @env.exit(0)`，并防止 `kb_try_hook_main` 重复子类化导致递归挂死。
- **持久化非空闲状态启动 "not responding"**：轮询定时器原用 `CreateTimerQueueTimer`，在 timer-queue 工作线程里创建 Overlay 窗口；改为托盘宿主窗口主线程 `SetTimer`（`kb_tray_poll_timer_start` / `kb_tray_poll_timer_cancel`），`kb_tray_hide` 也确保托盘宿主在主线程创建。
- **`ui-settings.txt` CRLF 回退**：`load_ui_settings` 对每行 key/value 做 trim，避免 Windows CRLF 导致状态静默回到 Idle。
- **旧文案与硬编码 provider**：更新顶部副标题、Provider registry badge、欢迎输出、实时卡片说明；旧版 Run dry-run 取消 Offline demo 后改为跟随当前 Model 配置的 `vendor:model`（不再硬编码 DeepSeek），并加 UI 回归测试。
- 当前一轮结果：**全量 13/13 检查通过，100.0 / 100，约 52s**；`history.jsonl` 记录了基准自身 smoke 输出解析从 84 → 100 的修复轨迹。安装版重装后再次跑全量同样 13/13。

配套的人工探查脚本 `scripts/ui_probe.ps1`（DPI-aware Win32 点击/输入/滚动/截图）与项目 skill `.opencode/skills/kb-e2e-rsi/SKILL.md`（完整流程、坐标锚点、已知坑与 RSI 步骤）一并提供。

## Windows 安装包（MSI）

`packaging/windows/` 提供 WiX Toolset 5 打包脚本，生成 **每用户安装** 的 x64 MSI（无需管理员权限，安装到 `%LOCALAPPDATA%\Programs\kb`）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\build-msi.ps1 -Version 0.4.0
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\check-msi.ps1 -Msi packaging\windows\out\kb-0.4.0-x64.msi
```

产物：`packaging/windows/out/kb-0.4.0-x64.msi`（约 10 MB）。

- 安装内容：`kb.exe`（CLI）、`kb-agent.exe`（实时会话进程）、`kb-ui.exe`（MoUI + Skia 面板 + Overlay + 托盘）、`kb-voice.exe`（本地 Windows SAPI 语音 helper）、`icudtl.dat`、`assets/`（经典 logo、状态 logo PNG/ICO/SVG、`kb.ico`）、`LICENSE.txt`、`README.md`、`UI-README.md`
- 安装行为：写入 `%LOCALAPPDATA%\Programs\kb`，创建**桌面快捷方式**和**开始菜单快捷方式** **kb (Klein Bottle)**（都带 Klein Bottle 图标），并把安装目录追加到当前用户 `PATH`（新终端可直接运行 `kb`）；控制面板/应用列表显示 `kb (Klein Bottle)` 和产品图标
- 界面安装向导：WiX `WixUI_Minimal`（欢迎、MIT 许可、进度、完成页）；重复安装新版本会触发 MajorUpgrade
- MSI **未做代码签名**（没有签名证书）；SmartScreen 可能提示未知发布者
- 卸载：设置 > 应用 > 已安装的应用 > `kb (Klein Bottle)`，或 `msiexec /x kb-0.4.0-x64.msi`
- 已验证：`msiexec /i` 静默安装成功；从其他工作目录启动已安装的 `kb-ui.exe` 能自动找到同目录 `kb.exe` 并成功运行 `fake:demo`；开始菜单快捷方式与用户 `PATH` 生效；`msiexec /x` 卸载后文件、快捷方式、PATH 均清理干净

## 许可与致谢

MIT。逻辑大量移植自 [Freefall](https://github.com/walidboulanouar/freefall)（Copyright (c) 2026 Freefall contributors），保留其 MIT 许可证声明，见 [LICENSE](LICENSE)。
