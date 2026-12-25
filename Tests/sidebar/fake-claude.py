#!/usr/bin/env python3
"""Stands in for Claude Code in the sidebar's tests: same line format, scripted answers. The user's message picks the script."""
import json, os, sys, time
def out(m): sys.stdout.write(json.dumps(m) + "\n"); sys.stdout.flush()
def event(e): out({"type": "stream_event", "event": e})
def text(*parts):
    event({"type": "content_block_start", "content_block": {"type": "text"}})
    for p in parts: event({"type": "content_block_delta", "delta": {"type": "text_delta", "text": p}}); time.sleep(.03)
def result(**k): out({"type": "result", "is_error": False, "result": "", **k})
def init(tools=("mcp__safari__navigate",), status="connected"): out({"type": "system", "subtype": "init", "tools": list(tools), "mcp_servers": [{"name": "safari", "status": status}]})
calls = 0
def tool(name, args, past_stop=False):
    """Announces a call, asks for permission and returns the answer. Returns None if interrupted meanwhile."""
    global calls; calls += 1; i = f"t{calls}"
    out({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": i, "name": name, "input": args}]}})
    out({"type": "control_request", "request_id": f"p{calls}", "request": {"subtype": "can_use_tool", "tool_name": name, "input": args, "tool_use_id": i}})
    r = answer() or (answer() if past_stop else None); ok = r and r["behavior"] == "allow"
    out({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": i, "is_error": not ok, "content": [{"type": "text", "text": "fine"}] if ok else (r or {}).get("message", "stopped")}]}})
    return r
def answer():
    while True:
        m = json.loads(sys.stdin.readline() or sys.exit(0))
        if m["type"] == "control_response": return m["response"]["response"]
        if m["type"] == "control_request" and m["request"]["subtype"] == "interrupt": return None
for line in iter(sys.stdin.readline, ""):
    m = json.loads(line)
    if m["type"] == "control_request":
        s = m["request"]["subtype"]
        if s == "initialize": out({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"], "response": {"models": [{"value": "default", "displayName": "Default (recommended)"}, {"value": "small", "displayName": "Small"}]}}})
        if s == "set_model": model = m["request"]["model"]
        continue
    if m["type"] != "user": continue
    say = m["message"]["content"]
    if isinstance(say, list):  # a message with attachments: tell what arrived
        init(); text(json.dumps([b["type"] + ":" + (b.get("text") or b["source"]["media_type"] + ":" + b["source"]["data"][:40]) for b in say])); tool("mcp__safari__file_upload", {"tabId": 5, "ref": "ref_1", "paths": ["attachment:1"]}); result(); continue
    if say == "extra": init(["mcp__safari__navigate", "Bash"]); time.sleep(5); continue
    if say == "nobridge": init([], "failed")
    else: init()
    if say in ("hello", "nobridge"): print("not json"); out({"type": "brand_new_thing"}); text("Hel", "lo **you**"); result()
    elif say == "env": text(json.dumps({"env": dict(os.environ), "args": sys.argv[1:], "cwd": os.getcwd()})); result()
    elif say == "model": text(globals().get("model", "none")); result()
    elif say == "read": r = tool("mcp__safari__get_page_text", {"tabId": 5, "max_chars": 90000}); text(json.dumps(r)); result()
    elif say == "act": r = tool("mcp__safari__navigate", {"tabId": 5, "url": "https://example.com/?a=1"}); text(json.dumps(r)); result()
    elif say == "act twice":
        for u in ("https://a.example", "https://b.example"): r = tool("mcp__safari__navigate", {"url": u}); text(r["behavior"])
        result()
    elif say == "shell": r = tool("Bash", {"command": "ls"}); text(json.dumps(r)); result()
    elif say == "ask then stop":
        tool("mcp__safari__navigate", {"url": "https://a.example"})
        late = tool("mcp__safari__get_page_text", {"tabId": 1}, past_stop=True)  # a call that slips in after Stop
        result(is_error=True, subtype="error_during_execution", errors=["interrupted"])
    elif say == "late": text(late["behavior"]); result()
    elif say == "long": text("a"); answer(); result(is_error=True)
    elif say == "hang": text("a"); time.sleep(60)
    elif say == "login": result(is_error=True, result="Not logged in · Please run /login")
    elif say == "crash": sys.stderr.write("something broke"); sys.exit(3)
