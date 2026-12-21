# -*- coding: utf-8 -*-
"""DeepSeek desktop agent - single-file Windows CLI (brain: DeepSeek, voice: Qwen audio realtime).

Split-brain architecture:
  * Brain : DeepSeek chat completions (OpenAI compatible, model "deepseek-flash").
            It receives the desktop screenshots as images, calls the mouse/keyboard tools
            and writes the reply. Screenshots are sent as base64 JPEG data URLs.
  * Voice : Qwen audio realtime ("qwen-audio-3.1-realtime-flash") over WebSocket.
            Session A (ear)  : text output only, server VAD turns the microphone into a transcript.
            Session B (mouth): reads the DeepSeek reply out loud (24 kHz PCM playback).

No shell or arbitrary file tools: only allowlisted keys/hotkeys and http(s) URLs.
"""
import os, json, time, base64, shutil, queue, argparse, threading, subprocess, webbrowser
from io import BytesIO
from urllib.parse import quote
from urllib.request import Request, urlopen
from urllib.error import HTTPError, URLError

try:
    import websocket
    import pyaudio
    import mss
    from PIL import Image
    import pyautogui
    import pyperclip
except ImportError as exc:
    print(f"[依赖缺失] {exc}")
    print("安装：py -m pip install -r requirements.txt")
    raise SystemExit(1)

DEFAULT_VOICE_MODEL = "qwen-audio-3.1-realtime-flash"
DEFAULT_DEEPSEEK_BASE = "https://api.deepseek.com"
DEFAULT_DEEPSEEK_MODEL = "deepseek-flash"

# 64 ms mic frames: big chunks (3200 = 200 ms) delay turn detection.
IN_RATE, OUT_RATE, CHUNK = 16000, 24000, 1024
MAX_JPEG = 190 * 1024
KEEP_IMAGES = 2    # only the newest screenshots stay in the DeepSeek context
MAX_MESSAGES = 40  # chat history cap, trimmed at a user message boundary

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
    {"type": "function", "function": {"name": "get_desktop_state", "description": "获取截图尺寸、真实屏幕尺寸和鼠标位置；最新桌面截图会随消息以图像形式提供给你，坐标请按截图（图像）像素给出。", "parameters": {"type": "object", "properties": {}, "required": []}}},
    {"type": "function", "function": {"name": "open_url", "description": "在 Chrome（或默认浏览器）中打开一个 http/https 网址，例如打开搜索引擎或网站。无需找图标。", "parameters": {"type": "object", "properties": {"url": {"type": "string"}}, "required": ["url"]}}},
    {"type": "function", "function": {"name": "search_web", "description": "在 Chrome 中打开搜索引擎结果页，用关键词搜索（如：moonbit）。", "parameters": {"type": "object", "properties": {"query": {"type": "string", "maxLength": 200}}, "required": ["query"]}}},
    {"type": "function", "function": {"name": "move_mouse", "description": "将鼠标移动到屏幕坐标（使用截图像素坐标，系统自动换算到真实屏幕）。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}}, "required": ["x", "y"]}}},
    {"type": "function", "function": {"name": "click_mouse", "description": "在指定屏幕像素坐标单击或双击鼠标左键/右键。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "button": {"type": "string", "enum": ["left", "right"]}, "clicks": {"type": "integer", "enum": [1, 2]}}, "required": ["x", "y"]}}},
    {"type": "function", "function": {"name": "scroll_mouse", "description": "在屏幕指定位置滚动鼠标滚轮。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "amount": {"type": "integer", "minimum": -5, "maximum": 5}}, "required": ["amount"]}}},
    {"type": "function", "function": {"name": "type_text", "description": "在当前焦点输入框输入普通文本；最多 300 个字符。不要输入密码、验证码或支付信息。", "parameters": {"type": "object", "properties": {"text": {"type": "string", "maxLength": 300}}, "required": ["text"]}}},
    {"type": "function", "function": {"name": "press_key", "description": "按下一个允许的键，例如 enter、tab、esc、up、down、win（打开开始菜单）。", "parameters": {"type": "object", "properties": {"key": {"type": "string"}}, "required": ["key"]}}},
    {"type": "function", "function": {"name": "hotkey", "description": "执行有限白名单中的常见快捷键：ctrl+c/v/x/a/z/y/s/f/p/t/w/l/r、ctrl+shift+t、alt+tab、ctrl+tab、ctrl+shift+tab。ctrl+l 可聚焦浏览器地址栏。", "parameters": {"type": "object", "properties": {"keys": {"type": "string"}}, "required": ["keys"]}}},
    {"type": "function", "function": {"name": "wait_seconds", "description": "等待页面或应用完成加载，通常 1-2 秒即可（最多 10 秒），结束后会立即附上最新截图。", "parameters": {"type": "object", "properties": {"seconds": {"type": "number", "minimum": 0.5, "maximum": 10}}, "required": ["seconds"]}}},
]

# Tools that may change what is on screen: a fresh screenshot is attached after they run.
SCREEN_TOOLS = {"open_url", "search_web", "wait_seconds", "move_mouse", "click_mouse",
                "scroll_mouse", "type_text", "press_key", "hotkey"}

# The ear session only transcribes; the mouth session only reads text out loud.
ASR_INSTRUCTIONS = (
    "你是语音转写器，只做语音识别，不回答任何问题。"
    "每次收到用户语音后，只输出用户所说的原文（简体中文），不要解释、不要回答问题、不要加引号，"
    "也不要在开头添加‘用户说’之类的任何前缀。"
    "如果听到的是噪声、附和声、背景音或与电脑任务无关的闲聊，只输出一个空字符串。"
)
TTS_INSTRUCTIONS = (
    "你是朗读器（TTS）。用户发来的每段文字都需要你完整、逐字地用自然语气朗读出来。"
    "不要回答这些文字的内容，不要解释、不要评论、不要省略或改写。只输出朗读语音。"
)
AGENT_INSTRUCTIONS = (
    "你是 Windows 桌面 Computer Use Agent。用户通过语音下达任务，每一轮以及每次工具执行后，"
    "你都会收到一张最新的桌面截图，并可以通过工具操作鼠标键盘。"
    "听写可能有同音错字，请结合屏幕和上下文理解用户真实意图。"
    "先理解目标，再分步骤执行；每次操作后观察新截图并验证结果，失败时解释并调整。"
    "一次只调用一个桌面操作工具，不要臆测坐标；先看截图，再点击。"
    "要打开网页或在浏览器里搜索，优先用 open_url / search_web，而不是去找浏览器图标或地址栏；"
    "只有在 open_url 失败时才用鼠标键盘：可以按 win 键打开开始菜单再输入应用名。"
    "工具坐标请使用截图（图像）像素，与 get_desktop_state 返回的 screenshot 尺寸一致。"
    "不得尝试读取、输入或处理密码、验证码、支付信息；不得进行购买、付款、转账、删除文件、"
    "修改安全设置、安装软件、运行命令、绕过登录或访问权限。不得要求用户透露秘密。"
    "只在用户明确要求的任务范围内操作；不确定时先用语音询问。"
    "你的回复会被直接朗读出来：用简洁口语中文，一到两句说清结果，"
    "不要使用 Markdown、列表、表情符号或代码块，不要念出坐标和长串数字、网址。"
)

# Prefixes an ASR model sometimes adds even when told not to.
TRANSCRIPT_PREFIXES = ("用户说：", "用户说:", "用户：", "用户:",
                      "转写：", "转写:", "识别结果：", "识别结果:", "User:", "user:")


def clean_transcript(text):
    """Strip whitespace, quotes and 'user said' style prefixes from a transcript."""
    out = (text or "").strip()
    for quote_char in ('"', "'", "“", "”", "「", "」", "『", "』"):
        out = out.strip(quote_char)
    changed = True
    while changed:
        changed = False
        for prefix in TRANSCRIPT_PREFIXES:
            if out.startswith(prefix):
                out = out[len(prefix):].lstrip(" ：:").strip()
                changed = True
    return out


class RealtimeSession:
    """One DashScope realtime WebSocket session: either the ear (ASR) or the mouth (TTS)."""

    def __init__(self, args, model, label):
        self.args, self.model, self.label = args, model, label
        self.ws = None
        self.lock = threading.Lock()

    def endpoint(self):
        """Workspace-bound address when a workspace id is given, else the regional one."""
        suffix = "cn-beijing" if self.args.region == "beijing" else "ap-southeast-1"
        if self.args.workspace:
            host = f"{self.args.workspace}.{suffix}.maas.aliyuncs.com"
        else:
            host = "dashscope.aliyuncs.com" if self.args.region == "beijing" else "dashscope-intl.aliyuncs.com"
        return f"wss://{host}/api-ws/v1/realtime?model={quote(self.model)}"

    def open(self):
        print(f"[语音连接·{self.label}] {self.model} @ {self.args.region}")
        self.ws = websocket.create_connection(
            self.endpoint(),
            header=[f"Authorization: Bearer {self.args.api_key}"],
            timeout=30, enable_multithread=True)
        self.ws.settimeout(1)
        self.wait_event("session.created", 30)

    def send(self, obj):
        with self.lock:
            self.ws.send(json.dumps(obj, ensure_ascii=False))

    def wait_event(self, wanted, timeout):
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
        raise TimeoutError(f"{self.label} 等待 {wanted} 超时")

    def configure(self, session):
        self.send({"type": "session.update", "session": session})
        self.wait_event("session.updated", 30)

    def close(self):
        try:
            if self.ws:
                self.ws.close()
        except Exception:
            pass


class DeepSeekClient:
    """Minimal OpenAI-compatible chat client for DeepSeek, stdlib only (urllib)."""

    def __init__(self, args):
        self.url = args.deepseek_base.rstrip("/") + "/chat/completions"
        self.key = args.deepseek_api_key
        self.model = args.deepseek_model
        self.thinking = args.thinking
        self.timeout = args.timeout

    def chat(self, messages, tools):
        payload = {
            "model": self.model,
            "messages": messages,
            "tools": tools,
            "tool_choice": "auto",
            "stream": False,
            "thinking": {"type": self.thinking},
        }
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        request = Request(self.url, data=body, method="POST", headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {self.key}",
        })
        try:
            with urlopen(request, timeout=self.timeout) as response:
                data = json.loads(response.read().decode("utf-8"))
        except HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:400]
            raise RuntimeError(f"DeepSeek HTTP {exc.code}: {detail}")
        except URLError as exc:
            raise RuntimeError(f"DeepSeek 网络错误: {exc.reason}")
        choices = data.get("choices") or []
        if not choices:
            raise RuntimeError(f"DeepSeek 返回空结果: {str(data)[:300]}")
        return choices[0].get("message") or {}


class DesktopAgent:
    def __init__(self, args):
        self.args = args
        self.stop = threading.Event()
        self.busy = threading.Event()  # a turn is being planned/spoken: mute the mic
        self.audio = pyaudio.PyAudio()
        self.mic = self.speaker = None
        # Ear is skipped with --text-in (keyboard debugging without a microphone).
        self.asr = None if args.text_in else RealtimeSession(args, args.voice_model, "识别")
        self.tts = RealtimeSession(args, args.voice_model, "朗读")
        self.llm = DeepSeekClient(args)
        self.play_q = queue.Queue()      # decoded model audio waiting to be played
        self.pending_audio = 0           # chunks queued but not yet written to the speaker
        self.pending_lock = threading.Lock()
        self.tts_done = threading.Event()
        self.turn_q = queue.Queue()      # user tasks (transcripts) waiting for the brain
        self.messages = [{"role": "system", "content": AGENT_INSTRUCTIONS}]
        self.shot_size = None            # (width, height) of the downscaled screenshot frame
        self.auto_approve = bool(getattr(args, "yes", False))
        self.action_count = 0
        self.mss_factory = getattr(mss, "MSS", None) or mss.mss
        pyautogui.FAILSAFE = True
        pyautogui.PAUSE = 0.05  # was 0.15s; it stacks up across multi-step actions

    # ------------------------------------------------------------------ voice
    def turn_detection(self, vad):
        """Server-side VAD config for the ear session (supported types vary per voice model)."""
        if vad == "server_vad":
            return {"type": "server_vad", "silence_duration_ms": int(self.args.vad_silence)}
        return {"type": vad}  # smart_turn / smart_turn_v2 use their own defaults

    def connect_voice(self):
        fmt_in = {"type": "pcm", "sample_rate": IN_RATE, "sample_format": "s16le",
                  "channels": 1, "packing": "interleaved", "channel_layout": "mono"}
        if self.asr:
            self.asr.open()
            session = {
                "modalities": ["text"],  # transcription only, no spoken answer from this session
                "audio": {"input": {"format": fmt_in}},
                "instructions": ASR_INSTRUCTIONS,
                "turn_detection": self.turn_detection(self.args.vad),
            }
            try:
                self.asr.configure(session)
            except RuntimeError as exc:
                # Not every voice model knows every VAD type; server_vad is always available.
                if "turn_detection" not in str(exc) or self.args.vad == "server_vad":
                    raise
                print(f"\n[提示] 该语音模型不支持 turn_detection={self.args.vad}，自动改用 server_vad。")
                self.args.vad = "server_vad"
                session["turn_detection"] = self.turn_detection("server_vad")
                self.asr.configure(session)
        self.tts.open()
        self.tts.configure({
            "modalities": ["text", "audio"],
            "audio": {"input": {"format": fmt_in},
                      "output": {"format": {"type": "pcm", "sample_rate": OUT_RATE},
                                 "voice": self.args.voice}},
            "instructions": TTS_INSTRUCTIONS,
            "turn_detection": None,  # read-aloud is requested by us, never by the mic
        })
        print(f"[成功] 语音通道（识别/朗读）已建立，VAD={self.args.vad}。")

    def open_audio(self):
        self.speaker = self.audio.open(format=pyaudio.paInt16, channels=1, rate=OUT_RATE,
                                       output=True, frames_per_buffer=1024)
        if self.asr:
            self.mic = self.audio.open(format=pyaudio.paInt16, channels=1, rate=IN_RATE,
                                       input=True, frames_per_buffer=CHUNK)

    # ----------------------------------------------------------------- vision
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

    def capture_safe(self):
        """capture() that returns None instead of raising (screenshot is best effort)."""
        try:
            return self.capture()
        except Exception as exc:
            if not self.stop.is_set():
                print(f"\n[屏幕错误] {exc}")
            return None

    def image_part(self, jpg):
        """DeepSeek vision content part for one JPEG frame (inline base64 data URL)."""
        b64 = base64.b64encode(jpg).decode("ascii")
        return {"type": "image_url", "image_url": {"url": f"data:image/jpeg;base64,{b64}", "detail": "high"}}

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

    # ------------------------------------------------------------ voice loops
    def mic_loop(self):
        print("[麦克风] 正在监听。对电脑说出任务；Ctrl+C 退出。")
        while not self.stop.is_set():
            try:
                data = self.mic.read(CHUNK, exception_on_overflow=False)
            except Exception as exc:
                if not self.stop.is_set():
                    print(f"\n[麦克风错误] {exc}")
                self.stop.set()
                return
            # While the brain plans or the mouth speaks, stay off the uplink so the
            # read-aloud voice is never mistaken for the user talking.
            if self.busy.is_set():
                continue
            try:
                self.asr.send({"type": "input_audio_buffer.append",
                               "audio": base64.b64encode(data).decode("ascii")})
            except Exception as exc:
                if not self.stop.is_set():
                    print(f"\n[音频发送错误] {exc}")

    def asr_loop(self):
        """Receive the transcription of what the user just said and hand it to the brain."""
        buf = []
        while not self.stop.is_set():
            try:
                raw = self.asr.ws.recv()
                if not raw:
                    continue
                e = json.loads(raw)
                typ = e.get("type", "")
                if typ == "error":
                    print(f"\n[识别服务错误] {json.dumps(e.get('error', e), ensure_ascii=False)}")
                elif typ == "response.created":
                    buf.clear()
                elif typ == "response.done":
                    text = clean_transcript("".join(buf))
                    buf.clear()
                    if not text:
                        continue
                    if self.busy.is_set():
                        print(f"\n[忽略] 上一轮尚未结束，丢弃听到的内容：{text}")
                        continue
                    print(f"\n[听到] {text}")
                    self.turn_q.put(text)
                elif typ.endswith(".delta") and not typ.startswith(("response.audio", "response.function_call")):
                    delta = e.get("delta")
                    if isinstance(delta, str):
                        buf.append(delta)
            except websocket.WebSocketTimeoutException:
                continue
            except websocket.WebSocketConnectionClosedException:
                if not self.stop.is_set():
                    print("\n[识别连接关闭]")
                self.stop.set()
            except Exception as exc:
                if not self.stop.is_set():
                    print(f"\n[识别接收异常] {exc}")
                self.stop.set()

    def tts_loop(self):
        """Receive the read-aloud audio (24 kHz PCM) and queue it for the player thread."""
        while not self.stop.is_set():
            try:
                raw = self.tts.ws.recv()
                if not raw:
                    continue
                e = json.loads(raw)
                typ = e.get("type", "")
                if typ == "error":
                    detail = json.dumps(e.get("error", e), ensure_ascii=False)
                    print(f"\n[朗读服务错误] {detail}")
                    if "voice" in detail.lower():
                        print(f"[提示] 音色 {self.args.voice} 不被当前语音模型支持，"
                              "用 --voice 换一个（如 longanqian / longanxiaoxin / longanlingxi）。")
                    self.tts_done.set()
                elif typ == "response.created":
                    self.drop_pending_audio()
                elif typ == "response.audio.delta":
                    delta = e.get("delta")
                    if isinstance(delta, str) and delta:
                        with self.pending_lock:
                            self.pending_audio += 1
                        self.play_q.put(base64.b64decode(delta))
                elif typ == "response.done":
                    self.tts_done.set()
            except websocket.WebSocketTimeoutException:
                continue
            except websocket.WebSocketConnectionClosedException:
                if not self.stop.is_set():
                    print("\n[朗读连接关闭]")
                self.stop.set()
            except Exception as exc:
                if not self.stop.is_set():
                    print(f"\n[朗读接收异常] {exc}")
                self.stop.set()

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
                if not self.stop.is_set():
                    print(f"\n[播放错误] {exc}")
            finally:
                with self.pending_lock:
                    self.pending_audio = max(0, self.pending_audio - 1)

    def drop_pending_audio(self):
        """A new read-aloud response makes still-queued audio from the previous one obsolete."""
        while True:
            try:
                self.play_q.get_nowait()
            except queue.Empty:
                break
        with self.pending_lock:
            self.pending_audio = 0

    def speak(self, text):
        """Ask the mouth session to read `text` out loud and wait until it has been played."""
        text = (text or "").strip()
        if not text:
            return
        print(f"\n[朗读] {text}")
        self.tts_done.clear()
        self.tts.send({"type": "conversation.item.create", "item": {
            "type": "message", "role": "user",
            "content": [{"type": "input_text", "text": text}]}})
        self.tts.send({"type": "response.create"})
        if not self.tts_done.wait(timeout=max(15.0, len(text) * 0.4 + 10)):
            print("\n[朗读超时] 没有收到朗读响应")
            return
        deadline = time.time() + max(10.0, len(text) * 0.5 + 10)
        while not self.stop.is_set() and time.time() < deadline:
            with self.pending_lock:
                if self.pending_audio == 0:
                    break
            time.sleep(0.05)
        time.sleep(0.25)  # let the last chunk drain before the mic goes back on the uplink

    def stdin_loop(self):
        """--text-in: type the task instead of speaking it (keyboard debugging)."""
        print("[键盘输入] 输入任务后回车（代替语音）；Ctrl+C 退出。")
        while not self.stop.is_set():
            try:
                text = input().strip()
            except (EOFError, KeyboardInterrupt):
                self.stop.set()
                return
            if text:
                self.turn_q.put(text)

    # ------------------------------------------------------------------ brain
    def brain_loop(self):
        """One task at a time: plan with DeepSeek, run tools, verify with screenshots, speak."""
        while not self.stop.is_set():
            try:
                text = self.turn_q.get(timeout=0.2)
            except queue.Empty:
                continue
            self.busy.set()
            try:
                self.handle_turn(text)
            except Exception as exc:
                if not self.stop.is_set():
                    print(f"\n[失败] {exc}")
                    self.speak("抱歉，我这边出了点问题，请再说一次。")
            finally:
                self.prune_images()
                self.trim_history()
                self.busy.clear()

    def handle_turn(self, text):
        """Feed one user task plus the current screenshot to DeepSeek and answer by voice."""
        parts = [{"type": "text", "text": f"用户说：{text}"}]
        shot = None if self.args.no_screen else self.capture_safe()
        if shot:
            parts.append(self.image_part(shot))
        else:
            parts.append({"type": "text", "text": "（当前没有桌面截图）"})
        self.messages.append({"role": "user", "content": parts})
        reply = self.agent_loop()
        self.speak(reply)

    def agent_loop(self):
        """Call DeepSeek until it stops requesting tools; returns the text to be spoken."""
        for _ in range(self.args.max_steps):
            message = self.llm.chat(self.messages, TOOLS)
            calls = message.get("tool_calls") or []
            content = (message.get("content") or "").strip()
            if content:
                print(f"\n[DeepSeek] {content}")
            if not calls:
                self.messages.append({"role": "assistant", "content": content})
                return content or "（模型没有返回文字）"
            self.messages.append({"role": "assistant", "content": message.get("content") or "",
                                  "tool_calls": calls})
            touched = False
            for call in calls:
                fn = call.get("function") or {}
                name = fn.get("name") or ""
                started = time.perf_counter()
                try:
                    args = json.loads(fn.get("arguments") or "{}")
                    result = self.run_tool(name, args)
                except Exception as exc:
                    result = {"ok": False, "error": str(exc)}
                print(f"\n[工具结果 {time.perf_counter() - started:.2f}s] {name}: {result}")
                self.messages.append({"role": "tool", "tool_call_id": call.get("id") or "",
                                      "content": json.dumps(result, ensure_ascii=False)})
                denied = isinstance(result, dict) and result.get("denied")
                if name in SCREEN_TOOLS and not denied:
                    touched = True
            if touched and not self.args.no_screen:
                shot = self.capture_safe()
                if shot:
                    last = self.messages[-1]
                    last["content"] = [
                        {"type": "text", "text": last["content"]},
                        self.image_part(shot),
                        {"type": "text", "text": "以上是操作完成后的最新桌面截图，请据此验证结果并决定下一步。"},
                    ]
        print("\n[提示] 已达到单轮最大步骤数")
        return "这一步做得太多了，我先停下来。要我继续吗？"

    def prune_images(self, keep=KEEP_IMAGES):
        """Keep only the newest screenshots; older ones become a text placeholder."""
        kept = 0
        for message in reversed(self.messages):
            content = message.get("content")
            if not isinstance(content, list):
                continue
            rebuilt = []
            for part in content:
                if isinstance(part, dict) and part.get("type") == "image_url":
                    if kept >= keep:
                        rebuilt.append({"type": "text", "text": "[较早的截图已省略]"})
                        continue
                    kept += 1
                rebuilt.append(part)
            message["content"] = rebuilt

    def trim_history(self, limit=MAX_MESSAGES):
        """Drop the oldest turns, always cutting at a user message so tool calls stay paired."""
        while len(self.messages) > limit:
            # messages[1] starts the oldest turn; the next user message starts the turn after it.
            cut = next((i for i in range(2, len(self.messages))
                        if self.messages[i].get("role") == "user"), None)
            if cut is None:
                return  # a single turn longer than the cap: never cut it in half
            del self.messages[1:cut]

    # ------------------------------------------------------------------ tools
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
            w, h = pyautogui.size()
            p = pyautogui.position()
            if self.shot_size is None and not self.args.no_screen:
                self.capture_safe()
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
                if not query:
                    raise ValueError("搜索关键词为空")
                if len(query) > 200:
                    raise ValueError("搜索关键词超过 200 字符")
                url = SEARCH_ENGINE + quote(query)
            else:
                url = str(a.get("url", "")).strip()
            if any(ord(c) < 33 for c in url):
                raise ValueError("网址包含控制字符或空白")
            if not url.lower().startswith(ALLOWED_URL_SCHEMES):
                raise ValueError("只允许打开 http/https 网址")
            if not self.approve(f"在浏览器中打开：{url}"):
                return {"ok": False, "denied": True}
            target = self.open_in_browser(url)
            self.action_count += 1
            return {"ok": True, "action": name, "url": url, "browser": target,
                    "note": "已请求浏览器打开；请先用 wait_seconds(1~2) 再看新截图。"}
        if name == "wait_seconds":
            sec = max(0.5, min(10, float(a.get("seconds", 1))))
            time.sleep(sec)
            return {"ok": True, "waited_seconds": sec, "note": "等待完成，随后附上最新截图，请重新观察。"}
        if name in ("move_mouse", "click_mouse"):
            fx, fy = int(a["x"]), int(a["y"])
            x, y = self.to_screen(fx, fy)
            if name == "move_mouse":
                label = f"移动鼠标到截图坐标 ({fx}, {fy})"
                if not self.approve(label):
                    return {"ok": False, "denied": True}
                pyautogui.moveTo(x, y, duration=0.1)
            else:
                button = a.get("button", "left")
                clicks = int(a.get("clicks", 1))
                if button not in ("left", "right") or clicks not in (1, 2):
                    raise ValueError("不支持的鼠标参数")
                label = f"在截图坐标 ({fx}, {fy}) {('双击' if clicks == 2 else '单击')}鼠标{button}键"
                if not self.approve(label):
                    return {"ok": False, "denied": True}
                pyautogui.click(x, y, clicks=clicks, button=button)
            self.action_count += 1
            return {"ok": True, "action": name, "x": fx, "y": fy}
        if name == "scroll_mouse":
            amount = max(-5, min(5, int(a["amount"])))
            p = pyautogui.position()
            cur_x, cur_y = self.to_frame(p.x, p.y)
            fx, fy = int(a.get("x", cur_x)), int(a.get("y", cur_y))
            x, y = self.to_screen(fx, fy)
            if not self.approve(f"在截图坐标 ({fx}, {fy}) 滚动 {amount} 格"):
                return {"ok": False, "denied": True}
            pyautogui.moveTo(x, y)
            pyautogui.scroll(amount)
            self.action_count += 1
            return {"ok": True, "action": name, "amount": amount}
        if name == "type_text":
            text = str(a.get("text", ""))
            if len(text) > 300:
                raise ValueError("输入文本超过 300 字符")
            if any(ord(c) < 32 and c not in "\n\t" for c in text):
                raise ValueError("文本包含不允许的控制字符")
            if not self.approve(f"在当前焦点输入框输入文本：{text[:80]!r}{'…' if len(text) > 80 else ''}"):
                return {"ok": False, "denied": True}
            # Clipboard paste supports Unicode text on Windows.
            try:
                old = pyperclip.paste()
            except Exception:
                old = None
            try:
                pyperclip.copy(text)
                time.sleep(0.05)  # let the clipboard settle before pasting
                pyautogui.hotkey("ctrl", "v")
                time.sleep(0.05)
            finally:
                if old is not None:
                    try:
                        pyperclip.copy(old)
                    except Exception:
                        pass
            self.action_count += 1
            return {"ok": True, "action": name, "characters": len(text)}
        if name == "press_key":
            key = str(a.get("key", "")).lower()
            if key not in ALLOWED_KEYS:
                raise ValueError("该按键不在安全白名单中")
            if not self.approve(f"按键：{key}"):
                return {"ok": False, "denied": True}
            pyautogui.press(key)
            self.action_count += 1
            return {"ok": True, "action": name, "key": key}
        if name == "hotkey":
            combo = str(a.get("keys", "")).lower().replace(" ", "")
            if combo not in ALLOWED_HOTKEYS:
                raise ValueError("该快捷键不在安全白名单中")
            if not self.approve(f"快捷键：{combo}"):
                return {"ok": False, "denied": True}
            pyautogui.hotkey(*combo.split("+"))
            self.action_count += 1
            return {"ok": True, "action": name, "keys": combo}
        raise ValueError(f"未知工具：{name}")

    # -------------------------------------------------------------- lifecycle
    def run(self):
        try:
            self.connect_voice()
            self.open_audio()
            workers = [threading.Thread(target=self.tts_loop, daemon=True),
                       threading.Thread(target=self.player_loop, daemon=True),
                       threading.Thread(target=self.brain_loop, daemon=True)]
            if self.asr:
                workers.append(threading.Thread(target=self.asr_loop, daemon=True))
                workers.append(threading.Thread(target=self.mic_loop, daemon=True))
            else:
                workers.append(threading.Thread(target=self.stdin_loop, daemon=True))
            for t in workers:
                t.start()
            print("[就绪] 请说出任务。")
            while not self.stop.is_set():
                time.sleep(0.2)
        finally:
            self.stop.set()
            for s in (self.mic, self.speaker):
                if s:
                    try:
                        s.stop_stream()
                        s.close()
                    except Exception:
                        pass
            for link in (self.asr, self.tts):
                if link:
                    link.close()
            self.audio.terminate()
            print("\n[退出] 已清理音频和网络资源。")


def main():
    p = argparse.ArgumentParser(description="DeepSeek desktop agent + Qwen realtime voice (one file CLI)")
    p.add_argument("--region", choices=["beijing", "singapore"], default=os.getenv("QWEN_REGION", "beijing"))
    p.add_argument("--workspace", default=os.getenv("QWEN_WORKSPACE_ID"), help="百炼业务空间 ID（可省略，使用地域公共地址）")
    p.add_argument("--api-key", default=os.getenv("DASHSCOPE_API_KEY"), help="百炼 API Key（语音识别与朗读）")
    p.add_argument("--voice-model", default=os.getenv("QWEN_VOICE_MODEL", DEFAULT_VOICE_MODEL), help="语音 realtime 模型名")
    p.add_argument("--voice", default=os.getenv("QWEN_VOICE", "longanqian"),
                   help="朗读音色（随语音模型而定，如 longanqian / longanxiaoxin / longanlingxi）")
    p.add_argument("--deepseek-api-key", default=os.getenv("DEEPSEEK_API_KEY"), help="DeepSeek API Key（大脑）")
    p.add_argument("--deepseek-base", default=os.getenv("DEEPSEEK_BASE_URL", DEFAULT_DEEPSEEK_BASE))
    p.add_argument("--deepseek-model", default=os.getenv("DEEPSEEK_MODEL", DEFAULT_DEEPSEEK_MODEL), help="带视觉能力的模型，例如 deepseek-flash")
    p.add_argument("--thinking", choices=["enabled", "disabled"], default="disabled", help="DeepSeek 思考模式（语音场景建议 disabled）")
    p.add_argument("--timeout", type=int, default=90, help="DeepSeek 单次请求超时秒数")
    p.add_argument("--max-steps", type=int, default=12, help="单轮任务最多调用多少次工具")
    p.add_argument("--no-screen", action="store_true", help="不截图、不给模型看屏幕")
    p.add_argument("--text-in", action="store_true", help="不开麦克风，改用键盘输入任务（调试用）")
    p.add_argument("--yes", action="store_true", help="自动批准本次会话的所有桌面操作（不再逐项确认）")
    p.add_argument("--vad", choices=["server_vad", "smart_turn", "smart_turn_v2"],
                   default=os.getenv("QWEN_VAD", "server_vad"),
                   help="语音端点检测类型；模型不支持时自动回退 server_vad")
    p.add_argument("--vad-silence", type=int, default=500, help="说完后静音多少毫秒视为一问结束（越小越快，200-2000，默认 500）")
    a = p.parse_args()
    a.vad_silence = max(200, min(2000, a.vad_silence))
    a.max_steps = max(1, min(30, a.max_steps))
    a.timeout = max(10, min(600, a.timeout))
    if not a.api_key:
        p.error("请设置 DASHSCOPE_API_KEY（语音识别/朗读用）")
    if not a.deepseek_api_key:
        p.error("请设置 DEEPSEEK_API_KEY（大脑用）")
    print("=" * 64)
    print(f" DeepSeek Desktop Agent | 大脑 {a.deepseek_model} | 语音 {a.voice_model}")
    print(f" Region: {a.region} | Screen: {'OFF' if a.no_screen else 'ON (每轮 + 每次操作后)'}"
          f" | VAD {a.vad}/{a.vad_silence}ms | 输入: {'键盘' if a.text_in else '麦克风'}")
    print(f" 操作批准：{'自动批准 (--yes)' if a.yes else '逐项确认（可输入 a 批准本次任务后续动作）'}")
    print(" 安全限制：无命令行/任意文件工具；仅可打开 http/https 网址；按键与快捷键走白名单。")
    print(" 屏幕截图会发送给 DeepSeek；麦克风音频会发送给阿里云百炼做识别与朗读。")
    print(" 请勿在屏幕展示或输入密码、验证码、支付信息。")
    print("=" * 64)
    DesktopAgent(a).run()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\n用户中断")
    except Exception as exc:
        print(f"\n[启动失败] {exc}")
        raise
