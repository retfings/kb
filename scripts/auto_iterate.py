#!/usr/bin/env python3
"""Log-driven iteration helper.

Reads kb-agent JSONL logs (default: %LOCALAPPDATA%\\kb\\logs\\agent-*.jsonl)
and CLI runs JSONL files (runs/*.jsonl), summarizes failures/retries and writes
a Markdown report for the next fix iteration.

Usage:
  python scripts/auto_iterate.py [--log FILE_OR_DIR] [--runs DIR]
                                 [--out runs/iteration_report.md] [--strict]
"""
import argparse, collections, datetime, glob, json, os, pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

def default_log_dir():
    local = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    return pathlib.Path(local) / "kb" / "logs"

def load_jsonl_files(paths):
    rows = []
    for p in paths:
        try:
            with open(p, "r", encoding="utf-8") as f:
                for i, line in enumerate(f, 1):
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        rows.append((str(p), i, json.loads(line)))
                    except Exception as ex:
                        rows.append((str(p), i, {"_parse_error": str(ex), "_raw": line[:200]}))
        except OSError:
            pass
    return rows

def analyze_agent_logs(paths):
    events = collections.Counter()
    errors = []
    hints = collections.Counter()
    retries = 0
    rejected = 0
    voice_errors = []
    states = collections.Counter()
    for path, line_no, obj in load_jsonl_files(paths):
        if "_parse_error" in obj:
            continue
        msg = obj.get("msg")
        if not isinstance(msg, dict):
            continue
        direction = obj.get("dir")
        if direction != "out":
            continue
        typ = msg.get("type", "")
        events[typ] += 1
        if typ == "error":
            text = str(msg.get("message", ""))
            errors.append((text, msg.get("hint", "")))
            if msg.get("hint"):
                hints[msg["hint"]] += 1
        elif typ == "action":
            line = str(msg.get("line", ""))
            if line == "retry":
                retries += 1
            if msg.get("status") in ("rejected", "denied", "error"):
                rejected += 1
                if msg.get("status") == "rejected":
                    errors.append((f"rejected {line}: {msg.get('detail','')}", "模型输出了无法解析/拒绝的命令；检查提示词或截图清晰度。"))
        elif typ == "state":
            states[str(msg.get("state", ""))] += 1
        elif typ == "voice.error":
            voice_errors.append(str(msg.get("message", "")))
    return {
        "events": events, "errors": errors, "hints": hints, "retries": retries,
        "rejected": rejected, "states": states, "voice_errors": voice_errors,
    }

def analyze_cli_runs(paths):
    run_status = collections.Counter()
    errors = collections.Counter()
    for path, line_no, obj in load_jsonl_files(paths):
        kind = obj.get("kind") or obj.get("event") or obj.get("type")
        if kind == "run_done":
            run_status[str(obj.get("status", "?"))] += 1
        if kind in ("provider_error", "rejected", "denied", "stream_diverged", "reply_cut"):
            errors[kind] += 1
    return run_status, errors

def collect_files(target, default_dir):
    if target:
        p = pathlib.Path(target)
        if p.is_dir():
            return sorted(p.glob("*.jsonl"))
        return [p]
    return sorted(default_dir.glob("agent-*.jsonl"))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", help="agent log file or directory")
    ap.add_argument("--runs", default=str(ROOT / "runs"), help="CLI runs directory")
    ap.add_argument("--out", default=str(ROOT / "runs" / "iteration_report.md"))
    ap.add_argument("--strict", action="store_true", help="exit 1 if failures found")
    args = ap.parse_args()

    log_files = collect_files(args.log, default_log_dir())
    agent = analyze_agent_logs(log_files)
    run_files = sorted(pathlib.Path(args.runs).glob("*.jsonl")) if pathlib.Path(args.runs).is_dir() else []
    run_status, cli_errors = analyze_cli_runs(run_files)

    lines = []
    lines.append("# kb log iteration report")
    lines.append("")
    lines.append(f"Generated: {datetime.datetime.now().isoformat(timespec='seconds')}")
    lines.append("")
    lines.append("## Inputs")
    lines.append(f"- agent logs: {len(log_files)} file(s)" + (f" ({log_files[0]} ...)" if log_files else ""))
    lines.append(f"- CLI runs: {len(run_files)} file(s) in {args.runs}")
    lines.append("")
    lines.append("## Agent summary")
    for k, v in agent["events"].most_common():
        lines.append(f"- {k}: {v}")
    lines.append(f"- automatic retries: {agent['retries']}")
    lines.append(f"- rejected/denied/error actions: {agent['rejected']}")
    lines.append("")
    if agent["states"]:
        lines.append("State transitions: " + ", ".join(f"{k}={v}" for k, v in agent["states"].items()))
        lines.append("")
    lines.append("## Failures / diagnostics")
    if agent["errors"]:
        for msg, hint in agent["errors"][-30:]:
            lines.append(f"- error: {msg}")
            if hint:
                lines.append(f"  - hint: {hint}")
    else:
        lines.append("- no agent errors in the scanned logs")
    if agent["voice_errors"]:
        for msg in agent["voice_errors"][-10:]:
            lines.append(f"- voice error: {msg}")
    if cli_errors:
        lines.append("")
        lines.append("CLI run error events: " + ", ".join(f"{k}={v}" for k, v in cli_errors.items()))
    if run_status:
        lines.append("")
        lines.append("CLI run results: " + ", ".join(f"{k}={v}" for k, v in run_status.items()))
    lines.append("")
    if agent["hints"]:
        lines.append("## Suggested next iterations")
        for hint, count in agent["hints"].most_common():
            lines.append(f"- ({count}x) {hint}")
        lines.append("")

    report = "\n".join(lines) + "\n"
    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(report, encoding="utf-8")
    print(report)
    print(f"report written: {out_path}")
    if args.strict and (agent["errors"] or agent["voice_errors"] or cli_errors):
        sys.exit(1)

if __name__ == "__main__":
    main()
