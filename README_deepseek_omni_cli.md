# deepseek_audio_cli.py — DeepSeek 大脑 + Qwen 语音的 Windows 桌面 Agent

单文件 Windows 命令行桌面智能体：**用嘴下达任务，它看着你的屏幕，自己动鼠标键盘把事做完，再用语音把结果念给你听。**

- **大脑**：DeepSeek Chat Completions（`deepseek-flash`，OpenAI 兼容协议，支持视觉 + Function Calling）
- **耳朵/嘴巴**：阿里云百炼 Qwen realtime 语音（`qwen-audio-3.1-realtime-flash`，WebSocket）

> 同一目录下还有单模型版本 `qwen_omni_cli.py`（识别/思考/朗读/工具全在一个 realtime 会话里），文档见 [`README_qwen_omni_cli.md`](README_qwen_omni_cli.md)。

---

## 1. 它能做什么

- 🎤 **语音输入**：麦克风持续上行，服务端 VAD 自动断句，说完就执行
- 👀 **看屏幕**：每轮任务、以及每次会改变画面的工具执行后，自动抓一张截图给 DeepSeek（模型真的"看到"了你屏幕上的变化）
- 🖱️ **操作电脑**：移动/点击/滚动鼠标、输入文字、按键、快捷键、打开网址、网页搜索
- 🗣️ **语音回答**：DeepSeek 的最终答复由 Qwen 朗读出来（24 kHz PCM 播放）
- 🔁 **多步自主执行**：一个任务最多连续调用 `--max-steps`（默认 12）次工具，每步之间都会重新看屏幕验证结果
- 🛡️ **安全限制**：没有命令行/任意文件工具，只允许 http(s) 网址和白名单按键，默认每个桌面操作都要你确认

---

## 2. 架构

```
                      ┌────────────── 你的 Windows 桌面 ──────────────┐
                      │ 麦克风 16kHz PCM              扬声器 24kHz PCM │
                      └───────┬───────────────────────────────▲───────┘
                              │ 64ms 帧                            │
                              ▼                                    │
                ┌────────────────────────────┐      ┌────────────┴──────────────────┐
                │ 耳朵 RealtimeSession        │      │ 嘴巴 RealtimeSession          │
                │ qwen-audio-3.1-realtime-... │      │ qwen-audio-3.1-realtime-...  │
                │ modalities=["text"]         │      │ modalities=["text","audio"]  │
                │ turn_detection=server_vad   │      │ turn_detection=None          │
                └─────────────┬──────────────┘      └────────────▲──────────────────┘
                              │ 转写文本                          │ 最终答复文本
                              ▼                                  │
                         ┌─────────┐                             │
                         │ turn_q  │                             │
                         └────┬────┘                             │
                              │                                  │
                              ▼                                  │
                ┌─────────────────────────────┐                  │
                │ 大脑 DeepSeek deepseek-flash │──────────────────┘
                │ /chat/completions + 10 tools │
                └─────────────┬───────────────┘
                              │ tool_calls
                              ▼
                ┌─────────────────────────────┐
                │ 本地工具执行（审批 → 执行）     │
                │ 鼠标 / 键盘 / 浏览器 / 等待    │
                └─────────────────────────────┘

   截图：每轮任务开始时抓一张，执行过会改动画面的工具后再抓一张（JPEG ≤ 190KB）
```

要点：

- **两个实时语音连接**：耳朵只做语音转写（`text` 模态，不朗读）；嘴巴只做朗读（`turn_detection: null`，由程序主动请求，不会被麦克风触发）。
- **防回声**：大脑规划或朗读期间程序处于 `busy` 状态，麦克风不上行、期间收到的转写直接丢弃，避免把朗读声当作用户在说话。
- **DeepSeek 只用标准库**：`urllib.request` 直连，不需要安装 `openai` 包。

---

## 3. 环境要求与安装

- Windows 10/11，Python 3.9+（3.11 已验证）
- 可用的麦克风和扬声器
- 两个 API Key：阿里云百炼（`DASHSCOPE_API_KEY`）+ DeepSeek（`DEEPSEEK_API_KEY`）

```powershell
py -m pip install -r requirements.txt
```

`requirements.txt` 内容：

```
websocket-client
PyAudio
mss
Pillow
pyautogui
pyperclip
```

> 缺少依赖时脚本会打印 `[依赖缺失]` 并提示上面这条安装命令后退出。

---

## 4. 环境变量

| 变量 | 说明 | 默认值 |
|---|---|---|
| `DASHSCOPE_API_KEY` | 百炼 API Key（语音识别 + 朗读），**必填** | — |
| `DEEPSEEK_API_KEY` | DeepSeek API Key（大脑），**必填** | — |
| `QWEN_REGION` | 语音区域：`beijing` / `singapore` | `beijing` |
| `QWEN_WORKSPACE_ID` | 百炼业务空间 ID（账号要求业务空间绑定时填） | 不填则用地域公共地址 |
| `QWEN_VOICE_MODEL` | 语音 realtime 模型 | `qwen-audio-3.1-realtime-flash` |
| `QWEN_VOICE` | 朗读音色 | `longanqian` |
| `QWEN_VAD` | 端点检测类型：`server_vad` / `smart_turn` / `smart_turn_v2` | `server_vad` |
| `DEEPSEEK_BASE_URL` | DeepSeek API 地址 | `https://api.deepseek.com` |
| `DEEPSEEK_MODEL` | 大脑模型（需支持图片和工具调用） | `deepseek-flash` |

所有环境变量都可以用同名命令行参数覆盖（见下一节）。

---

## 5. 快速开始

```powershell
# 1) 设置两个 Key
$env:DASHSCOPE_API_KEY = "sk-..."     # 阿里云百炼：语音识别 + 朗读
$env:DEEPSEEK_API_KEY  = "sk-..."     # DeepSeek：大脑

# 2) 先用键盘输入跑通（不开麦克风），自动批准所有操作
py deepseek_audio_cli.py --text-in --yes
#    出现 [就绪] 后直接输入任务，例如：
#    > 打开必应搜索 moonbit，然后告诉我第一条结果的标题
#    > 把鼠标移到屏幕中间

# 3) 键盘链路没问题后，换成语音
py deepseek_audio_cli.py
#    [就绪] 请说出任务。
#    > （对着电脑说）打开记事本，输入今天的日期
```

启动后会打印一段横幅，包含当前大脑模型、语音模型、VAD、截图开关、审批模式和隐私提示。

### 审批交互

默认每个会改动桌面的操作都要人工确认（终端里输入）：

```
[操作请求] 在截图坐标 (640, 360) 单击鼠标left键
确认执行？ [y]本次允许 / [a]本次会话后续操作均允许 / [n]拒绝
>
```

- `y`：只允许这一次
- `a`：本次会话后续所有桌面操作都不再询问
- `n`（或其他任意输入）：拒绝，拒绝结果会作为 `{"ok": false, "denied": true}` 告诉模型，模型会换方案或来问你
- `--yes`：启动即自动批准全部操作
- `Ctrl+C`：随时退出

---

## 6. 命令行参数

| 参数 | 默认值 | 说明 |
|---|---|---|
| `--region {beijing,singapore}` | `beijing` | 语音服务区域（新加坡用 `singapore`） |
| `--workspace ID` | 无 | 百炼业务空间 ID；提供时连接 `wss://{id}.{region}.maas.aliyuncs.com/...`，否则用地域公共地址 |
| `--api-key KEY` | `DASHSCOPE_API_KEY` | 百炼 API Key（语音） |
| `--voice-model NAME` | `qwen-audio-3.1-realtime-flash` | 语音 realtime 模型名 |
| `--voice NAME` | `longanqian` | 朗读音色（随模型而定，常用：`longanqian`、`longanxiaoxin`、`longanlingxi` 等） |
| `--deepseek-api-key KEY` | `DEEPSEEK_API_KEY` | DeepSeek API Key |
| `--deepseek-base URL` | `https://api.deepseek.com` | DeepSeek API 地址（兼容网关时改这里） |
| `--deepseek-model NAME` | `deepseek-flash` | 大脑模型（必须支持图片输入与工具调用） |
| `--thinking {enabled,disabled}` | `disabled` | DeepSeek 思考模式；语音场景建议 `disabled`（延迟低），复杂任务可试 `enabled` |
| `--timeout SEC` | `90` | DeepSeek 单次请求超时（限制 10–600） |
| `--max-steps N` | `12` | 单轮任务最多调用多少次工具（限制 1–30） |
| `--no-screen` | 关 | 不截图、不给模型看屏幕（纯语音问答/盲操作） |
| `--text-in` | 关 | 不开麦克风，改用终端键盘输入任务（调试用，仍会语音朗读回复） |
| `--yes` | 关 | 自动批准本次会话的全部桌面操作 |
| `--vad {server_vad,smart_turn,smart_turn_v2}` | `server_vad` | 语音端点检测类型；模型不支持时程序自动回退到 `server_vad` |
| `--vad-silence MS` | `500` | 说完后静音多少毫秒算一问结束（限制 200–2000，越小越快） |

---

## 7. 可用工具

模型拿到的工具共 10 个（与单模型版一致）。**所有鼠标坐标都是"截图（图像）像素"坐标**（截图被缩放到最大 1280×720），程序内部会换算到真实屏幕像素，所以模型不需要知道自己屏幕的分辨率。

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
| `wait_seconds` | `seconds`（0.5–10） | 等待页面/应用加载，结束后立刻附上新截图 | 否 |

**按键白名单**：`enter tab space backspace delete esc escape up down left right home end pageup pagedown shift ctrl alt win capslock f1–f12`

**快捷键白名单**：`ctrl+c ctrl+v ctrl+x ctrl+a ctrl+z ctrl+y ctrl+s ctrl+f ctrl+p ctrl+t ctrl+w ctrl+l ctrl+r ctrl+shift+t alt+tab ctrl+tab ctrl+shift+tab`

不在白名单里的按键/快捷键、非 http(s) 网址、超过 300 字符的文本、未知工具名，一律直接抛错返回给模型，不会执行。没有 shell、文件读写、进程管理类工具。

---

## 8. 一轮任务是怎么跑的

1. **听**：麦克风按 64 ms 一帧（16 kHz / 16-bit / 单声道）上行到识别会话；服务端 VAD 检测到 `--vad-silence` 毫秒静音就断句，把转写文本发回来。程序用 `clean_transcript()` 去掉引号、`用户说：`之类的多余前缀，文本进入任务队列。
2. **屏蔽回声**：任务开始时程序进入 `busy` 状态，麦克风停止上行；这期间如果识别会话还送来文本会打印 `[忽略] 上一轮尚未结束…` 并丢弃。
3. **看**：抓一张当前主屏（缩放到最大 1280×720，JPEG 质量 75 起、超过 190 KB 自动逐级降质量），连同历史消息一起发给 DeepSeek：`user` 消息 = `用户说：<文本>` + 截图。
4. **做**：DeepSeek 如果返回 `tool_calls`，程序逐个执行（先过审批），把结果作为 `role:"tool"` 消息回填。**只要这一步调用过会改变画面的工具**（`open_url`、`search_web`、`wait_seconds`、`move_mouse`、`click_mouse`、`scroll_mouse`、`type_text`、`press_key`、`hotkey`），就立刻再抓一张最新截图塞进这条工具结果里，附上一句"以上是操作完成后的最新桌面截图，请据此验证结果并决定下一步。"，让模型看一眼再决策。最多循环 `--max-steps` 次。
5. **说**：模型不再调工具时，取它的文本作为最终答复，交给朗读会话（`conversation.item.create` + `response.create`）念出来；等 `response.done` 并且播放队列清空后再解除 `busy`，麦克风重新上行。
6. **收尾**：只保留最新 2 张截图（更早的替换为文字 `[较早的截图已省略]`）；历史超过 40 条时在"上一条 user 消息"处整段裁掉最早的对话，保证 `tool_calls` 与 `tool` 消息永远成对，不会出现孤立的工具结果。

异常兜底：DeepSeek 请求失败会打印 `[失败] …` 并语音说"抱歉，我这边出了点问题，请再说一次。"；超过最大步数会语音说"这一步做得太多了，我先停下来。要我继续吗？"。

---

## 9. 上下文与成本控制

| 机制 | 取值 | 说明 |
|---|---|---|
| 截图分辨率 | 最长边 1280×720 | `Image.thumbnail` 等比缩放 |
| 截图大小 | JPEG ≤ 190 KB | 质量从 75 开始，每次 -10，最低 35 |
| 保留截图数量 | 最近 2 张 | `KEEP_IMAGES = 2`，更早的变成 `[较早的截图已省略]` 文本 |
| 历史长度 | 40 条 | `MAX_MESSAGES = 40`，按 user 边界裁剪 |
| 单轮工具次数 | 12（`--max-steps`） | 防止模型陷入死循环 |
| 思考模式 | 关闭（`--thinking disabled`） | 语音场景降低首字延迟 |

每次模型请求最多只带 **2 张图**，其余都是文字，所以多轮使用下 token 增长可控。

---

## 10. 安全与隐私

- **无危险工具**：没有 shell、文件读写、注册表、软件安装、进程管理；`open_url` 只接受 `http://` / `https://`，拒绝 `file://`、`javascript:` 等；按键与快捷键走白名单（`win+r`、`ctrl+shift+esc` 这类被禁止，单独 `win` 只打开开始菜单）。
- **人工批准**：默认每个桌面操作都要确认；`a` 可在本次会话内一次性放行；`--yes` 才会全自动。
- **提示词约束**：系统提示明确禁止处理密码、验证码、支付信息，禁止购买/付款/转账/删除文件/改安全设置/绕过登录。
- **数据去向**：
  - 屏幕截图 → 发送给 **DeepSeek**；
  - 麦克风音频（以及需要朗读的文本）→ 发送给 **阿里云百炼**；
  - 没有本地日志落盘（终端打印除外）。
- **建议**：使用前把聊天记录、邮箱、网银等敏感窗口关掉，不要在屏幕上展示或输入密码、验证码、支付信息。

---

## 11. 终端输出标记

| 标记 | 含义 |
|---|---|
| `[听到] …` | 识别会话转写出的用户任务 |
| `[忽略] …` | 上一轮还没结束，丢弃的转写文本 |
| `[DeepSeek] …` | DeepSeek 返回的中间/最终文字 |
| `[工具结果 0.12s] name: {...}` | 工具执行耗时与返回内容 |
| `[操作请求] …` | 等待你 `y`/`a`/`n` 批准的桌面操作 |
| `[朗读] …` | 正在朗读的最终答复 |
| `[提示] …` | 达到最大步数、VAD 回退、音色不受支持等提示 |
| `[授权] …` | 输入 `a` 后本次会话不再逐项确认 |
| `[失败] …` | 本轮处理异常（同时会语音报错） |
| `[朗读超时] 没有收到朗读响应` | 朗读会话超时未返回 `response.done` |
| `[键盘输入] …` | `--text-in` 模式下等待键盘输入任务 |
| `[语音连接·识别]` / `[语音连接·朗读]` | 正在建立两条 realtime 连接 |
| `[成功] 语音通道（识别/朗读）已建立，VAD=…` | `session.update` 被接受 |
| `[就绪] 请说出任务。` | 所有线程启动完毕，可以开始说话 |
| `[退出] 已清理音频和网络资源。` | 正常退出 |

---

## 12. 常见问题排查

| 现象 | 原因 / 解决 |
|---|---|
| `Unsupported turn_detection.type: 'semantic_vad_ec'` | 该 VAD 类型属于其它语音模型。本脚本默认已用 `server_vad`，且模型不支持时会自动回退；也可手动 `--vad smart_turn_v2` 或 `--vad server_vad` 再试 |
| `The specified voice does not exist. Supported voices are: longanqian, …` | 音色名不对，本模型用 `--voice longanqian` / `--voice longanxiaoxin` 等 |
| `[依赖缺失] No module named 'pyaudio'` | `py -m pip install -r requirements.txt` |
| `请设置 DASHSCOPE_API_KEY（语音识别/朗读用）` / `请设置 DEEPSEEK_API_KEY（大脑用）` | 对应环境变量或 `--api-key` / `--deepseek-api-key` 没设置 |
| 连接被拒或鉴权失败 | 账号要求使用业务空间时加上 `--workspace <业务空间ID>`；国际站用 `--region singapore` |
| `DeepSeek HTTP 401/402/404` | Key 无效、余额不足、模型名不存在（用 `--deepseek-model` 换） |
| `DeepSeek 网络错误` | 网络/代理问题，或 `--timeout` 太短（复杂截图可调大到 120） |
| 说了话没反应 | 麦克风没有被系统/其他程序占用；Windows 设置 → 隐私 → 麦克风，允许桌面应用访问；也没用过小声或离麦太远 |
| 识别断句太慢/太快 | 调 `--vad-silence`（默认 500，越小越快） |
| 朗读没声音 | 检查默认输出设备；`[朗读服务错误]` 会打印服务端原因 |
| 模型看不见屏幕 | 没加 `--no-screen` 的情况下检查 `[屏幕错误]`；远程桌面/多显示器时只抓主屏 |
| 想让模型更聪明/更慢 | `--thinking enabled`、`--max-steps 20` |

---

## 13. 与 `qwen_omni_cli.py`（单模型版）的区别

| | `deepseek_audio_cli.py`（本文件） | `qwen_omni_cli.py` |
|---|---|---|
| 思考/看图模型 | DeepSeek `deepseek-flash` | Qwen `qwen3.8-omni-flash-realtime`（同一会话里完成） |
| 语音连接 | 2 条：识别会话（`text` 模态）+ 朗读会话（`text+audio`，`turn_detection=null`） | 1 条：识别、回答、朗读、工具调用全在一个会话 |
| 截图方式 | 图片作为 DeepSeek 消息内容随请求发送（每轮 + 每次操作后） | `input_image_buffer.append` 推流（每秒 1 帧 + 每次操作后） |
| 需要的工作空间 ID | 可选 | **必需**（`QWEN_WORKSPACE_ID`） |
| 需要的 Key | `DASHSCOPE_API_KEY` + `DEEPSEEK_API_KEY` | 只需 `DASHSCOPE_API_KEY` |
| 语音模型名 | 可配 `--voice-model`（默认 `qwen-audio-3.1-realtime-flash`） | 固定 `qwen3.8-omni-flash-realtime`（改 `MODEL` 常量） |
| VAD 类型 | `--vad` 可选，默认 `server_vad`，模型不支持时自动回退 | 固定 `semantic_vad_ec` |
| 默认音色 | `longanqian` | `Tina` |
| 打断（barge-in） | 不支持，朗读期间麦克风静音 | 支持，新回答到来时丢弃未播完的音频 |
| 调试开关 `--text-in` | 有 | 无 |

两者共用同一套工具定义、白名单、审批逻辑、坐标换算（截图坐标 ↔ 真实屏幕像素）和截图压缩策略，行为一致。

---

## 14. 已知限制

- 单轮串行：朗读期间不接受新任务（防回声设计），说完再继续。
- 只抓主显示器，窗口最小化/被遮挡时模型看不到。
- 记忆只在内存中（进程退出即清空），没有持久化会话。
- 不识别"停止"类语音指令，只能等当前任务结束或 `Ctrl+C`。
- 依赖模型自身的视觉判断，小字号文字/深色主题可能识别不准；坐标是模型给的，可能点偏，靠"操作后看截图"自我纠正。
- 仅面向 Windows（依赖 `pyautogui` 的 Windows 行为、剪贴板粘贴输入中文、Chrome 路径探测）。
