# -*- coding: utf-8 -*-
"""Qwen Omni Realtime - single-file Windows desktop CLI agent.

Features: live microphone, desktop vision, spoken replies, mouse/keyboard tools,
step-by-step agent execution and visual verification. No shell or arbitrary file tools.
"""
import os, sys, json, time, base64, threading, argparse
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
IN_RATE, OUT_RATE, CHUNK = 16000, 24000, 3200
SCREEN_INTERVAL = 1.0
MAX_JPEG = 190 * 1024

# Deliberately narrow key allowlist: no OS/security shortcuts or arbitrary commands.
ALLOWED_KEYS = {
    "enter", "tab", "space", "backspace", "delete", "esc", "escape",
    "up", "down", "left", "right", "home", "end", "pageup", "pagedown",
    "shift", "ctrl", "alt", "capslock", "f1", "f2", "f3", "f4", "f5",
    "f6", "f7", "f8", "f9", "f10", "f11", "f12",
}
ALLOWED_HOTKEYS = {
    "ctrl+c", "ctrl+v", "ctrl+x", "ctrl+a", "ctrl+z", "ctrl+y",
    "ctrl+s", "ctrl+f", "ctrl+p", "ctrl+t", "ctrl+w", "ctrl+shift+t",
    "alt+tab", "ctrl+tab", "ctrl+shift+tab",
}

TOOLS = [
    {"type": "function", "function": {"name": "get_desktop_state", "description": "获取当前桌面屏幕尺寸和鼠标位置；屏幕图像会持续提供给你。", "parameters": {"type": "object", "properties": {}, "required": []}}},
    {"type": "function", "function": {"name": "move_mouse", "description": "将鼠标移动到屏幕像素坐标。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}}, "required": ["x", "y"]}}},
    {"type": "function", "function": {"name": "click_mouse", "description": "在指定屏幕像素坐标单击或双击鼠标左键/右键。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "button": {"type": "string", "enum": ["left", "right"]}, "clicks": {"type": "integer", "enum": [1, 2]}}, "required": ["x", "y"]}}},
    {"type": "function", "function": {"name": "scroll_mouse", "description": "在屏幕指定位置滚动鼠标滚轮。", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "amount": {"type": "integer", "minimum": -5, "maximum": 5}}, "required": ["amount"]}}},
    {"type": "function", "function": {"name": "type_text", "description": "在当前焦点输入框输入普通文本；最多 300 个字符。不要输入密码、验证码或支付信息。", "parameters": {"type": "object", "properties": {"text": {"type": "string", "maxLength": 300}}, "required": ["text"]}}},
    {"type": "function", "function": {"name": "press_key", "description": "按下一个允许的键，例如 enter、tab、esc、up、down。", "parameters": {"type": "object", "properties": {"key": {"type": "string"}}, "required": ["key"]}}},
    {"type": "function", "function": {"name": "hotkey", "description": "执行有限白名单中的常见快捷键，例如 ctrl+l 不支持；可用 ctrl+c/v/a/s/f、alt+tab。", "parameters": {"type": "object", "properties": {"keys": {"type": "string"}}, "required": ["keys"]}}},
    {"type": "function", "function": {"name": "wait_seconds", "description": "等待页面或应用完成加载，最多 10 秒，然后继续观察屏幕。", "parameters": {"type": "object", "properties": {"seconds": {"type": "number", "minimum": 0.5, "maximum": 10}}, "required": ["seconds"]}}},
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
        self.auto_approve = False
        self.action_count = 0
        pyautogui.FAILSAFE = True
        pyautogui.PAUSE = 0.15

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
                "不得尝试读取、输入或处理密码、验证码、支付信息；不得进行购买、付款、转账、删除文件、"
                "修改安全设置、安装软件、运行命令、绕过登录或访问权限。不得要求用户透露秘密。"
                "只在用户明确要求的任务范围内操作；不确定时先用语音询问。请用简洁中文沟通。"
            ),
            "turn_detection": {"type": "semantic_vad_ec", "silence_duration_ms": 800},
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

    def screenshot(self):
        with mss.mss() as sct:
            monitor = sct.monitors[1]
            shot = sct.grab(monitor)
            im = Image.frombytes("RGB", shot.size, shot.rgb)
        im.thumbnail((1280, 720))
        quality = 75
        while True:
            buf = BytesIO()
            im.save(buf, "JPEG", quality=quality, optimize=True)
            data = buf.getvalue()
            if len(data) <= MAX_JPEG or quality <= 35:
                return data
            quality -= 10

    def mic_loop(self):
        print("[麦克风] 正在监听。对电脑说出任务；Ctrl+C 退出。")
        while not self.stop.is_set():
            try:
                data = self.mic.read(CHUNK, exception_on_overflow=False)
                self.send({"type": "input_audio_buffer.append", "audio": base64.b64encode(data).decode("ascii")})
                self.audio_started = True
            except Exception as e:
                if not self.stop.is_set(): print(f"\n[麦克风错误] {e}")
                self.stop.set()

    def screen_loop(self):
        if self.args.no_screen:
            print("[屏幕] 已关闭")
            return
        while not self.stop.is_set():
            try:
                if self.audio_started:
                    jpg = self.screenshot()
                    self.send({"type": "input_image_buffer.append", "image": base64.b64encode(jpg).decode("ascii")})
                self.stop.wait(SCREEN_INTERVAL)
            except Exception as e:
                if not self.stop.is_set(): print(f"\n[屏幕错误] {e}")
                self.stop.set()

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
            return {"ok": True, "screen": {"width": w, "height": h}, "cursor": {"x": p.x, "y": p.y}}
        if name == "wait_seconds":
            sec = max(0.5, min(10, float(a.get("seconds", 1))))
            time.sleep(sec)
            return {"ok": True, "waited_seconds": sec, "note": "等待完成，请重新观察屏幕。"}

        w, h = pyautogui.size()
        if name in ("move_mouse", "click_mouse"):
            x = max(0, min(w - 1, int(a["x"])))
            y = max(0, min(h - 1, int(a["y"])))
            if name == "move_mouse":
                label = f"移动鼠标到 ({x}, {y})"
                if not self.approve(label): return {"ok": False, "denied": True}
                pyautogui.moveTo(x, y, duration=0.2)
            else:
                button = a.get("button", "left")
                clicks = int(a.get("clicks", 1))
                if button not in ("left", "right") or clicks not in (1, 2): raise ValueError("不支持的鼠标参数")
                label = f"在 ({x}, {y}) {('双击' if clicks == 2 else '单击')}鼠标{button}键"
                if not self.approve(label): return {"ok": False, "denied": True}
                pyautogui.click(x, y, clicks=clicks, button=button)
            self.action_count += 1
            return {"ok": True, "action": name, "x": x, "y": y}
        if name == "scroll_mouse":
            amount = max(-5, min(5, int(a["amount"])))
            x, y = int(a.get("x", pyautogui.position().x)), int(a.get("y", pyautogui.position().y))
            x, y = max(0, min(w-1, x)), max(0, min(h-1, y))
            if not self.approve(f"在 ({x}, {y}) 滚动 {amount} 格"): return {"ok": False, "denied": True}
            pyautogui.moveTo(x, y); pyautogui.scroll(amount)
            self.action_count += 1
            return {"ok": True, "action": name, "amount": amount}
        if name == "type_text":
            text = str(a.get("text", ""))
            if len(text) > 300: raise ValueError("输入文本超过 300 字符")
            if any(ord(c) < 32 and c not in "\n\t" for c in text): raise ValueError("文本包含不允许的控制字符")
            if not self.approve(f"在当前焦点输入框输入文本：{text[:80]!r}{'…' if len(text)>80 else ''}"):
                return {"ok": False, "denied": True}
            # Clipboard paste supports Unicode text on Windows.
            old = pyperclip.paste()
            try:
                pyperclip.copy(text)
                pyautogui.hotkey("ctrl", "v")
            finally:
                pyperclip.copy(old)
            self.action_count += 1
            return {"ok": True, "action": name, "characters": len(text)}
        if name == "press_key":
            key = str(a.get("key", "")).lower()
            if key not in ALLOWED_KEYS: raise ValueError("该按键不在安全白名单中")
            if not self.approve(f"按键：{key}"): return {"ok": False, "denied": True}
            pyautogui.press(key)
            self.action_count += 1
            return {"ok": True, "action": name, "key": key}
        if name == "hotkey":
            combo = str(a.get("keys", "")).lower().replace(" ", "")
            if combo not in ALLOWED_HOTKEYS: raise ValueError("该快捷键不在安全白名单中")
            if not self.approve(f"快捷键：{combo}"): return {"ok": False, "denied": True}
            pyautogui.hotkey(*combo.split("+"))
            self.action_count += 1
            return {"ok": True, "action": name, "keys": combo}
        raise ValueError(f"未知工具：{name}")

    def handle_tool_call(self, event):
        name, call_id = event.get("name"), event.get("call_id")
        try:
            args = json.loads(event.get("arguments") or "{}")
            result = self.run_tool(name, args)
        except Exception as exc:
            result = {"ok": False, "error": str(exc)}
        print(f"\n[工具结果] {name}: {result}")
        self.send({"type": "conversation.item.create", "item": {"type": "function_call_output", "call_id": call_id, "output": json.dumps(result, ensure_ascii=False)}})
        self.send({"type": "response.create"})

    def receive_loop(self):
        while not self.stop.is_set():
            try:
                raw = self.ws.recv()
                if not raw: continue
                e = json.loads(raw); typ = e.get("type", "")
                if typ == "error":
                    print(f"\n[服务端错误] {e.get('error', e)}")
                elif typ in ("response.audio_transcript.delta", "response.text.delta"):
                    print(e.get("delta", ""), end="", flush=True)
                elif typ == "response.created":
                    print("\n[Qwen] ", end="", flush=True)
                elif typ == "response.audio.delta":
                    self.speaker.write(base64.b64decode(e["delta"]))
                elif typ == "response.function_call_arguments.done":
                    self.handle_tool_call(e)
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
            workers = [threading.Thread(target=self.receive_loop, daemon=True), threading.Thread(target=self.mic_loop, daemon=True), threading.Thread(target=self.screen_loop, daemon=True)]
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
    a = p.parse_args()
    if not a.api_key: p.error("请设置 DASHSCOPE_API_KEY")
    if not a.workspace: p.error("请设置 QWEN_WORKSPACE_ID")
    print("=" * 64)
    print(f" Qwen Omni Realtime Desktop Agent | {MODEL}")
    print(f" Region: {a.region} | Screen: {'OFF' if a.no_screen else 'ON (1 FPS)'}")
    print(" 安全限制：无命令行/任意文件工具；桌面动作需要确认；可输入 a 批准本次任务后续动作。")
    print(" 屏幕截图与麦克风音频将发送至阿里云百炼。请勿在屏幕展示或输入密码、验证码、支付信息。")
    print("=" * 64)
    DesktopAgent(a).run()

if __name__ == "__main__":
    try: main()
    except KeyboardInterrupt: print("\n用户中断")
    except Exception as e:
        print(f"\n[启动失败] {e}")
        raise
