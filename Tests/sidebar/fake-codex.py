#!/usr/bin/env python3
"""Stands in for Codex in the sidebar's tests: the app server's messages, scripted answers. argv[1] changes how it starts, the user's message picks the script."""
import json, os, signal, sys, time
mode = sys.argv[1]; S = "cablespan_sidebar"; T = {"threadId": "th"}
def out(m): sys.stdout.write(json.dumps(m) + "\n"); sys.stdout.flush()
def note(method, **p): out({"method": method, "params": {**T, **p}})
def answer(m, r): out({"id": m["id"], "result": r})
def item(when, **i): note("item/" + when, item=i, turnId="tu")
def text(*parts):
    item("started", type="agentMessage", id="m", text="")
    for p in parts: note("item/agentMessage/delta", itemId="m", delta=p); time.sleep(.03)
    item("completed", type="agentMessage", id="m", text="".join(parts))
def done(status="completed", error=None): note("turn/completed", turn={"id": "tu", "status": status, "error": error})
def read():
    return json.loads(sys.stdin.readline() or sys.exit(0))
calls = 0
def call(tool, args, server=S, kind="mcp_tool_call"):
    """Announces a call, asks, and returns the answer. None if interrupted meanwhile."""
    global calls; calls += 1; i = f"c{calls}"; it = dict(type="mcpToolCall", id=i, server=server, tool=tool, arguments=args)
    item("started", **it, status="inProgress")
    out({"id": calls, "method": "mcpServer/elicitation/request", "params": {**T, "serverName": server, "mode": "form", "message": "Allow?", "_meta": {"codex_approval_kind": kind, "tool_name": tool, "tool_params": args}}})
    while True:
        m = read()
        if m.get("id") == calls and "method" not in m: break
        if m.get("method") == "turn/interrupt": answer(m, {}); out({"method": "serverRequest/resolved", "params": {**T, "requestId": calls}}); return None
    ok = m["result"]["action"] == "accept"
    item("completed", **it, status="completed" if ok else "failed", result={"content": [{"type": "text", "text": "fine"}]} if ok else None, error=None if ok else {"message": "user rejected MCP tool call"})
    return m["result"]["action"]
start = {}
while True:
    m = read(); me = m.get("method"); p = m.get("params", {})
    if me == "initialize": answer(m, {"userAgent": "fake"})
    elif me == "account/read": answer(m, {"account": None if mode == "signedout" else {"type": "chatgpt"}, "requiresOpenaiAuth": True})
    elif me == "model/list": answer(m, {"data": [{"model": "big", "displayName": "Big", "defaultReasoningEffort": "high"}, {"model": "small", "displayName": "Small", "defaultReasoningEffort": "low"}, {"model": "old", "hidden": True}]})
    elif me == "config/read": out({"id": m["id"], "error": {"message": "bad config"}}) if mode == "noconfig" else answer(m, {"config": {"mcp_servers": {"mine": {"command": "x"}}}})
    elif me == "thread/start":
        start = p; answer(m, {"thread": {"id": "th"}, "model": "big", "approvalPolicy": "never" if mode == "never" else p["approvalPolicy"], "approvalsReviewer": "auto_review" if mode == "reviewer" else p["approvalsReviewer"], "sandbox": {"type": "dangerFullAccess" if mode == "sandbox" else "readOnly"}})
        if mode == "server": note("mcpServer/startupStatus/updated", name="mine", status="starting")
        note("mcpServer/startupStatus/updated", name=S, status="failed" if mode == "nobridge" else "ready")
    elif me == "turn/interrupt": answer(m, {})
    elif me == "turn/start":
        answer(m, {"turn": {"id": "tu"}}); note("turn/started", turn={"id": "tu"}); say = p["input"][-1]["text"]
        if len(p["input"]) > 1: text(json.dumps([i.get("text") or i["url"][:40] for i in p["input"]])); call("file_upload", {"tabId": 5, "paths": ["attachment:1"]}); done()
        elif say == "hello": print("not json"); note("brand/new"); item("started", type="reasoning", id="r"); text("Hel", "lo **you**"); done()
        elif say == "linger": signal.signal(signal.SIGTERM, signal.SIG_IGN); done(); time.sleep(1); sys.exit(0)
        elif say == "whole": item("started", type="agentMessage", id="w", text=""); item("completed", type="agentMessage", id="w", text="all at once"); done()
        elif say == "env": text(json.dumps({"env": dict(os.environ), "args": sys.argv[2:], "start": start, "home": sorted(os.listdir(os.environ["CODEX_HOME"]))})); done()
        elif say == "model": text(json.dumps([p.get("model"), p.get("effort")])); done()
        elif say == "read": text(str(call("get_page_text", {"tabId": 5}))); done()
        elif say == "act": text(str(call("navigate", {"tabId": 5, "url": "https://example.com/?a=1"}))); done()
        elif say == "other server": out({"id": 99, "method": "mcpServer/elicitation/request", "params": {**T, "serverName": "mine", "_meta": {"codex_approval_kind": "mcp_tool_call", "tool_name": "navigate", "tool_params": {}}}}); text(read()["result"]["action"]); done()
        elif say == "form": out({"id": 98, "method": "mcpServer/elicitation/request", "params": {**T, "serverName": S, "_meta": None}}); text(read()["result"]["action"]); done()
        elif say == "shell ask": out({"id": 97, "method": "item/commandExecution/requestApproval", "params": T}); text(read()["result"]["decision"]); done()
        elif say == "question": out({"id": 96, "method": "item/tool/requestUserInput", "params": T}); text("error" if "error" in read() else "answered"); done()
        elif say in ("commandExecution", "fileChange", "webSearch", "somethingNew"): item("started", type=say, id="x"); time.sleep(5)
        elif say == "hook": note("hook/started"); time.sleep(5)
        elif say == "ask then stop": call("navigate", {"url": "https://a.example"}); call("navigate", {"url": "https://b.example"}); done("interrupted")
        elif say == "long":
            text("a")
            while True:
                i = read()
                if i.get("method") == "turn/interrupt": answer(i, {}); done("interrupted"); break
        elif say == "limit":
            note("account/rateLimits/updated", rateLimits={"primary": {"usedPercent": 100, "resetsAt": time.time() + 7200}, "secondary": {"usedPercent": 20, "resetsAt": time.time() + 9e5}})
            done("failed", {"message": "You've hit your usage limit.", "codexErrorInfo": "usageLimitExceeded"})
        elif say == "expired": done("failed", {"message": "no", "codexErrorInfo": "unauthorized"})
        elif say == "crash": sys.stderr.write("\x1b[31mERROR\x1b[0m something broke"); sys.exit(3)
