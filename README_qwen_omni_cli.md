# qwen_omni_cli.py — Qwen Omni Realtime 单模型 Windows 桌面 Agent

单文件 Windows 命令行桌面智能体：**一个 realtime 语音会话同时负责"听、看、想、做、说"**。

- **模型**：阿里云百炼 `qwen3.8-omni-flash-realtime`（`MODEL` 常量）
- **协议**：DashScope Realtime WebSocket（`wss://{workspace}.{region}.maas.aliyuncs.com/api-ws/v1/realtime?model=...`）
- **能力**：麦克风实时对话 + 桌面截图流 + 语音回答 + 鼠标键盘工具 + 多步自主执行 + 操作后看屏幕验证

> 同一目录下还有"DeepSeek 大脑 + Qwen 语音"的拆分版本 `deepseek_audio_cli.py`，文档见 [`README_deepseek_audio_cli.md`](README_deepseek_audio_cli.md)。

---

## 1. 它能做什么

- 🎤 **实时语音对话**：麦克风持续推流，服务端 VAD（`semantic_vad_ec`）自动断句
- 👀 **持续看屏幕**：麦克风开始上行后，每秒推 1 帧截图（`input_image_buffer.append`），每次桌面操作后再补推 1 帧
- 🖱️ **操作电脑**：移动/点击/滚动鼠标、输入文字、按键、快捷键、打开网址、网页搜索
- 🗣️ **边做边说**：模型的语音回答实时播放（24 kHz PCM），文字稿打印在终端
- ⚡ **可打断（barge-in）**：模型开始新回答时会丢弃上一段还没播完的音频
- 🛡️ **安全限制**：没有命令行/任意文件工具，只允许 http(s) 网址和白名单按键，默认每个操作都要你确认

---

## 2. 架构

```
   ┌────────────── 你的 Windows 桌面 ──────────────┐
   │ 麦克风 (16kHz)                    扬声器 (24kHz) │
   └───┬─────────────────────────────────────▲──────┘
       │ 64ms 帧                                │ PCM
       ▼                                        │
 ┌─────────────────────── 单个 Realtime 会话 ────────────────────────┐
 │ qwen3.8-omni-flash-realtime                                      │
 │ modalities=["text","audio"]                                      │
 │ turn_detection={"type":"semantic_vad_ec","silence_duration_ms":N} │
 │ tools=TOOLS（10 个桌面工具）                                        │
 └───┬───────────────────────────┬───────────────────────────┬──────┘
     │ 音频/文本/工具调用事件          ▲ 屏幕帧                    │ 语音+文字
     ▼                           │ input_image_buffer.append  ▼
 receive_loop ──► play_q ──► player_loop(播放)      screen_loop（1 FPS + 操作后）──► capture()
     │
     ├─► response.function_call_arguments.done ──► tool_q ──► tool_worker ──► run_tool()
     │                                                              │ 审批 / 执行
     │                                                              ▼
     └─────────────── conversation.item.create(function_call_output) + response.create
```

线程分工（全部 daemon 线程，主线程只等 `stop`）：

| 线程 | 职责 |
|---|---|
| `mic_loop` | 读麦克风 64 ms 帧 → `input_audio_buffer.append`，同时记录最近一次音频时间 |
| `screen_loop` | 每秒推 1 帧截图（需麦克风已开始上行，否则服务端会拒绝图片） |
| `receive_loop` | 接收所有服务端事件：文字 delta、音频 delta、工具调用、错误 |
| `player_loop` | 从播放队列取 PCM 写入扬声器，避免播放阻塞事件循环 |
| `tool_worker` | 在独立线程执行工具调用（不阻塞接收/播放），完成后回填结果并 `response.create` 让模型继续 |

---

## 3. 环境要求与安装

- Windows 10/11，Python 3.9+（3.11 已验证）
- 可用的麦克风和扬声器
- 阿里云百炼 API Key，以及**业务空间 ID**（本脚本强制要求，见下）

```powershell
py -m pip install websocket-client PyAudio mss Pillow pyautogui pyperclip
```

和本目录 `requirements.txt` 是同一组依赖；缺依赖时脚本会打印 `[依赖缺失]` 并以退出码 1 结束。

---

## 4. 环境变量

| 变量 | 说明 | 默认值 |
|---|---|---|
| `DASHSCOPE_API_KEY` | 百炼 API Key，**必填** | — |
| `QWEN_WORKSPACE_ID` | 百炼业务空间 ID，**必填**（缺失时启动报 `请设置 QWEN_WORKSPACE_ID`） | — |
| `QWEN_REGION` | `beijing` / `singapore` | `beijing` |

对应连接地址：`wss://{workspace}.cn-beijing.maas.aliyuncs.com/api-ws/v1/realtime?model=qwen3.8-omni-flash-realtime`（`singapore` 时为 `ap-southeast-1`）。

---

## 5. 快速开始

```powershell
# 1) 配置
$env:DASHSCOPE_API_KEY  = "sk-..."      # 百炼 API Key
$env:QWEN_WORKSPACE_ID  = "ws-..."      # 百炼业务空间 ID（必填）

# 2) 启动（第一次跑建议加 --yes 自动批准，避免边说边敲键盘）
py qwen_omni_cli.py --yes

# 3) 看到下面这行后直接对着电脑说话
#    [成功] Realtime 会话已建立，桌面 Agent 就绪。
#    [麦克风] 正在监听。对电脑说出任务；Ctrl+C 退出。
```

示例任务：

- 「打开必应搜索 moonbit」
- 「把鼠标移到屏幕中间」
- 「打开记事本，输入今天的日期」
- 「现在屏幕上是什么窗口？」

### 审批交互

默认每次会改动桌面的操作都要在终端里确认：

```
[操作请求] 在截图坐标 (640, 360) 单击鼠标left键
确认执行？ [y]本次允许 / [a]本次会话后续操作均允许 / [n]拒绝
>
```

- `y`：只允许这一次
- `a`：本次会话后续所有操作都不再询问
- `n`（或其它输入）：拒绝，模型会收到 `{"ok": false, "denied": true}` 并换方案
- `--yes`：启动即全部自动批准
- `Ctrl+C`：随时退出并清理音频与连接

---

## 6. 命令行参数

| 参数 | 默认值 | 说明 |
|---|---|---|
| `--region {beijing,singapore}` | `beijing` | 服务区域（可用 `QWEN_REGION` 设默认） |
| `--workspace ID` | `QWEN_WORKSPACE_ID` | 百炼业务空间 ID，**必填** |
| `--api-key KEY` | `DASHSCOPE_API_KEY` | 百炼 API Key，**必填** |
| `--voice NAME` | `Tina` | 朗读音色 |
| `--no-screen` | 关 | 不给模型看屏幕（不抓图、不推帧） |
| `--yes` | 关 | 自动批准本次会话的全部桌面操作 |
| `--vad-silence MS` | `500` | 说完后静音多少毫秒算一问结束（限制 200–2000，越小越快） |

> 模型名写死在常量 `MODEL = "qwen3.8-omni-flash-realtime"`，想换模型改这一行即可。

---

## 7. 可用工具

共 10 个，全部由 `tool_worker` 线程执行，结果通过 `function_call_output` 回传。**所有鼠标坐标都是"截图（图像）像素"坐标**（截图最长边缩放到 1280×720 以内），程序内部换算到真实屏幕像素。

| 工具 | 参数 | 作用 | 是否需要批准 |
|---|---|---|---|
| `get_desktop_state` | — | 返回截图尺寸、真实屏幕尺寸、鼠标当前位置（截图坐标） | 否（只读） |
| `open_url` | `url` | 在 Chrome（找不到则默认浏览器）打开 http/https 网址 | 是 |
| `search_web` | `query` | 用必应搜索关键词（`https://www.bing.com/search?q=...`） | 是 |
| `move_mouse` | `x`, `y` | 移动鼠标 | 是 |
| `click_mouse` | `x`, `y`, `button`=left/right, `clicks`=1/2 | 单击/双击 | 是 |
| `scroll_mouse` | `amount`（-5..5）, `x`, `y`（可选） | 在指定位置滚动滚轮 | 是 |
| `type_text` | `text`（≤300 字符） | 用剪贴板粘贴的方式在当前焦点输入框输入文本（支持中文） | 是 |
| `press_key` | `key` | 按一个白名单按键 | 是 |
| `hotkey` | `keys` | 执行一个白名单快捷键 | 是 |
| `wait_seconds` | `seconds`（0.5–10） | 等待页面/应用加载，结束后立刻推一帧最新屏幕 | 否 |

**按键白名单**：`enter tab space backspace delete esc escape up down left right home end pageup pagedown shift ctrl alt win capslock f1–f12`

**快捷键白名单**：`ctrl+c ctrl+v ctrl+x ctrl+a ctrl+z ctrl+y ctrl+s ctrl+f ctrl+p ctrl+t ctrl+w ctrl+l ctrl+r ctrl+shift+t alt+tab ctrl+tab ctrl+shift+tab`

非白名单按键/快捷键、非 http(s) 网址、超过 300 字符的文本、未知工具名一律直接抛错回给模型，不会执行。没有 shell、文件读写、进程管理类工具。

---

## 8. 一轮任务是怎么跑的

1. **建连**：`connect()` 连接 WebSocket，等 `session.created`，发送 `session.update`（模态 `text+audio`、输入 PCM 16 kHz s16le 单声道、输出 PCM 24 kHz、音色、系统指令、`tools`、`turn_detection`），等 `session.updated`。
2. **听**：`mic_loop` 以 64 ms 帧上行音频，记录 `last_audio_ts`、置 `audio_started=True`；服务端 `semantic_vad_ec` 在静音 `--vad-silence` 毫秒后断句并自动开启一轮回答。
3. **看**：`audio_started` 之后 `screen_loop` 每秒推 1 帧（`input_image_buffer.append`，base64 JPEG）。
4. **想 & 说**：模型流式返回文字/语音。`response.audio_transcript.delta`、`response.text.delta` 打印到终端；`response.audio.delta` 解码进播放队列，由 `player_loop` 播到扬声器。`response.created` 到来时会清空旧队列（打断/丢弃上一段没播完的音频）。
5. **做**：收到 `response.function_call_arguments.done` 就丢进 `tool_q`，`tool_worker` 解析参数、过审批、执行；把结果作为 `function_call_output` 回填，再发 `response.create` 让模型继续（模型会说下一步，或调下一个工具）。
6. **验证**：每次会改动画面的工具执行完都会调用 `push_screen()` 立刻补推一帧，模型下一轮回答就能看到操作结果。
7. **收尾**：`response.done` 打印 `[本轮完成]`；`Ctrl+C` 时停止所有线程、关闭音频流与 WebSocket、`audio.terminate()`。

### 关键实现细节

- **图片必须在音频之后**：服务端要求"最近有音频上行"时才接受图片，否则会报 `append image before append audio`。因此 `push_screen()` 在 `audio_started=False` 或距上次音频超过 1 秒时直接跳过，`receive_loop` 也会静默忽略这条良性错误。
- **截屏规格**：抓主屏（`mss.monitors[1]`）→ `thumbnail((1280, 720))` → JPEG 质量从 75 开始每次 -10，直到体积 ≤ 190 KB（最低质量 35）。
- **坐标换算**：模型给的是截图坐标，`to_screen()` 按真实屏幕/截图比例换算并夹到屏幕范围内；`get_desktop_state` 用 `to_frame()` 反向报告鼠标位置。
- **鼠标安全闸**：`pyautogui.FAILSAFE = True`，鼠标快速甩到屏幕左上角会触发 `FailSafeException` 中断当前动作；`PAUSE = 0.05` 秒以降低多步操作的累计延迟。
- **音频缓冲**：`CHUNK = 1024`（16 kHz 下约 64 ms）保证 VAD 断句与回复及时；更大的块会让断句和回复整体延后。
- **工具在独立线程执行**：等待工具（例如 `wait_seconds`、浏览器启动）时音频与事件循环不会卡住。

---

## 9. 安全与隐私

- **无危险工具**：没有 shell、文件读写、注册表、软件安装、进程管理；`open_url` / `search_web` 只允许 `http://` / `https://`，拒绝 `file://`、`javascript:` 等；按键、快捷键走白名单（`win+r`、`ctrl+shift+esc` 等被禁止，单独 `win` 仅打开开始菜单）。
- **先审批再执行**：默认每个桌面操作都要在终端确认；`a` 一次性放开本次会话；只有 `--yes` 才全自动。
- **模型提示约束**：系统指令要求每次只调用一个桌面操作工具、坐标必须来自截图、优先用 `open_url`/`search_web` 而非点图标，并禁止处理密码、验证码、支付信息，禁止购买/付款/转账/删除文件/安装软件/运行命令/绕过登录。
- **数据去向**：麦克风音频、屏幕截图、以及对话文本全部发往阿里云百炼；不落盘，终端打印除外。
- **建议**：使用前关闭聊天、邮箱、网银等敏感窗口，不要在屏幕上展示或输入密码、验证码、支付信息。

---

## 10. 终端输出标记

| 标记 | 含义 |
|---|---|
| `[连接] qwen3.8-omni-flash-realtime / beijing` | 正在建连 |
| `[成功] Realtime 会话已建立，桌面 Agent 就绪。` | `session.update` 被接受 |
| `[麦克风] 正在监听。对电脑说出任务；Ctrl+C 退出。` | 麦克风线程启动 |
| `[屏幕] 已关闭` | 使用了 `--no-screen` |
| `[Qwen] …` | 模型本轮流式输出的文字稿（`response.created` 开始） |
| `[工具结果 0.35s] move_mouse: {...}` | 工具耗时与返回内容 |
| `[操作请求] …` / `确认执行？` | 等待 `y`/`a`/`n` 批准 |
| `[本轮完成]` | `response.done` |
| `[服务端错误] …` | 服务端 error 事件（`append image before append audio` 除外，会被静默忽略） |
| `[麦克风错误]` / `[播放错误]` / `[屏幕错误]` / `[接收异常]` | 本地设备或线程异常 |
| `[连接关闭]` | WebSocket 被对端关闭 |
| `[退出] 已清理音频和网络资源。` | 正常退出 |

---

## 11. 常见问题排查

| 现象 | 原因 / 解决 |
|---|---|
| `[启动失败] 请设置 QWEN_WORKSPACE_ID` | 本脚本要求业务空间 ID：设置环境变量或加 `--workspace <ID>` |
| `[启动失败] 请设置 DASHSCOPE_API_KEY` | 设置环境变量或 `--api-key` |
| `[依赖缺失] No module named 'pyaudio'` | `py -m pip install -r requirements.txt` |
| `[启动失败] Unsupported turn_detection.type` / VAD 相关报错 | `semantic_vad_ec` 只属于 `qwen3.8-omni-flash-realtime`；若换了 `MODEL` 常量，需要同步把 `turn_detection` 改成目标模型支持的类型（如 `server_vad`） |
| 音色报错 / `voice does not exist` | `--voice` 传入了模型不支持的音色，换成该模型支持的音色名（如 `longanqian`） |
| `[服务端错误]` 提示 `append image before append audio` | 良性错误，已自动忽略；通常出现在刚连上还没推音频时 |
| 说了话没反应 / 断句很慢 | 确认系统麦克风可用、没被占用；调小 `--vad-silence`（如 300）；另外大块音频会拖慢断句，`CHUNK` 已是 1024 |
| 听到自己在说话 / 模型自问自答 | 没有回声消除的耳机/外放场景可能自激，建议戴耳机，或加 `--no-screen` 并从安静环境开始 |
| 看屏幕慢或模型说没看到画面 | 确认没加 `--no-screen`，且麦克风正常上行（`audio_started` 依赖它） |
| `[播放错误]` | 默认输出设备异常或被占用，检查扬声器设置 |
| `[连接关闭]` 立刻退出 | Key/业务空间无权限、欠费或模型名不可用；换 `--region singapore` 试试国际站 |
| 想连更快的网络/延迟 | 选就近的 `--region`；`--vad-silence 300` |

---

## 12. 与 `deepseek_audio_cli.py`（拆分版）的区别

| | `qwen_omni_cli.py`（本文件） | `deepseek_audio_cli.py` |
|---|---|---|
| 思考/看图模型 | `qwen3.8-omni-flash-realtime` | DeepSeek `deepseek-flash` |
| 语音连接 | 1 条：识别、回答、朗读、工具调用同一会话 | 2 条：识别会话（`text`）+ 朗读会话（`text+audio`，`turn_detection=null`） |
| 截图方式 | `input_image_buffer.append` 推流（1 FPS + 操作后补帧） | 截图作为 DeepSeek 消息内容（每轮 + 操作后，最新 2 张） |
| 需要的 Key | `DASHSCOPE_API_KEY` | `DASHSCOPE_API_KEY` + `DEEPSEEK_API_KEY` |
| 业务空间 ID | **必需** | 可选 |
| VAD | 固定 `semantic_vad_ec`（可用 `--vad-silence` 调静音时长） | `--vad` 可选，模型不支持自动回退 |
| 默认音色 | `Tina` | `longanqian` |
| 打断（barge-in） | 支持（`response.created` 时清空待播音频） | 不支持，朗读期间麦克风静音防回声 |
| 多步兜底 | 由模型自行决定是否继续，无步数上限 | `--max-steps`（默认 12） |
| 键盘调试输入 | 无（只能语音或改代码） | `--text-in` |

两者共用同一套工具定义、白名单、审批逻辑、坐标换算和截图压缩策略。

---

## 13. 已知限制

- 单会话模式：模型一边说一边调工具，回答里可能出现"我先打开浏览器…"之类的过程播报，比拆分版啰嗦。
- 没有步数上限，理论上模型可能反复尝试同一个操作（靠 VAD 打断或 `Ctrl+C` 停止）。
- 只抓主显示器，窗口最小化/被遮挡时模型看不到。
- 外放 + 没有回声消除时，模型的朗读可能被麦克风收回去，导致"自问自答"；建议戴耳机。
- 模型名固定为 `qwen3.8-omni-flash-realtime`，换模型要同时改 `MODEL` 与 `turn_detection`（`semantic_vad_ec` 并非所有模型都支持）。
- 仅面向 Windows（依赖 `pyautogui` 的 Windows 行为、剪贴板粘贴输入中文、Chrome 路径探测）。


