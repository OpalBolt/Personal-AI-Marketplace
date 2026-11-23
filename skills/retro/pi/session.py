#!/usr/bin/env python3
"""Retro facts for one Pi session. usage: session.py [-l] [repo-dir] [session-id|path]
Default: the running session ($PI_SESSION_FILE) when it lives under repo-dir,
else the newest session file of the repo dir. -l lists sessions, newest first.
Facts only — the narrative lives in the raw log the session: line names.
"""
import glob
import json
import os
import signal
import sys
from collections import Counter
from datetime import datetime

signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # `… | head` exits quietly

BIG = 8192  # chars; below this an output is not worth a bigouts line


def munge(path):
    return "--" + path.strip("/").replace("/", "-") + "--"


def sessions_dir(repo):
    return os.path.expanduser(f"~/.pi/agent/sessions/{munge(repo)}")


def to_dt(iso):
    return datetime.fromisoformat(iso.replace("Z", "+00:00"))


def content_len(content):
    if isinstance(content, str):
        return len(content)
    if isinstance(content, list):
        return sum(len(b.get("text", "")) for b in content if isinstance(b, dict))
    return 0


def load_chain(path):
    """Active branch of the session tree, root to leaf. Pi appends entries in
    order, so the last entry in the file is the current leaf."""
    entries = []
    with open(path) as f:
        for line in f:
            try:
                entries.append(json.loads(line))
            except ValueError:
                continue
    if not entries:
        return [], None
    header = entries[0] if entries[0].get("type") == "session" else None
    by_id = {e["id"]: e for e in entries if "id" in e}
    chain, cur = [], entries[-1]
    while cur is not None:
        chain.append(cur)
        cur = by_id.get(cur.get("parentId"))
    chain.reverse()
    return chain, header


def collect(path):
    chain, header = load_chain(path)
    msgs = [e["message"] for e in chain if e.get("type") == "message"
            and isinstance(e.get("message"), dict)]
    # usage entries (cache warm etc.) and branch summaries carry usage too
    extra_usage = [e.get("usage", {}) for e in chain
                   if e.get("type") in ("usage", "branch_summary", "compaction")]
    title = next((e.get("name") for e in reversed(chain)
                  if e.get("type") == "session_info" and e.get("name")), None)

    turns = sum(1 for m in msgs if m.get("role") == "user")
    assistants = [m for m in msgs if m.get("role") == "assistant"]
    results = [m for m in msgs if m.get("role") == "toolResult"]

    models = sorted({m.get("model") for m in assistants if m.get("model")})
    tokens_in = tokens_out = tokens_cache = 0
    cost = 0.0
    cost_known = False
    for u in [m.get("usage") for m in assistants if m.get("usage")] + extra_usage:
        tokens_in += u.get("input") or 0
        tokens_out += u.get("output") or 0
        tokens_cache += (u.get("cacheRead") or 0) + (u.get("cacheWrite") or 0)
        c = (u.get("cost") or {}).get("total")
        if c is not None:
            cost += c
            cost_known = True

    calls = []  # (tool name, canonical arguments)
    for m in assistants:
        content = m.get("content")
        if isinstance(content, list):
            for b in content:
                if not (isinstance(b, dict) and b.get("type") == "toolCall"):
                    continue
                # arguments arrive as a dict or as its repr; canonicalise
                a = b.get("arguments")
                calls.append((b.get("name"),
                              a if isinstance(a, str) else json.dumps(a, sort_keys=True)))
    errors = sum(1 for m in results if m.get("isError"))
    out_sizes = [(m.get("toolName") or "?", content_len(m.get("content"))) for m in results]

    times = [to_dt(e["timestamp"]) for e in chain if e.get("timestamp")]
    duration = int((times[-1] - times[0]).total_seconds()) if len(times) > 1 else 0
    started = times[0].strftime("%Y-%m-%dT%H:%MZ") if times else "?"

    lines = [
        f"session: {os.path.abspath(path)}",
        f"title: {title or '-'}",
        f"started={started} duration_s={duration} models={','.join(models) or '?'}",
        f"turns={turns} messages={len(msgs)} calls={len(calls)} errors={errors}",
        f"tokens_in={tokens_in} tokens_out={tokens_out} tokens_cache={tokens_cache} "
        f"cost={round(cost, 4) if cost_known else '?'}",
    ]
    tools = Counter(name for name, _ in calls)
    lines.append("tools: " + " ".join(f"{n}={c}" for n, c in tools.most_common()))
    extras = Counter((n, a) for n, a in calls)
    rep = Counter()
    for (n, _), c in extras.items():
        if c > 1:
            rep[n] += c - 1
    if rep:
        lines.append("repeats: " + " ".join(f"{n}={c}" for n, c in rep.most_common()))
    big = sorted((s for s in out_sizes if s[1] > BIG), key=lambda t: -t[1])[:3]
    if big:
        lines.append("bigouts: " + " ".join(f"{n}={s // 1000}k" for n, s in big))
    return lines


def list_sessions(repo):
    files = sorted(glob.glob(os.path.join(sessions_dir(repo), "*.jsonl")),
                   key=os.path.getmtime, reverse=True)
    for path in files:
        sid = os.path.basename(path).split("_", 1)[1][:8]
        raw = open(path, errors="replace").read()
        turns = raw.count('"role":"user"')
        name = ""
        for line in reversed(raw.splitlines()):
            if '"session_info"' in line:
                try:
                    name = json.loads(line).get("name") or ""
                except ValueError:
                    pass
                if name:
                    break
        stamp = os.path.basename(path).split("_")[0][:16].replace("T", " ")
        print(f"{stamp}  {sid}  {turns:>4} turns  {name or '-'}")


def selftest():
    lines = [
        json.dumps({"type": "session", "version": 3, "id": "u", "cwd": "/x"}),
        json.dumps({"type": "message", "id": "a", "parentId": None,
                    "timestamp": "2026-01-01T10:00:00Z",
                    "message": {"role": "user", "content": "hi"}}),
        json.dumps({"type": "message", "id": "b", "parentId": "a",
                    "timestamp": "2026-01-01T10:00:05Z",
                    "message": {"role": "assistant", "model": "m/1", "content": [
                        {"type": "toolCall", "name": "read", "arguments": "{'path': 1}"},
                        {"type": "toolCall", "name": "read", "arguments": "{'path': 1}"},
                        {"type": "toolCall", "name": "bash", "arguments": "{'command': 2}"}],
                        "usage": {"input": 10, "output": 5, "cacheRead": 100,
                                  "cost": {"total": 0.01}}}}),
        json.dumps({"type": "message", "id": "c", "parentId": "b",
                    "timestamp": "2026-01-01T10:00:06Z",
                    "message": {"role": "toolResult", "toolName": "read",
                                "content": "x" * 9000, "isError": False}}),
        json.dumps({"type": "message", "id": "d", "parentId": "c",
                    "timestamp": "2026-01-01T10:00:07Z",
                    "message": {"role": "toolResult", "toolName": "bash",
                                "content": "err", "isError": True}}),
        json.dumps({"type": "session_info", "id": "e", "parentId": "d",
                    "timestamp": "2026-01-01T10:00:08Z", "name": "fixture"}),
    ]
    import tempfile
    with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False) as f:
        f.write("\n".join(lines) + "\n")
        path = f.name
    out = collect(path)
    os.unlink(path)
    joined = "\n".join(out)
    for want in ["title: fixture", "turns=1 messages=4 calls=3 errors=1",
                 "tokens_in=10 tokens_out=5 tokens_cache=100 cost=0.01",
                 "models=m/1", "duration_s=8",
                 "tools: read=2 bash=1", "repeats: read=1", "bigouts: read=9k"]:
        assert want in joined, f"missing {want!r} in:\n{joined}"
    print("ok")


args = sys.argv[1:]
if args == ["--selftest"]:
    selftest()
    sys.exit()
listing = False
if args and args[0] == "-l":
    listing = True
    args = args[1:]
repo = os.path.abspath(args[0]) if args else os.getcwd()
if listing:
    list_sessions(repo)
    sys.exit()
sid = args[1] if len(args) > 1 else None
path = None
if sid and (os.sep in sid or sid.endswith(".jsonl")):
    path = sid  # an explicit path wins
else:
    env = os.environ.get("PI_SESSION_FILE", "")
    if not sid and env and munge(repo) in env:
        path = env
    else:
        files = glob.glob(os.path.join(sessions_dir(repo), f"*{sid or ''}*.jsonl"))
        if files:
            path = max(files, key=os.path.getmtime)
if not path or not os.path.exists(path):
    sys.exit(f"session: no session found for {repo}" + (f" matching {sid}" if sid else ""))
print("\n".join(collect(path)))
