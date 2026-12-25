#!/usr/bin/env python3
"""Stands in for the safari-bridge helper: the same tool names over MCP, on pages it fetches from the test site itself. Never touches Safari."""
import html, json, re, subprocess, sys, threading, time, urllib.request
allowed = sys.argv[1]; tabs = {}; lock = threading.Lock(); cancelled = set()
def out(m):
    with lock: sys.stdout.write(json.dumps({"jsonrpc": "2.0", **m}) + "\n"); sys.stdout.flush()
def log(s):
    if len(sys.argv) > 2: open(sys.argv[2], "a").write(s + "\n")
N, S = {"type": "number"}, {"type": "string"}
def spec(n, d, p, r=()): return {"name": n, "description": d, "inputSchema": {"type": "object", "properties": p, "required": list(r)}}
TOOLS = [spec("tabs_context", "List the tabs Claude may use.", {}), spec("tabs_create", "Open an empty tab.", {}),
  spec("navigate", "Go to an address.", {"tabId": N, "url": S}, ("tabId", "url")), spec("get_page_text", "Read a page's text.", {"tabId": N, "max_chars": N}, ("tabId",))]
def folder(*a): return subprocess.run(["build/sidebar-test", "folder", *a], cwd=sys.argv[4], capture_output=True, text=True)
if len(sys.argv) > 4: TOOLS.append(json.loads(folder(sys.argv[3]).stdout))  # the real tool on a folder of the test's own
def run(i, name, a):
    log(f"call {name}"); t = a.get("tabId"); bad = False
    if name == "tabs_context": r = "\n".join(f"{k}: {v[0] or 'empty tab'}" for k, v in tabs.items()) or "Claude has no tabs. Use tabs_create."
    elif name == "tabs_create": tabs[len(tabs) + 5] = ("", ""); r = f"Opened tab {len(tabs) + 4}."
    elif name == "attached_folder": f = folder(sys.argv[3], json.dumps(a)); r, bad = f.stdout, f.returncode != 0
    elif t not in tabs: r, bad = f"Tab {t} isn't one Claude can use.", True
    elif name == "navigate":
        if not a["url"].startswith(allowed): r, bad = "The user has blocked this site.", True
        else:
            if "wait-forever" in a["url"]:
                for _ in range(300):
                    if i in cancelled: log("cancelled"); return
                    time.sleep(.1)
            tabs[t] = (a["url"], urllib.request.urlopen(a["url"]).read().decode()); r = f"Tab {t} is now at {a['url']}"
    else: r = html.unescape(re.sub(r"<[^>]+>", " ", re.sub(r"<(script|title).*?</\1>", "", tabs[t][1], flags=re.S)))[:int(a.get("max_chars", 50000))]
    out({"id": i, "result": {"content": [{"type": "text", "text": r}], "isError": bad}})
for line in sys.stdin:
    m = json.loads(line); i, me = m.get("id"), m.get("method")
    if me == "initialize": out({"id": i, "result": {"protocolVersion": m["params"]["protocolVersion"], "capabilities": {"tools": {}}, "serverInfo": {"name": "standin", "version": "1"}}})
    elif me == "tools/list": out({"id": i, "result": {"tools": TOOLS}})
    elif me == "tools/call": threading.Thread(target=run, args=(i, m["params"]["name"], m["params"].get("arguments", {})), daemon=True).start()
    elif me == "notifications/cancelled": cancelled.add(m["params"]["requestId"])
    elif i is not None: out({"id": i, "error": {"code": -32601, "message": "Unknown method."}})
