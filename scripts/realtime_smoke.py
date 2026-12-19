#!/usr/bin/env python3
"""Smoke test realtime WebSocket provider adapters against local mock servers.

Requires: pip install websockets (uses sync server), built kb CLI debug binary.
No external network or API keys are used: KB_REALTIME_URL points at localhost.
Covers: Gemini Live / Gemini 3.8 Live, OpenAI Realtime, Qwen Omni Realtime,
Grok Voice 3.0, Nova 2 Sonic (gateway path), Azure Voice Live, OpenAI GPT-Live,
Doubao Seed Realtime 1.0, and Baidu realtime interaction.
"""
import json, os, subprocess, sys, threading
from websockets.sync.server import serve

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLI = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    ROOT, "_build", "native", "debug", "build", "cmd", "main", "main.exe"
)
IMAGE = os.path.join(ROOT, "assets", "kb-logo.png")
REPLY = 'say "pong"\ndone "ok"\n'


def run_provider(provider, handler, env_key, extra_env=None, expect_image=True):
    seen = []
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
    if extra_env:
        env.update(extra_env)
    cmd = [CLI, "run", "--provider", provider, "--text", "Say pong then done",
           "--max-turns", "1", "--max-tokens", "100", "--quiet"]
    if expect_image:
        cmd += ["--image", IMAGE]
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


def azure_handler(ws, seen):
    assert ws.request.headers.get("api-key") == "test-key", ws.request.headers
    update = json.loads(ws.recv())
    assert update.get("type") == "session.update", update
    assert update["session"].get("modalities") == ["text"], update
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


def gpt_live_handler(ws, seen):
    start = json.loads(ws.recv())
    assert start.get("type") == "session.start", start
    assert start["session"].get("model") == "gpt-live-1.2", start
    texts = [part.get("text", "") for msg in start["session"].get("input", [])
             for part in msg.get("content", [])]
    assert any("Say pong" in t for t in texts), start
    seen.append(start)
    ws.send(json.dumps({"type": "session.started", "session": {"id": "live-1"}}))

    def recv_non_audio():
        while True:
            msg = json.loads(ws.recv())
            if msg.get("type") == "session.input_audio.append":
                continue
            return msg

    instructions = recv_non_audio()
    assert instructions.get("type") == "session.instructions.append", instructions
    seen.append(instructions)
    ws.send(json.dumps({"type": "session.instructions.appended",
                        "client_event_id": instructions.get("event_id")}))
    commentary = recv_non_audio()
    assert commentary.get("type") == "session.commentary.append", commentary
    seen.append(commentary)
    ws.send(json.dumps({"type": "session.commentary.appended",
                        "client_event_id": commentary.get("event_id")}))
    for part in [REPLY[:12], REPLY[12:]]:
        ws.send(json.dumps({"type": "session.output_transcript.delta", "delta": part,
                            "start_ms": 0, "end_ms": 10}))
    while True:
        try:
            msg = json.loads(ws.recv(timeout=5))
        except Exception:
            break
        if msg.get("type") == "session.close":
            seen.append(msg)
            ws.send(json.dumps({"type": "session.closed"}))
            break


def doubao_handler(ws, seen):
    assert ws.request.headers.get("X-Api-Key") == "test-key", ws.request.headers
    create = json.loads(ws.recv())
    assert create.get("type") == "session.create", create
    assert create["session"].get("model") == "1.3.0.0", create
    assert create["session"].get("audio", {}).get("output", {}).get("voice"), create
    seen.append(create)
    ws.send(json.dumps({"type": "session.created", "session": {"id": "d1"}}))
    got_image = False
    got_commit = False
    seen_context = False
    while not got_commit:
        msg = json.loads(ws.recv())
        seen.append(msg)
        typ = msg.get("type")
        if typ == "input_image_buffer.append":
            got_image = True
        elif typ == "conversation.item.create":
            seen_context = True
        elif typ == "input_audio_buffer.commit":
            got_commit = True
    assert got_image, "doubao image missing"
    assert seen_context, "doubao context missing"
    for part in [REPLY[:12], REPLY[12:]]:
        ws.send(json.dumps({"type": "response.output_text.delta", "delta": part}))
    ws.send(json.dumps({"type": "response.output_text.done", "text": REPLY}))
    ws.send(json.dumps({"type": "response.done"}))
    try:
        while True:
            msg = json.loads(ws.recv(timeout=3))
            if msg.get("type") == "session.close":
                ws.send(json.dumps({"type": "session.closed"}))
                break
    except Exception:
        pass


def baidu_handler(ws, seen):
    got_image = False
    while True:
        frame = ws.recv()
        if isinstance(frame, bytes):
            frame = frame.decode("utf-8")
        if frame.startswith("[E]:[IMG]:"):
            got_image = True
            continue
        if frame.startswith("[T]:"):
            seen.append(frame)
            break
    assert got_image, "baidu image missing"
    ws.send("[Q]:[M]:Say pong")
    ws.send("[Q]:Say pong then done")
    ws.send("[A]:[M]:say \"pong\"")
    ws.send("[A]:" + REPLY)


def main():
    if not os.path.exists(CLI):
        raise SystemExit("CLI not found: " + CLI)
    seen = run_provider("gemini-live:gemini-live-1", gemini_handler, "GEMINI_API_KEY")
    turn = [m for m in seen if "clientContent" in m][0]
    parts = turn["clientContent"]["turns"][0]["parts"]
    assert any("inlineData" in p and p["inlineData"]["mimeType"] == "image/png" for p in parts), "Gemini image missing"
    print("OK: gemini-live WebSocket protocol + image input")

    seen = run_provider("gemini-3.8-live", gemini_handler, "GEMINI_API_KEY")
    setup = seen[0]["setup"]
    assert setup.get("model") == "models/gemini-3.8-live", setup
    print("OK: gemini-3.8-live (BidiGenerateContent) protocol + image input")

    for provider, env_key, qwen in [
        ("openai-realtime:gpt-realtime-2.1-mini", "OPENAI_API_KEY", False),
        ("qwen-realtime:qwen3.8-omni-flash-realtime", "DASHSCOPE_API_KEY", True),
        ("grok-voice:grok-voice-3.0", "XAI_API_KEY", False),
        ("nova-sonic", "KB_NOVA_SONIC_API_KEY", False),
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

    seen = run_provider("azure-voice-live", azure_handler, "AZURE_VOICE_LIVE_API_KEY")
    item = [m for m in seen if m.get("type") == "conversation.item.create"][0]
    content = item["item"]["content"]
    assert any(c.get("type") == "input_image" and c.get("image_url", "").startswith("data:image/png;base64,") for c in content), "azure image missing"
    print("OK: azure-voice-live WebSocket protocol + image input")

    seen = run_provider(
        "openai-live:gpt-live-1.2",
        gpt_live_handler,
        "OPENAI_API_KEY",
        extra_env={"KB_OPENAI_LIVE_IDLE_MS": "150", "KB_OPENAI_LIVE_MAX_MS": "5000"},
        expect_image=False,
    )
    print("OK: openai-live (GPT-Live-1.2) /v1/live/sessions protocol")

    run_provider("doubao-realtime", doubao_handler, "DOUBAO_REALTIME_API_KEY")
    print("OK: doubao-realtime (Seed Realtime 1.0) JSON WebSocket protocol + image input")

    seen = run_provider("baidu-realtime", baidu_handler, None)
    assert any(s.startswith("[T]:") for s in seen)
    print("OK: baidu-realtime WebSocket text-prefix protocol + image input")


if __name__ == "__main__":
    main()
