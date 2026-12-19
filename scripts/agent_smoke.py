#!/usr/bin/env python3
"""Protocol smoke test for kb-agent (no network, dry-run only).

Usage: python scripts/agent_smoke.py [path/to/agent.exe]
Default path: _build/native/debug/build/cmd/agent/agent.exe
"""
import json, os, queue, subprocess, sys, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
exe = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    ROOT, "_build", "native", "debug", "build", "cmd", "agent", "agent.exe"
)
if not os.path.exists(exe):
    print("agent executable not found:", exe)
    sys.exit(2)

p = subprocess.Popen([exe], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                     stderr=subprocess.PIPE, text=True, encoding="utf-8", bufsize=1)
q = queue.Queue()

def reader():
    for line in p.stdout:
        q.put(line.rstrip("\n"))

threading.Thread(target=reader, daemon=True).start()

def send(obj):
    p.stdin.write(json.dumps(obj, ensure_ascii=False) + "\n")
    p.stdin.flush()

def drain(seconds=0.8):
    end = time.time() + seconds
    out = []
    while time.time() < end:
        try:
            out.append(json.loads(q.get(timeout=0.05)))
        except queue.Empty:
            pass
    return out

try:
    ev = drain(0.8)
    assert any(e.get("type") == "ready" for e in ev), "missing ready"
    send({"type": "config", "provider": "fake:demo", "live": False})
    ev = drain(0.4)
    assert any(e.get("type") == "config" and e.get("ok") for e in ev), "config failed"
    send({"type": "listen.start"})
    send({"type": "text", "text": "向下滚动"})
    ev = drain(1.2)
    assert any(e.get("type") == "action" and e.get("status") == "ok" for e in ev), "scroll failed"
    assert any(e.get("type") == "done" for e in ev), "scroll did not finish"
    send({"type": "text", "text": "输入 hello world"})
    ev = drain(1.0)
    assert any(e.get("type") == "action" and e.get("status") == "ok" for e in ev), "dictation failed"
    assert not any(e.get("type") == "confirm.request" for e in ev), "dictation should not confirm"
    send({"type": "text", "text": "press alt+f4"})
    ev = drain(1.0)
    req = next((e for e in ev if e.get("type") == "confirm.request"), None)
    assert req is not None, "alt+f4 should require confirmation"
    assert any(e.get("state") == "paused" for e in ev), "should pause for confirmation"
    send({"type": "confirm", "id": req["id"], "approve": True})
    ev = drain(1.2)
    assert any(e.get("type") == "confirm.resolved" and e.get("approved") for e in ev)
    assert any(e.get("type") == "done" for e in ev), "confirm path did not finish"
    send({"type": "text", "text": "随便做点什么复杂任务"})
    ev = drain(2.0)
    assert any(e.get("type") == "done" for e in ev), "fake planner demo did not finish"
    assert not any(e.get("type") == "confirm.request" for e in ev), "benign demo should not confirm"
    send({"type": "text", "text": "你好 我现在是在哪个屏幕上面"})
    ev = drain(1.2)
    done = next((e for e in ev if e.get("type") == "done"), None)
    assert done is not None and "显示器" in done.get("summary", "") and "前台窗口" in done.get("summary", ""), "screen question should be answered locally"
    assert not any(e.get("type") == "action" and e.get("line") == "plan" for e in ev), "screen question should not call planner"
    send({"type": "text", "text": "棉袄你好"})
    ev = drain(1.0)
    done = next((e for e in ev if e.get("type") == "done"), None)
    assert done is not None and "你好，我是 kb" in done.get("summary", ""), "noisy greeting should be normalized"
    send({"type": "stop"})
    send({"type": "shutdown"})
    drain(0.5)
    p.wait(timeout=5)
    print("OK: kb-agent smoke test passed")
finally:
    if p.poll() is None:
        p.kill()
