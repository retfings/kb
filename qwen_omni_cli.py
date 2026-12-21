# -*- coding: utf-8 -*-
"""Qwen Omni Realtime - single-file Windows desktop CLI agent.

Features: live microphone, desktop vision, spoken replies, mouse/keyboard tools,
step-by-step agent execution and visual verification. No shell or arbitrary file tools.
"""
import os, json, time, base64, shutil, queue, argparse, threading, subprocess, webbrowser
from io import BytesIO
from urllib.parse import quote

try:
    import websocket
    import pyaudio
    import mss
    from PIL import Image
    import pyautogui
    import pyperclip
except ImportError as exc:
    print(f"[依赖缺失] {exc}")
    print("安装：py -m pip install websocket-client PyAudio mss Pillow pyautogui pyperclip")
    raise SystemExit(1)

MODEL = "qwen3.8-omni-flash-realtime"
# 64 ms mic frames: big chunks (3200 = 200 ms) delay turn detection and every reply.
IN_RATE, OUT_RATE, CHUNK = 16000, 24000, 1024
SCREEN_INTERVAL = 1.0
MAX_JPEG = 190 * 1024

# Deliberately narrow key allowlist: no OS/security shortcuts or arbitrary commands.
# "win" only opens the Start menu (win+r/win+x style combos stay blocked).
ALLOWED_KEYS = {
    "enter", "tab", "space", "backspace", "delete", "esc", "escape",
    "up", "down", "left", "right", "home", "end", "pageup", "pagedown",
    "shift", "ctrl", "alt", "win", "capslock", "f1", "f2", "f3", "f4", "f5",
    "f6", "f7", "f8", "f9", "f10", "f11", "f12",
}
# ctrl+l focuses the browser address bar; ctrl+r reloads. No shell/run dialogs.
ALLOWED_HOTKEYS = {
    "ctrl+c", "ctrl+v", "ctrl+x", "ctrl+a", "ctrl+z", "ctrl+y",
    "ctrl+s", "ctrl+f", "ctrl+p", "ctrl+t", "ctrl+w", "ctrl+l", "ctrl+r",
    "ctrl+shift+t", "alt+tab", "ctrl+tab", "ctrl+shift+tab",
}
# Only http(s) links may be opened, never local files or custom URL schemes.
ALLOWED_URL_SCHEMES = ("http://", "https://")
SEARCH_ENGINE = "https://www.bing.com/search?q="

CHROME_CANDIDATES = [
    r"%ProgramFiles%\Google\Chrome\Application\chrome.exe",
    r"%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe",
    r"%LocalAppData%\Google\Chrome\Application\chrome.exe",
]

TOOLS = [
    {"type": "function", "function": {"name": "get_desktop_state", "description": "获取桌面截图尺寸、真实屏幕尺寸和鼠标位置；屏幕图像会持续提供给你，坐标请按截图（图像）像素给出。", "parameters": {"type": "object", "properties": {}, "required": []}}},
    {"type": "function", "function": {"name": "open_url", "description": "在 Chrome（或默认浏览器）中打开一个 http/https 网址，例如打开搜索引擎或网站。无需找图标。", "parameters": {"type": "object", "properties": {"url": {"type": "string"}}, "required": ["url"]}}},
    {"type": "function", "function": {"name": "search_web", "description": "在 Chrome 中打开搜索引擎结果页，用关键词搜索（如：moonbit）。", "parameters": {"type": "object", "properties": {"query": {"type": "string", "maxLength": 200}}, "required": ["query"]}}},
    {"type": "function", "function": {"name": "move_mouse", "description": "将鼠标移动到屏幕坐标（使用截图像素坐标，系统自动换算到真实屏幕）。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}}, "required": ["x", "y"]}}},
    {"type": "function", "function": {"name": "click_mouse", "description": "在指定屏幕像素坐标单击或双击鼠标左键/右键。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "button": {"type": "string", "enum": ["left", "right"]}, "clicks": {"type": "integer", "enum": [1, 2]}}, "required": ["x", "y"]}}},
    {"type": "function", "function": {"name": "scroll_mouse", "description": "在屏幕指定位置滚动鼠标滚轮。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "amount": {"type": "integer", "minimum": -5, "maximum": 5}}, "required": ["amount"]}}},
    {"type": "function", "function": {"name": "type_text", "description": "在当前焦点输入框输入普通文本；最多 300 个字符。不要输入密码、验证码或支付信息。", "parameters": {"type": "object", "properties": {"text": {"type": "string", "maxLength": 300}}, "required": ["text"]}}},
    {"type": "function", "function": {"name": "press_key", "description": "按下一个允许的键，例如 enter、tab、esc、up、down、win（打开开始菜单）。", "parameters": {"type": "object", "properties": {"key": {"type": "string"}}, "required": ["key"]}}},
    {"type": "function", "function": {"name": "hotkey", "description": "执行有限白名单中的常见快捷键：ctrl+c/v/x/a/z/y/s/f/p/t/w/l/r、ctrl+shift+t、alt+tab、ctrl+tab、ctrl+shift+tab。ctrl+l 可聚焦浏览器地址栏。", "parameters": {"type": "object", "properties": {"keys": {"type": "string"}}, "required": ["keys"]}}},
    {"type": "function", "function": {"name": "wait_seconds", "description": "等待页面或应用完成加载，通常 1-2 秒即可（最多 10 秒），结束后会立即刷新屏幕。", "parameters": {"type": "object", "properties": {"seconds": {"type": "number", "minimum": 0.5, "maximum": 10}}, "required": ["seconds"]}}},
]

class DesktopAgent:
    def __init__(self, args):
        self.args = args
        self.ws = None
        self.ws_lock = threading.Lock()
        self.stop = threading.Event()
        self.audio = pyaudio.PyAudio()
        self.mic = self.speaker = None
        self.audio_started = False
        self.auto_approve = bool(getattr(args, "yes", False))
        self.action_count = 0
        self.shot_size = None  # (width, height) of the downscaled frame sent to the model
        self.last_audio_ts = 0.0
        self.mss_factory = getattr(mss, "MSS", None) or mss.mss
        self.play_q = queue.Queue()  # decoded PCM waiting to be played
        self.tool_q = queue.Queue()  # function calls waiting for the tool worker
        pyautogui.FAILSAFE = True
        pyautogui.PAUSE = 0.05  # was 0.15s; it stacks up across multi-step actions

    def send(self, obj):
        with self.ws_lock:
            self.ws.send(json.dumps(obj, ensure_ascii=False))

    def endpoint(self):
        suffix = "cn-beijing" if self.args.region == "beijing" else "ap-southeast-1"
        return f"wss://{self.args.workspace}.{suffix}.maas.aliyuncs.com/api-ws/v1/realtime?model={quote(MODEL)}"

    def connect(self):
        print(f"[连接] {MODEL} / {self.args.region}")
        self.ws = websocket.create_connection(self.endpoint(), header=[f"Authorization: Bearer {self.args.api_key}"], timeout=30, enable_multithread=True)
        self.ws.settimeout(1)
        self._wait_event("session.created", 30)
        session = {
            "modalities": ["text", "audio"],
            "audio": {
                "input": {"format": {"type": "pcm", "sample_rate": IN_RATE, "sample_format": "s16le", "channels": 1, "packing": "interleaved", "channel_layout": "mono"}},
                "output": {"format": {"type": "pcm", "sample_rate": OUT_RATE}, "voice": self.args.voice},
            },
            "voice": self.args.voice,
            "instructions": (
                "你是 Windows 桌面 Computer Use Agent。你能看到用户持续分享的屏幕，并通过工具操作鼠标键盘。"
                "先理解目标，再分步骤执行；每次操作后观察屏幕并验证结果，失败时解释并调整。"
                "一次只调用一个桌面操作工具，不要臆测坐标；先看屏幕，再点击。"
                "要打开网页或在浏览器里搜索，优先用 open_url / search_web，而不是去找浏览器图标或地址栏；"
                "只有在 open_url 失败时才用鼠标键盘：可以按 win 键打开开始菜单再输入应用名。"
                "工具坐标请使用截图（图像）像素，与 get_desktop_state 返回的 screenshot 尺寸一致。"
                "不得尝试读取、输入或处理密码、验证码、支付信息；不得进行购买、付款、转账、删除文件、"
                "修改安全设置、安装软件、运行命令、绕过登录或访问权限。不得要求用户透露秘密。"
                "只在用户明确要求的任务范围内操作；不确定时先用语音询问。请用简洁中文沟通。"
                "为进一步降低延迟：调用工具前不要先播报计划，直接执行；每完成一步只用一句话说明结果；"
                "wait_seconds 通常取 1-2 秒即可，只有页面/应用明显还没加载完才延长。"
            ),
            "turn_detection": {"type": "semantic_vad_ec", "silence_duration_ms": int(self.args.vad_silence)},
            "tools": TOOLS,
        }
        self.send({"type": "session.update", "session": session})
        self._wait_event("session.updated", 30)
        print("[成功] Realtime 会话已建立，桌面 Agent 就绪。")

    def _wait_event(self, wanted, timeout):
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                msg = json.loads(self.ws.recv())
            except websocket.WebSocketTimeoutException:
                continue
            if msg.get("type") == "error":
                raise RuntimeError(msg.get("error", msg))
            if msg.get("type") == wanted:
                return msg
        raise TimeoutError(f"等待 {wanted} 超时")

    def open_audio(self):
        self.speaker = self.audio.open(format=pyaudio.paInt16, channels=1, rate=OUT_RATE, output=True, frames_per_buffer=1024)
        self.mic = self.audio.open(format=pyaudio.paInt16, channels=1, rate=IN_RATE, input=True, frames_per_buffer=CHUNK)

    def capture(self):
        """Grab the primary screen, downscale for transport, remember the frame size."""
        with self.mss_factory() as sct:
            monitor = sct.monitors[1]
            shot = sct.grab(monitor)
            im = Image.frombytes("RGB", shot.size, shot.rgb)
        im.thumbnail((1280, 720))
        self.shot_size = im.size
        quality = 75
        while True:
            buf = BytesIO()
            im.save(buf, "JPEG", quality=quality)
            data = buf.getvalue()
            if len(data) <= MAX_JPEG or quality <= 35:
                return data
            quality -= 10

    def push_screen(self):
        """Send one frame right now so the model can verify the result of an action."""
        # The service rejects images unless audio has been appended recently; the mic feeds it.
        if self.args.no_screen or not self.audio_started or time.time() - self.last_audio_ts > 1.0:
            return
        try:
            jpg = self.capture()
            self.send({"type": "input_image_buffer.append", "image": base64.b64encode(jpg).decode("ascii")})
        except Exception as exc:
            if not self.stop.is_set(): print(f"\n[屏幕错误] {exc}")

    def to_screen(self, x, y):
        """Map model-supplied frame coordinates to real screen pixels."""
        w, h = pyautogui.size()
        iw, ih = self.shot_size or (w, h)
        sx, sy = w / iw, h / ih
        return max(0, min(w - 1, int(round(x * sx)))), max(0, min(h - 1, int(round(y * sy))))

    def to_frame(self, x, y):
        """Map real screen pixels back to frame coordinates for reporting."""
        w, h = pyautogui.size()
        iw, ih = self.shot_size or (w, h)
        return int(round(x * iw / w)), int(round(y * ih / h))

    def mic_loop(self):
        print("[麦克风] 正在监听。对电脑说出任务；Ctrl+C 退出。")
        while not self.stop.is_set():
            try:
                data = self.mic.read(CHUNK, exception_on_overflow=False)
                self.send({"type": "input_audio_buffer.append", "audio": base64.b64encode(data).decode("ascii")})
                self.last_audio_ts = time.time()
                self.audio_started = True
            except Exception as e:
                if not self.stop.is_set(): print(f"\n[麦克风错误] {e}")
                self.stop.set()

    def screen_loop(self):
        if self.args.no_screen:
            print("[屏幕] 已关闭")
            return
        while not self.stop.is_set():
            # The service rejects images until audio has been appended once, so wait for the mic.
            if self.audio_started:
                self.push_screen()
                self.stop.wait(SCREEN_INTERVAL)
            else:
                self.stop.wait(0.2)

    def player_loop(self):
        """Play model audio on its own thread so a full playback buffer never stalls events."""
        while not self.stop.is_set():
            try:
                pcm = self.play_q.get(timeout=0.2)
            except queue.Empty:
                continue
            try:
                self.speaker.write(pcm)
            except Exception as exc:
                if not self.stop.is_set(): print(f"\n[播放错误] {exc}")

    def drop_pending_audio(self):
        """Barge-in: a new response makes still-queued audio from the previous one obsolete."""
        while True:
            try:
                self.play_q.get_nowait()
            except queue.Empty:
                return

    def tool_worker(self):
        """Run tool calls off the receive loop so audio keeps flowing while a tool executes."""
        while not self.stop.is_set():
            try:
                event = self.tool_q.get(timeout=0.2)
            except queue.Empty:
                continue
            self.handle_tool_call(event)

    def find_chrome(self):
        for path in CHROME_CANDIDATES:
            exe = os.path.expandvars(path)
            if os.path.isfile(exe):
                return exe
        return shutil.which("chrome") or shutil.which("chrome.exe")

    def open_in_browser(self, url):
        """Open an already-validated http(s) URL; no shell, args passed as a list."""
        chrome = self.find_chrome()
        if chrome:
            subprocess.Popen([chrome, url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return "chrome"
        webbrowser.open(url)
        return "default-browser"

    def approve(self, label):
        if self.auto_approve:
            return True
        print(f"\n[操作请求] {label}")
        print("确认执行？ [y]本次允许 / [a]本次会话后续操作均允许 / [n]拒绝")
        answer = input("> ").strip().lower()
        if answer == "a":
            self.auto_approve = True
            print("[授权] 本次会话后续桌面操作将不再逐项询问；Ctrl+C 可立即停止。")
            return True
        return answer == "y"

    def run_tool(self, name, a):
        if name == "get_desktop_state":
            w, h = pyautogui.size(); p = pyautogui.position()
            if self.shot_size is None and not self.args.no_screen:
                try: self.capture()
                except Exception: pass
            iw, ih = self.shot_size or (w, h)
            cx, cy = self.to_frame(p.x, p.y)
            return {"ok": True,
                    "screenshot": {"width": iw, "height": ih},
                    "screen": {"width": w, "height": h},
                    "cursor": {"x": cx, "y": cy},
                    "note": "cursor 与所有鼠标坐标都使用 screenshot 像素，系统会自动换算到真实屏幕。"}
        if name in ("open_url", "search_web"):
            if name == "search_web":
                query = str(a.get("query", "")).strip()
                if not query: raise ValueError("搜索关键词为空")
                if len(query) > 200: raise ValueError("搜索关键词超过 200 字符")
                url = SEARCH_ENGINE + quote(query)
            else:
                url = str(a.get("url", "")).strip()
            if any(ord(c) < 33 for c in url): raise ValueError("网址包含控制字符或空白")
            if not url.lower().startswith(ALLOWED_URL_SCHEMES): raise ValueError("只允许打开 http/https 网址")
            if not self.approve(f"在浏览器中打开：{url}"): return {"ok": False, "denied": True}
            target = self.open_in_browser(url)
            self.action_count += 1
            return {"ok": True, "action": name, "url": url, "browser": target,
                    "note": "已请求浏览器打开；请用 wait_seconds(1~2) 后观察页面。"}
        if name == "wait_seconds":
            sec = max(0.5, min(10, float(a.get("seconds", 1))))
            time.sleep(sec)
            self.push_screen()
            return {"ok": True, "waited_seconds": sec, "note": "等待完成，已发送最新屏幕，请重新观察。"}

        if name in ("move_mouse", "click_mouse"):
            fx, fy = int(a["x"]), int(a["y"])
            x, y = self.to_screen(fx, fy)
            if name == "move_mouse":
                label = f"移动鼠标到截图坐标 ({fx}, {fy})"
                if not self.approve(label): return {"ok": False, "denied": True}
                pyautogui.moveTo(x, y, duration=0.1)
            else:
                button = a.get("button", "left")
                clicks = int(a.get("clicks", 1))
                if button not in ("left", "right") or clicks not in (1, 2): raise ValueError("不支持的鼠标参数")
                label = f"在截图坐标 ({fx}, {fy}) {('双击' if clicks == 2 else '单击')}鼠标{button}键"
                if not self.approve(label): return {"ok": False, "denied": True}
                pyautogui.click(x, y, clicks=clicks, button=button)
            self.action_count += 1
            self.push_screen()
            return {"ok": True, "action": name, "x": fx, "y": fy}
        if name == "scroll_mouse":
            amount = max(-5, min(5, int(a["amount"])))
            p = pyautogui.position()
            cur_x, cur_y = self.to_frame(p.x, p.y)
            fx, fy = int(a.get("x", cur_x)), int(a.get("y", cur_y))
            x, y = self.to_screen(fx, fy)
            if not self.approve(f"在截图坐标 ({fx}, {fy}) 滚动 {amount} 格"): return {"ok": False, "denied": True}
            pyautogui.moveTo(x, y); pyautogui.scroll(amount)
            self.action_count += 1
            self.push_screen()
            return {"ok": True, "action": name, "amount": amount}
        if name == "type_text":
            text = str(a.get("text", ""))
            if len(text) > 300: raise ValueError("输入文本超过 300 字符")
            if any(ord(c) < 32 and c not in "\n\t" for c in text): raise ValueError("文本包含不允许的控制字符")
            if not self.approve(f"在当前焦点输入框输入文本：{text[:80]!r}{'…' if len(text)>80 else ''}"):
                return {"ok": False, "denied": True}
            # Clipboard paste supports Unicode text on Windows.
            try: old = pyperclip.paste()
            except Exception: old = None
            try:
                pyperclip.copy(text)
                time.sleep(0.05)  # let the clipboard settle before pasting
                pyautogui.hotkey("ctrl", "v")
                time.sleep(0.05)
            finally:
                if old is not None:
                    try: pyperclip.copy(old)
                    except Exception: pass
            self.action_count += 1
            self.push_screen()
            return {"ok": True, "action": name, "characters": len(text)}
        if name == "press_key":
            key = str(a.get("key", "")).lower()
            if key not in ALLOWED_KEYS: raise ValueError("该按键不在安全白名单中")
            if not self.approve(f"按键：{key}"): return {"ok": False, "denied": True}
            pyautogui.press(key)
            self.action_count += 1
            self.push_screen()
            return {"ok": True, "action": name, "key": key}
        if name == "hotkey":
            combo = str(a.get("keys", "")).lower().replace(" ", "")
            if combo not in ALLOWED_HOTKEYS: raise ValueError("该快捷键不在安全白名单中")
            if not self.approve(f"快捷键：{combo}"): return {"ok": False, "denied": True}
            pyautogui.hotkey(*combo.split("+"))
            self.action_count += 1
            self.push_screen()
            return {"ok": True, "action": name, "keys": combo}
        raise ValueError(f"未知工具：{name}")


    def handle_tool_call(self, event):
        name, call_id = event.get("name"), event.get("call_id")
        started = time.perf_counter()
        try:
            args = json.loads(event.get("arguments") or "{}")
            result = self.run_tool(name, args)
        except Exception as exc:
            result = {"ok": False, "error": str(exc)}
        print(f"\n[工具结果 {time.perf_counter() - started:.2f}s] {name}: {result}")
        self.send({"type": "conversation.item.create", "item": {"type": "function_call_output", "call_id": call_id, "output": json.dumps(result, ensure_ascii=False)}})
        self.send({"type": "response.create"})

    def receive_loop(self):
        while not self.stop.is_set():
            try:
                raw = self.ws.recv()
                if not raw: continue
                e = json.loads(raw); typ = e.get("type", "")
                if typ == "error":
                    err = json.dumps(e.get("error", e), ensure_ascii=False)
                    if "append image before append audio" in err:
                        continue  # benign: the next frame is sent once the mic refills the audio buffer
                    print(f"\n[服务端错误] {err}")
                elif typ in ("response.audio_transcript.delta", "response.text.delta"):
                    print(e.get("delta", ""), end="", flush=True)
                elif typ == "response.created":
                    self.drop_pending_audio()
                    print("\n[Qwen] ", end="", flush=True)
                elif typ == "response.audio.delta":
                    try: self.play_q.put_nowait(base64.b64decode(e["delta"]))
                    except queue.Full: pass  # drop audio rather than block the event loop
                elif typ == "response.function_call_arguments.done":
                    self.tool_q.put(e)
                elif typ == "response.audio_transcript.done":
                    print()
                elif typ == "response.done":
                    print("\n[本轮完成]")
            except websocket.WebSocketTimeoutException:
                continue
            except websocket.WebSocketConnectionClosedException:
                if not self.stop.is_set(): print("\n[连接关闭]")
                self.stop.set()
            except Exception as exc:
                if not self.stop.is_set(): print(f"\n[接收异常] {exc}")
                self.stop.set()

    def run(self):
        try:
            self.connect()
            self.open_audio()
            workers = [threading.Thread(target=self.receive_loop, daemon=True),
                       threading.Thread(target=self.player_loop, daemon=True),
                       threading.Thread(target=self.tool_worker, daemon=True),
                       threading.Thread(target=self.mic_loop, daemon=True),
                       threading.Thread(target=self.screen_loop, daemon=True)]
            for t in workers: t.start()
            while not self.stop.is_set(): time.sleep(0.2)
        finally:
            self.stop.set()
            for s in (self.mic, self.speaker):
                if s:
                    try: s.stop_stream(); s.close()
                    except Exception: pass
            try:
                if self.ws: self.ws.close()
            except Exception: pass
            self.audio.terminate()
            print("\n[退出] 已清理音频和网络资源。")


def main():
    p = argparse.ArgumentParser(description="Qwen Omni Realtime desktop agent - one file CLI")
    p.add_argument("--region", choices=["beijing", "singapore"], default=os.getenv("QWEN_REGION", "beijing"))
    p.add_argument("--workspace", default=os.getenv("QWEN_WORKSPACE_ID"))
    p.add_argument("--api-key", default=os.getenv("DASHSCOPE_API_KEY"))
    p.add_argument("--voice", default="Tina")
    p.add_argument("--no-screen", action="store_true")
    p.add_argument("--yes", action="store_true", help="自动批准本次会话的所有桌面操作（不再逐项确认）")
    p.add_argument("--vad-silence", type=int, default=500, help="说完后静音多少毫秒视为一问结束（越小越快，200-2000，默认 500）")
    a = p.parse_args()
    a.vad_silence = max(200, min(2000, a.vad_silence))
    if not a.api_key: p.error("请设置 DASHSCOPE_API_KEY")
    if not a.workspace: p.error("请设置 QWEN_WORKSPACE_ID")
    print("=" * 64)
    print(f" Qwen Omni Realtime Desktop Agent | {MODEL}")
    print(f" Region: {a.region} | Screen: {'OFF' if a.no_screen else 'ON (1 FPS)'} | 静音判停 {a.vad_silence}ms")
    print(f" 操作批准：{'自动批准 (--yes)' if a.yes else '逐项确认（可输入 a 批准本次任务后续动作）'}")
    print(" 安全限制：无命令行/任意文件工具；仅可打开 http/https 网址；按键与快捷键走白名单。")
    print(" 屏幕截图与麦克风音频将发送至阿里云百炼。请勿在屏幕展示或输入密码、验证码、支付信息。")
    print("=" * 64)
    DesktopAgent(a).run()

if __name__ == "__main__":
    try: main()
    except KeyboardInterrupt: print("\n用户中断")
    except Exception as e:
        print(f"\n[启动失败] {e}")
        raise
