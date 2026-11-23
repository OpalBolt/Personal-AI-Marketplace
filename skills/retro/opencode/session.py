#!/usr/bin/env python3
"""Retro facts for one OpenCode session. usage: session.py [-l] [repo-dir] [session-id]
Reads the SQLite store read-only (opencode owns the file; never open rw).
Default: newest top-level session whose directory is repo-dir. -l lists them.
Facts only — the narrative lives in the message/part rows the session: line names.
shortcut: pre-SQLite installs kept JSON files under storage/ — not supported here.
"""
import json
import os
import signal
import sqlite3
import sys
import time
from collections import Counter

signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # `… | head` exits quietly

def db_path():
    p = os.environ.get("OPENCODE_DB")
    if p:
        return p
    return os.path.join(os.environ.get("XDG_DATA_HOME",
                                       os.path.expanduser("~/.local/share")),
                        "opencode", "opencode.db")


def connect(path):
    uri = f"file:{path}?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    conn.row_factory = sqlite3.Row
    return conn


def rows(conn, sql, args=()):
    try:
        return conn.execute(sql, args).fetchall()
    except sqlite3.Error:
        return []  # schema drifts across opencode releases; fail soft, print ?


def row_session(conn, repo, sid):
    # repo "all" surveys every repo; the facts block carries repo: anyway
    where, args_ = "parent_id IS NULL", []
    if repo and repo != "all":
        where += " AND directory = ?"
        args_.append(repo)
    if sid:
        where += " AND id LIKE ?"
        args_.append(f"%{sid}%")
    return rows(conn, f"SELECT * FROM session WHERE {where} "
                      "ORDER BY time_updated DESC", tuple(args_))


def collect(conn, s):
    sid = s["id"]
    msgs = [json.loads(r["data"]) for r in
            rows(conn, "SELECT data FROM message WHERE session_id = ? "
                       "ORDER BY time_created", (sid,))
            if r["data"]]
    parts = [json.loads(r["data"]) for r in
             rows(conn, "SELECT data FROM part WHERE session_id = ? "
                        "AND json_extract(data, '$.type') = 'tool'", (sid,))
             if r["data"]]

    turns = sum(1 for m in msgs if m.get("role") == "user")
    models = sorted({m.get("modelID") for m in msgs if m.get("modelID")})
    calls = [(p.get("tool") or "?", json.dumps(p.get("state", {}).get("input") or {},
                                               sort_keys=True)) for p in parts]
    errors = sum(1 for p in parts if p.get("state", {}).get("status") == "error")
    out_sizes = [(p.get("tool") or "?",
                  len(p.get("state", {}).get("output") or "")) for p in parts]

    t_in = s["tokens_input"] if s["tokens_input"] is not None else "?"
    t_out = s["tokens_output"] if s["tokens_output"] is not None else "?"
    t_cache = (s["tokens_cache_read"] + s["tokens_cache_write"]
               if s["tokens_cache_read"] is not None else "?")
    cost = s["cost"] if s["cost"] is not None else "?"

    created = s["time_created"]
    started = time.strftime("%Y-%m-%dT%H:%MZ", time.gmtime(created / 1000)) \
        if created else "?"
    duration = int((s["time_updated"] - created) / 1000) if created else "?"

    model = models[-1] if models else (json.loads(s["model"] or "{}").get("id")
                                       if s["model"] else "?")
    lines = [
        f"session: {sid}  db: {db_path()}",
        f"repo: {s['directory'] or '-'}",
        f"title: {s['title'] or '-'}",
        f"started={started} duration_s={duration} models={','.join(models) or model}",
        f"turns={turns} messages={len(msgs)} calls={len(calls)} errors={errors}",
        f"tokens_in={t_in} tokens_out={t_out} tokens_cache={t_cache} cost={cost}",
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
    big = sorted((t for t in out_sizes if t[1] > 8192), key=lambda t: -t[1])[:3]
    if big:
        lines.append("bigouts: " + " ".join(f"{n}={s_ // 1000}k" for n, s_ in big))
    return lines


def selftest():
    conn = sqlite3.connect(":memory:")
    conn.row_factory = sqlite3.Row
    conn.executescript("""
    CREATE TABLE session(id TEXT, parent_id TEXT, directory TEXT, title TEXT,
      model TEXT, cost REAL, tokens_input INT, tokens_output INT,
      tokens_cache_read INT, tokens_cache_write INT,
      time_created INT, time_updated INT);
    CREATE TABLE message(session_id TEXT, data TEXT, time_created INT);
    CREATE TABLE part(session_id TEXT, data TEXT);
    """)
    conn.execute("INSERT INTO session VALUES('ses_1', NULL, '/x', 'fixture', "
                 "'{\"id\":\"m1\"}', 0.5, 100, 20, 30, 5, 1767225600000, 1767226200000)")
    conn.execute("INSERT INTO message VALUES('ses_1', ?, 1)",
                 (json.dumps({"role": "user"}),))
    conn.execute("INSERT INTO message VALUES('ses_1', ?, 2)",
                 (json.dumps({"role": "assistant", "modelID": "m1"}),))
    for tool, args, status in [("read", '{"path":1}', "completed"),
                               ("read", '{"path":1}', "completed"),
                               ("bash", '{"command":2}', "error")]:
        conn.execute("INSERT INTO part VALUES('ses_1', ?)",
                     (json.dumps({"type": "tool", "tool": tool,
                                  "state": {"input": json.loads(args),
                                            "status": status,
                                            "output": "x" * 9000 if tool == "read"
                                            else "err"}}),))
    s = row_session(conn, "/x", None)[0]
    s_all = row_session(conn, "all", None)
    assert len(s_all) == 1, s_all
    joined = "\n".join(collect(conn, s))
    for want in ["repo: /x", "title: fixture", "turns=1 messages=2 calls=3 errors=1",
                 "tokens_in=100 tokens_out=20 tokens_cache=35 cost=0.5",
                 "duration_s=600", "tools: read=2 bash=1", "repeats: read=1",
                 "bigouts: read=9k"]:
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
repo = args[0] if args else os.getcwd()
if repo != "all":
    repo = os.path.abspath(repo)
sid = args[1] if len(args) > 1 else None
path = db_path()
if not os.path.exists(path):
    sys.exit(f"session: no opencode db at {path}")
conn = connect(path)
found = row_session(conn, repo, sid)
if listing:
    for s in found[:15]:
        stamp = time.strftime("%Y-%m-%d %H:%M",
                              time.localtime((s["time_updated"] or 0) / 1000))
        print(f"{stamp}  {s['id'][:12]}  {s['title'] or '-'}  [{s['directory']}]")
    sys.exit()
if not found:
    sys.exit(f"session: no opencode session found for {repo}"
             + (f" matching {sid}" if sid else ""))
print("\n".join(collect(conn, found[0])))
