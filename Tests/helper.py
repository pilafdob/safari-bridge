#!/usr/bin/env python3
"""Talks MCP to the real signed helper and the real app. Needs scripts/build.sh first. Doesn't change Safari.
Opens the app if it isn't running, and leaves an app that was already running alone."""
import base64, json, os, queue, subprocess, sys, threading, time
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = "/Applications/Cablespan.app"; HELPER = APP + "/Contents/Helpers/safari-bridge"; MAIN = APP + "/Contents/MacOS/SafariBridge"
bad = []
def check(name, ok, detail=""):
    print(f"  {'ok' if ok else 'FAILED'} {name}" + ("" if ok else f" -> {str(detail)[:300]}"), flush=True)
    if not ok: bad.append(name)
def app_pids(): return [int(l.split()[0]) for l in subprocess.run(["ps", "-axo", "pid=,args="], capture_output=True, text=True).stdout.splitlines() if l.split(None, 1)[1].startswith(MAIN)]

class Helper:
    def __init__(self):
        self.p = subprocess.Popen([HELPER], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
        self.lines = queue.Queue(); self.n = 0
        threading.Thread(target=lambda: [self.lines.put(l) for l in self.p.stdout], daemon=True).start()
    def raw(self, line): self.p.stdin.write(line + "\n")
    def get(self, wait=30): return json.loads(self.lines.get(timeout=wait))
    def ask(self, method, params=None, wait=30):
        self.n += 1; self.raw(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}))
        return self.get(wait)
    def tool(self, name, args=None):
        r = self.ask("tools/call", {"name": name, "arguments": args or {}})["result"]
        self.image = next((base64.b64decode(c["data"]) for c in r["content"] if c["type"] == "image"), None)
        return r["content"][0]["text"], r["isError"]
    def end(self): self.p.stdin.close(); return self.p.wait(5)

def main():
    before = app_pids(); h = Helper()
    r = h.ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}})
    check("initialize", r["result"]["protocolVersion"] == "2025-06-18" and "tools" in r["result"]["capabilities"], r)
    check("unknown protocol version gets ours", h.ask("initialize", {"protocolVersion": "1999-01-01"})["result"]["protocolVersion"] == "2025-11-25")
    h.raw('{"jsonrpc":"2.0","method":"notifications/initialized"}')
    tools = h.ask("tools/list")["result"]["tools"]
    check("lists the tools", [t["name"] for t in tools] == ["tabs_context", "tabs_create", "tabs_close", "navigate", "get_page_text", "read_page", "find", "form_input", "computer",
          "javascript_tool", "file_upload", "read_console_messages", "read_network_requests", "safari_windows", "resize_window"], tools)
    s = subprocess.run([HELPER, "--sidebar"], input='{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n', capture_output=True, text=True).stdout
    check("lists attached folders for the sidebar only", [t["name"] for t in json.loads(s)["result"]["tools"]] == [t["name"] for t in tools] + ["attached_folder"], s)
    text, err = h.tool("attached_folder", {"action": "list", "path": "/"}); check("and refuses it to others", err and "sidebar" in text, text)
    check("ping", h.ask("ping")["result"] == {})
    check("unknown method", h.ask("nope")["error"]["code"] == -32601)
    check("unknown tool", h.ask("tools/call", {"name": "nope"})["error"]["code"] == -32602)
    h.raw("{oops"); check("broken JSON doesn't end the helper", h.get()["error"]["code"] == -32700)
    h.raw('{"jsonrpc":"2.0","id":"text-id","method":"ping"}'); check("text IDs come back unchanged", h.get()["id"] == "text-id")
    check("listing tools doesn't open the app", app_pids() == before)

    t = time.time(); text, err = h.tool("tabs_context")
    check(f"a tool call reaches the app, opening it if needed ({time.time()-t:.1f} s)", len(app_pids()) == 1 and "signature" not in text and "isn't running" not in text, text)
    print("    answer:", text.splitlines()[0][:110])
    if "--expect-disconnected" in sys.argv: check("explains that Safari isn't connected", err and "turn on" in text, text)
    text, err = h.tool("get_page_text", {"tabId": 1}); check("a tab that isn't Claude's is refused", err, text)
    pid = app_pids()[0]
    ports = subprocess.run(["lsof", "-nP", "-a", "-p", f"{pid},{h.p.pid}", "-i"], capture_output=True, text=True).stdout
    check("no network connection or port", ports == "", ports)
    if not before:
        os.kill(pid, 15)
        for _ in range(50):
            if not app_pids(): break
            time.sleep(.1)
        text, err = h.tool("tabs_context"); check("recovers after the app restarts", app_pids() not in ([], [pid]) and "lost" not in text, text)
    check("stops when Claude hangs up", h.end() == 0)
    if not before:
        for p in app_pids(): os.kill(p, 15)
    print("FAIL helper" if bad else "PASS helper"); sys.exit(bool(bad))
if __name__ == "__main__": main()
