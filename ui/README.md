# kb UI (Klein Bottle)

`ui/` 是 kb 的跨平台桌面界面，使用社区项目 **[MoUI](https://github.com/wzzc-dev/MoUI)（`wzzc-dev/moui@0.11.2`）+ Skia 渲染器**，一套 MoonBit 代码同时提供 Windows / macOS / Linux 原生窗口。

<p align="center"><img src="../assets/kb-logo.png" width="120" alt="kb logo"></p>

## 功能

- **状态 Logo（参考 Skydive）**：Idle / Listening / Thinking / Working / Paused / Can't find Search / Done，界面内 MoUI Canvas 矢量绘制，`assets/states/` 同时提供 PNG/ICO/SVG；点击 `Use` 可预览/设为当前状态并同步托盘图标
- **实时语音 & Computer Use 面板（Windows 优先，Skydive-style）**：`kb-agent`（常驻会话、NDJSON stdio）、`kb-voice`（本地 Windows SAPI 中文识别）、Companion Overlay（置顶/点击穿透/不进入截图）、Talk / Pause / Stop、`Ctrl+Shift+Space` 热键（复用 `justjavac/global_hotkey`）、实时字幕与活动日志、5 秒确认倒计时、barge-in、任务中 steering、真实键鼠接管暂停；默认 dry-run + offline fake，勾选 `Live control` 才注入真实输入。详见 [`docs/REALTIME.md`](../docs/REALTIME.md)
- **模型切换与多供应商**：`Model` 输入框 + `Apply model` 支持 `vendor:model`（deepseek / qwen / doubao / zhipu / moonshot / openai / gemini / openai-compatible / gemini-live / openai-realtime / qwen-realtime / fake）；状态区显示当前模型、请求模型与 API Key 是否配置（不显示值）
- **错误反馈与日志诊断**：agent/voice 错误显示在 `Error / 诊断` 面板（错误信息 + 中文建议 + 日志路径）；`Copy diagnostics` 用 `justjavac/clipboard` 复制诊断包，`Dismiss` 关闭；Activity log 标题显示 `%LOCALAPPDATA%\kb\logs\agent-<pid>.jsonl` 路径，可配合 `scripts/auto_iterate.py` 做日志驱动迭代
- **生态复用**：开机自启用 `moonbit-community/proton_auto_launch`（identifier `kb`），Windows 无控制台窗口用 `justjavac/windows_subsystem`（PE subsystem=GUI），诊断复制用 `justjavac/clipboard`；托盘/Overlay/键鼠接管钩子/语音 helper 无合适库或与 MoUI 事件循环冲突，保留最小自定义 C/C# FFI。完整调研表与「不重复造轮子，没有就自己写 FFI」原则见根 [`README.md`](../README.md)
- **Windows 系统托盘小图标**：`native_tray.c` 用 `Shell_NotifyIconW` 创建，可设置跟随状态 / 经典 logo / 隐藏；左键唤起窗口，右键菜单 Open kb / Talk·Mute / Pause·Resume / Stop task / Exit；关闭窗口默认隐藏到托盘继续运行（托盘菜单 Exit 才真正退出，隐藏托盘图标时关闭窗口会正常退出）；可勾选 “Start kb when Windows starts” 写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 实现登录后自动显示托盘图标；设置持久化到 `%LOCALAPPDATA%\kb\ui-settings.txt`
- 经典 Klein Bottle **logo**（`assets/kb-logo.svg/png`）
- **多供应商注册表**：支持 Chat Completions（deepseek / qwen / doubao / zhipu / moonshot / openai / gemini / openai-compatible）、Realtime WebSocket（gemini-live / gemini-3.8-live / openai-realtime / openai-live / qwen-realtime / grok-voice / nova-sonic / azure-voice-live / doubao-realtime / baidu-realtime）和离线 `fake:demo`；实时面板显示当前模型与 key 状态
- DeepSeek key 是否设置（只显示 `set / missing`，不显示值）、base URL、平台、runs 目录
- **kb CLI 自动定位**：`KB_CLI` → `../_build/.../cmd/main/main.exe` → `_build/...` → `PATH`；也可在界面里编辑并 Refresh
- **Task 输入框 + Run dry-run**：勾选 `Offline demo`（默认）时使用 `fake:demo`，不联网、不花钱；取消勾选后跟随上方 Model 配置的 `vendor:model`（使用对应 provider 的 API key）
- 输出区显示 CLI 日志、计时表和退出码
- 旧版 `Run dry-run` 只运行 dry-run；实时面板默认 dry-run，`Live control` 才注入真实输入；macOS/Linux 的实时子进程桥/Overlay/语音目前为 stub，仍可用旧版 CLI dry-run 与状态预览

进程边界：旧版面板通过 `kb run --provider ... --text-file <临时文件> --max-turns 3 --quiet` 调用 MoonBit 核心 CLI（`app/native_runner.c` 在 Windows 用 `CreateProcessW`，macOS/Linux 用 `popen`）；实时面板由 `app/native_agent.c` 启动同目录/开发路径的 `kb-agent.exe` 与 `kb-voice.exe`，20Hz timer（托盘宿主窗口主线程 `SetTimer`，`app/native_tray.c`）轮询 NDJSON 事件；`app/native_overlay.c` 绘制 Companion Overlay（同主线程创建/更新）；`app/native_tray.c` 提供 Windows 托盘、全局热键 `Ctrl+Shift+Space`、`Esc×2` 检测、低级键鼠接管钩子、关闭到托盘与右键 Exit 真正退出、设置读写（macOS/Linux 为 stub）。

## 运行

先构建 kb CLI（在仓库根目录）：

```powershell
moon build --release
moon build src/cmd/agent --target native
powershell -NoProfile -ExecutionPolicy Bypass -File tools\voice\build-voice.ps1
```

然后按平台运行（Windows 脚本会自动 `moon update`、构建 debug agent/voice helper（若缺失）、构建 UI、复制 Skia 需要的 `icudtl.dat`）：

```powershell
# Windows (PowerShell)
.\ui\scripts\run_windows.ps1

# macOS
sh ui/scripts/run_macos.sh

# Linux
sh ui/scripts/run_linux.sh
```

也可以手动构建指定平台（在 `ui/` 目录下）：

```powershell
moon update
moon build windows_skia --target native   # 产物 _build/native/debug/build/windows_skia/windows_skia.exe
moon run windows_skia --target native
```

```bash
moon build macos_skia --target native
moon build linux_skia --target native
```

> Windows 手动运行 `windows_skia.exe` 前，需要把 `.mooncakes/wzzc-dev/moui_skia` 缓存里的 `icudtl.dat` 复制到 exe 同目录（脚本已自动处理），否则 Skia 会输出 `SkLoadICU: datafile ... icudtl.dat is missing` 警告。
>
> Linux 需要 MoUI 要求的 GTK3 / GLib 等系统开发库；macOS 需要 Xcode Command Line Tools；Windows 需要 MSVC（MoonBit native 工具链）。

## 测试

```powershell
cd ui
moon test app --target native
```

4 个测试：通过 C runner 真正调用 kb CLI 跑通 `fake:demo`、Model 状态更新、旧版 dry-run 跟随配置 provider 且欢迎文案列出完整 registry，以及实时 agent 事件对 state / transcript / confirm 的更新。

真实桌面 UI 的端到端基准（启动、切 `fake:demo`、问候、状态卡 Use、Run dry-run、错误诊断/复制、关闭到托盘 + 右键 Exit、持久化非空闲状态启动）与 RSI 工作流见根目录 README「E2E / RSI 基准测试」一节、`scripts/e2e_benchmark.py` 和 skill `.opencode/skills/kb-e2e-rsi/SKILL.md`；手动探查可用 `scripts/ui_probe.ps1`。

## Windows MSI

仓库提供 `packaging/windows/build-msi.ps1`（WiX 5，per-user 安装包），安装后会在**桌面**和**开始菜单**创建带 kb 图标的快捷方式 `kb (Klein Bottle)`，并安装到 `%LOCALAPPDATA%\Programs\kb`。见根目录 `README.md` 的「Windows 安装包（MSI）」一节。

## 目录

```
ui/
  moon.mod                 独立模块 retfings/kb_ui（依赖 moui、moui_skia_renderer、ffi、global_hotkey、proton_auto_launch、windows_subsystem）
  moon.work?               （不需要；在 ui/ 目录内独立构建）
  app/
    ffi.mbt                extern "C" FFI 声明与 decode_utf8
    state.mbt              KbState 定义、key/label/颜色/徽章映射
    settings.mbt           热键、autostart、provider/key 判定、设置持久化、托盘同步
    model.mbt              Rt / Model / Msg、with_model、Model::new、update、run_task
    runtime.mbt            JSON/发送辅助、overlay 同步、agent/voice 事件、轮询、start_shell/stop_shell
    logo_canvas.mbt        状态 Logo Canvas 绘制
    views.mbt              左侧文本/图标 helper、variant_if 与主 view 视图组件
    realtime_card.mbt      实时语音 & Computer Use 卡片（realtime_card）
    app.mbt                poll_timer_source / subscriptions / program 入口
    native_runner.c        跨平台子进程 runner（Windows CreateProcessW；POSIX popen）+ CLI 路径探测
    native_agent.c         实时子进程桥（kb-agent / kb-voice 管道队列）+ 20Hz timer
    native_overlay.c       Companion Overlay（置顶、点击穿透、SetWindowDisplayAffinity 排除截图）
    native_tray.c          Windows 托盘、热键、Esc×2、键鼠接管钩子、autostart、设置读写
    moon.pkg               依赖 moui、views、views/common @paint、services、json、utf8、env、ffi、global_hotkey、proton_auto_launch；native-stub
    app_wbtest.mbt         单测
  ../native_common.h       UI 与 kb-agent C stub 共享的 UTF-8/宽字符/文件探测 helper
  windows_skia/             Windows 入口（backend/windows + Skia D3D12/raster）
  macos_skia/               macOS 入口（backend/macos + Skia Metal/raster）
  linux_skia/               Linux 入口（backend/linux + Skia Wayland/raster）
  scripts/                  run_windows.ps1 / run_macos.sh / run_linux.sh
```

## 设计说明

- 选 MoUI 而不是 `native-gui` / `Lepus` / `justjavac/webview`：
  - `NoahLiu/native-gui@0.3.4` 在 Windows MSVC 下 `stub.c` 缺定义（`l1_note_set`）无法编译；
  - `lepus-apps/lepus@0.2.5` 依赖旧的 `moon.mod.json` 格式无法安装；
  - `justjavac/webview` 包内只带 Windows/macOS 动态库，Linux 缺 `libwebview.so`；
  - MoUI 0.11.2 的 `windows_skia` 在本机直接构建并通过，且官方声明 Windows/macOS/Linux/Web committed。
- UI 保持独立模块，不污染根模块 `kb` 的 CLI 构建和测试。
- 需要更高原生能力（托盘、全局快捷键、窗口置顶悬浮）时，可以继续在同一 `app/` 上叠加 MoUI 平台服务或后续接入系统托盘。
