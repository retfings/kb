#!/usr/bin/env python3
"""Smoke test realtime WebSocket provider adapters against local mock servers.

Requires: pip install websockets (uses sync server), built kb CLI debug binary.
No external network or API keys are used: KB_REALTIME_URL points at localhost.
"""
import json, os, queue, subprocess, sys, threading
from websockets.sync.server import serve

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLI = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    ROOT, "_build", "native", "debug", "build", "cmd", "main", "main.exe"
)
IMAGE = os.path.join(ROOT, "assets", "kb-logo.png")
REPLY = 'say "pong"\ndone "ok"\n'

def run_provider(provider, handler, env_key):
    seen = []
    ready = threading.Event()
    holder = {}

    def wrapped(ws):
        try:
            handler(ws, seen)
        except Exception as ex:  # pragma: no cover
            holder["err"] = repr(ex)
        finally:
            try:
                ws.close()
            except Exception:
                pass

    server = serve(wrapped, "127.0.0.1", 0)
    port = server.socket.getsockname()[1]
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    env = dict(os.environ)
    if env_key:
        env[env_key] = "test-key"
    env["KB_REALTIME_URL"] = f"ws://127.0.0.1:{port}"
    cmd = [CLI, "run", "--provider", provider, "--text", "Say pong then done",
           "--image", IMAGE, "--max-turns", "1", "--max-tokens", "100", "--quiet"]
    p = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True,
                       encoding="utf-8", timeout=30)
    server.shutdown()
    if "err" in holder:
        raise AssertionError("mock handler failed: " + holder["err"])
    if p.returncode != 0 or "result: done" not in p.stdout:
        raise AssertionError(f"{provider} run failed rc={p.returncode}\nSTDOUT:\n{p.stdout}\nSTDERR:\n{p.stderr}")
    return seen

def gemini_handler(ws, seen):
    setup = json.loads(ws.recv())
    assert "setup" in setup, setup
    seen.append(setup)
    ws.send(json.dumps({"setupComplete": {}}))
    turn = json.loads(ws.recv())
    assert "clientContent" in turn, turn
    seen.append(turn)
    ws.send(json.dumps({"serverContent": {
        "modelTurn": {"parts": [{"text": REPLY}]},
        "turnComplete": True,
    }}))

def openai_handler(ws, seen):
    update = json.loads(ws.recv())
    assert update.get("type") == "session.update", update
    seen.append(update)
    ws.send(json.dumps({"type": "session.created"}))
    ws.send(json.dumps({"type": "session.updated"}))
    item = json.loads(ws.recv())
    assert item.get("type") == "conversation.item.create", item
    seen.append(item)
    resp = json.loads(ws.recv())
    assert resp.get("type") == "response.create", resp
    seen.append(resp)
    for part in [REPLY[:12], REPLY[12:]]:
        ws.send(json.dumps({"type": "response.output_text.delta", "delta": part}))
    ws.send(json.dumps({"type": "response.done"}))

def main():
    if not os.path.exists(CLI):
        raise SystemExit("CLI not found: " + CLI)
    seen = run_provider("gemini-live:gemini-live-1", gemini_handler, "GEMINI_API_KEY")
    turn = [m for m in seen if "clientContent" in m][0]
    parts = turn["clientContent"]["turns"][0]["parts"]
    assert any("inlineData" in p and p["inlineData"]["mimeType"] == "image/png" for p in parts), "Gemini image missing"
    print("OK: gemini-live WebSocket protocol + image input")

    for provider, env_key, qwen in [
        ("openai-realtime:gpt-realtime-2.1-mini", "OPENAI_API_KEY", False),
        ("qwen-realtime:qwen3.8-omni-flash-realtime", "DASHSCOPE_API_KEY", True),
    ]:
        seen = run_provider(provider, openai_handler, env_key)
        upd = [m for m in seen if m.get("type") == "session.update"][0]
        if qwen:
            assert upd["session"].get("modalities") == ["text"], upd
        else:
            assert upd["session"].get("output_modalities") == ["text"], upd
        item = [m for m in seen if m.get("type") == "conversation.item.create"][0]
        content = item["item"]["content"]
        assert any(c.get("type") == "input_image" and c.get("image_url", "").startswith("data:image/png;base64,") for c in content), "realtime image missing"
        print(f"OK: {provider} WebSocket protocol + image input")

if __name__ == "__main__":
    main()
