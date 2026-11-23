#!/usr/bin/env python3
"""Retro facts for one Copilot CLI session. usage: session.py [-l] [repo-dir] [session-dir]
Default: the newest session in ~/.copilot/session-state whose cwd is repo-dir.
Facts only — the narrative lives in the raw events.jsonl the session: line names.

shortcut: main-session events are the ones without an agentId; sub-agent
events carry one. Token/turn fields print ? until verified on a live install.
"""
import glob
import json
import os
import signal
import sys
from collections import Counter

signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # `… | head` exits quietly

ROOT = os.path.expanduser("~/.copilot/session-state")


def find_logs(repo):
    logs = []
    for path in glob.glob(os.path.join(ROOT, "*", "events.jsonl")):
        try:
            with open(path) as f:
                head = json.loads(f.readline())
        except (OSError, ValueError):
            continue
        if ((head.get("data", {}).get("context") or {}).get("cwd") == repo):
            logs.append(path)
    return sorted(logs, key=os.path.getmtime, reverse=True)


def find_all_logs():
    return sorted(glob.glob(os.path.join(ROOT, "*", "events.jsonl")),
                  key=os.path.getmtime, reverse=True)


def log_repo(path):
    try:
        with open(path) as f:
            head = json.loads(f.readline())
        return head.get("data", {}).get("context", {}).get("cwd") or "-"
    except (OSError, ValueError, AttributeError):
        return "-"


def collect(path):
    events = []
    with open(path) as f:
        for line in f:
            try:
                events.append(json.loads(line))
            except ValueError:
                continue
    main = [e for e in events if not e.get("agentId")]

    calls = []
    for e in main:
        if e.get("type") == "tool.execution_start":
            d = e.get("data", {})
            calls.append((d.get("toolName") or "?",
                          json.dumps(d.get("arguments") or {}, sort_keys=True)))

    started = "?"
    if main and main[0].get("timestamp"):
        started = str(main[0]["timestamp"])[:16].replace("T", " ")

    turns = sum(1 for e in main if str(e.get("type", "")).startswith("user"))
    lines = [
        f"session: {os.path.abspath(path)}",
        f"repo: {log_repo(path)}",
        f"title: {os.path.basename(os.path.dirname(path))}",
        f"started={started} duration_s=? models=?",
        f"turns={turns or '?'} messages=? calls={len(calls)} errors=?",
        "tokens_in=? tokens_out=? tokens_cache=? cost=?",
    ]
    tools = Counter(n for n, _ in calls)
    lines.append("tools: " + (" ".join(f"{n}={c}" for n, c in tools.most_common()) or "-"))
    extras = Counter(calls)
    rep = Counter()
    for (n, _), c in extras.items():
        if c > 1:
            rep[n] += c - 1
    if rep:
        lines.append("repeats: " + " ".join(f"{n}={c}" for n, c in rep.most_common()))
    return lines


def selftest():
    lines = [
        json.dumps({"type": "session.start", "data": {"context": {"cwd": "/x"}}}),
        json.dumps({"type": "user_message", "timestamp": "2026-01-01T10:00:00Z",
                    "data": {"text": "hi"}}),
        json.dumps({"type": "tool.execution_start", "timestamp": "2026-01-01T10:00:01Z",
                    "data": {"toolName": "read", "arguments": {"path": 1}}}),
        json.dumps({"type": "tool.execution_start", "timestamp": "2026-01-01T10:00:02Z",
                    "data": {"toolName": "read", "arguments": {"path": 1}}}),
        json.dumps({"type": "tool.execution_start", "timestamp": "2026-01-01T10:00:03Z",
                    "agentId": "sub", "data": {"toolName": "edit",
                                               "arguments": {"path": 9}}}),
    ]
    import tempfile
    with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False) as f:
        f.write("\n".join(lines) + "\n")
        path = f.name
    out = collect(path)
    os.unlink(path)
    joined = "\n".join(out)
    for want in ["repo: /x", "calls=2", "tools: read=2", "repeats: read=1", "turns=1"]:
        assert want in joined, f"missing {want!r} in:\n{joined}"
    assert "edit" not in joined.split("tools:", 1)[1], "sub-agent call leaked in"
    print("ok")


args = sys.argv[1:]
if args == ["--selftest"]:
    selftest()
    sys.exit()
repo = args[0] if args else None
listing = False
if args and args[0] == "-l":
    listing = True
    args = args[1:]
    repo = args[0] if args else None
if repo == "all":
    logs = find_all_logs()
else:
    repo = os.path.abspath(repo) if repo else os.getcwd()
    logs = find_logs(repo)
sid = args[1] if len(args) > 1 else None
if sid:
    logs = [p for p in logs if sid in p]
if listing:
    for path in logs:
        import time
        print(f"{time.strftime('%Y-%m-%d %H:%M', time.localtime(os.path.getmtime(path)))}  "
              f"{os.path.basename(os.path.dirname(path))[:12]}  "
              f"[{log_repo(path)}]  {path}")
    sys.exit()
if not logs:
    sys.exit(f"session: no copilot session found for {repo}"
             + (f" matching {sid}" if sid else ""))
print("\n".join(collect(logs[0])))
