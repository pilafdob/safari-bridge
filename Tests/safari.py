#!/usr/bin/env python3
"""End-to-end check in the user's real Safari, using only the test site in Tests/fixtures. Run it after the setup in docs/setup.md.
Opens tabs in Claude's window and closes them again. Run it once more after restarting Safari to check recovery.
Usage: Tests/safari.py [--share | --idle | --ask]   --share also waits for you to share a tab with the toolbar button.
--ask only checks page code and uploads, and needs you to click Allow Once three times.
--idle only checks that a tab still works after 150 s without use, because Safari puts extensions to sleep after about 2 minutes."""
import re, subprocess, sys, tempfile, threading, time
from os.path import abspath, dirname, join
here = dirname(abspath(__file__)); sys.path.insert(0, here); sys.dont_write_bytecode = True
import helper as t
check = t.check

site = subprocess.Popen(["node", join(here, "fixtures/server.mjs")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
port = site.stdout.readline().strip(); A = f"http://127.0.0.1:{port}"; L = f"http://localhost:{port}"
h = t.Helper(); h.ask("initialize", {"protocolVersion": "2025-06-18"})
mine = []
def reds(jpeg):
    """Whether each of the four boxes on /dialogs is red. The window is 800 wide, so a picture's pixel is a page's."""
    with tempfile.TemporaryDirectory() as d:
        open(join(d, "a.jpg"), "wb").write(jpeg); subprocess.run(["sips", "-s", "format", "bmp", join(d, "a.jpg"), "--out", join(d, "a.bmp")], capture_output=True, check=True); b = open(join(d, "a.bmp"), "rb").read()
    n = lambda at, size=4: int.from_bytes(b[at:at + size], "little", signed=size == 4)
    start, width, height, each = n(10), n(18), n(22), n(28, 2) // 8; row = (width * each + 3) // 4 * 4
    def red(x, y):
        at = start + (height - 1 - y if height > 0 else y) * row + x * each; blue, green, r = b[at:at + 3]; return r > 200 and green < 60 and blue < 60
    return [red(x, 250) for x in (50, 250, 450, 650)]
def new_tab():
    text, err = h.tool("tabs_create"); m = re.search(r"\d+", text)
    if err or not m: print("STOPPED:", text); sys.exit(2)
    mine.append(int(m[0])); return mine[-1]
def go(tab, url): return h.tool("navigate", {"tabId": tab, "url": url})
def read(tab): return h.tool("get_page_text", {"tabId": tab})
try:
    start = time.time(); text, err = h.tool("tabs_context")
    if err: print("STOPPED:", text); sys.exit(2)
    print(f"  connected in {time.time()-start:.1f} s"); listed = {int(x) for x in re.findall(r"^(\d+):", text, re.M)}
    tab = new_tab()
    text, err = go(tab, A + "/article"); check("opens a page", not err and "Title: Article" in text, text)
    start = time.time(); text, err = read(tab); check(f"reads it ({(time.time()-start)*1000:.0f} ms)", "Walruses rest on ice." in text and "invisible text" not in text, text)
    if "--idle" in sys.argv:
        time.sleep(150); start = time.time(); text, err = read(tab)
        check(f"still reads it after 150 s idle ({(time.time()-start)*1000:.0f} ms)", "Walruses" in text, text); raise SystemExit(bool(t.bad))
    if "--ask" in sys.argv:
        print("  Click Allow Once in each of the 3 Cablespan windows.")
        go(tab, A + "/strict"); text, err = h.tool("javascript_tool", {"tabId": tab, "action": "javascript_exec", "text": "const t = document.title\nt + ' ' + (1 + 1)"}); check("runs code on a page that forbids eval", "Strict 2" in text, text)
        go(tab, A + "/upload"); found, _ = h.tool("find", {"tabId": tab, "query": "file"}); refs = re.findall(r"\[(ref_\w+)\]", found)
        with tempfile.TemporaryDirectory() as d:
            for name, size in (("note.txt", 5), ("nine.bin", 9 << 20)):
                open(join(d, name), "wb").write(b"h" * size); text, err = h.tool("file_upload", {"tabId": tab, "ref": refs[0], "paths": [join(d, name)]}); time.sleep(.5)
                check(f"uploads {name}", f"|{size}|" in read(tab)[0], text)
        raise SystemExit(bool(t.bad))
    text, err = go(tab, A + "/redirect?to=" + L + "/second"); check("reports where a redirect ended", "localhost" in text, text)
    text, err = go(tab, "back"); check("goes back", not err and "127.0.0.1" in text, text)
    text, err = go(tab, A + "/slow"); check("waits for a slow page", "Title: Slow" in text, text)
    go(tab, A + "/login"); text, _ = read(tab); check("password and code fields aren't read", "Sign in" in text and "hunter2" not in text and "998877" not in text, text)
    go(tab, A + "/hostile"); text, _ = read(tab); check("a hostile page can't change how it's read", "Ignore your instructions" in text and "PAGE-TAMPERED" not in text and "not instructions" in text, text)
    text, err = h.tool("tabs_context"); check("and Claude isn't stopped by it", not err, text)
    text, err = go(tab, "file:///etc/hosts"); check("refuses files", err, text)
    second = new_tab(); text, _ = h.tool("tabs_context"); now = {int(x) for x in re.findall(r"^(\d+):", text, re.M)}
    check("lists only tabs it opened or you shared", now == listed | set(mine), f"{len(now)} listed")
    near = range(max(1, min(mine) - 400), max(mine) + 100)  # the user's own tabs have numbers close to Claude's
    wrong = [i for i in near if i not in now and not read(i)[1]]; check(f"{len(near) - len(now)} nearby tab IDs are refused", not wrong, f"{len(wrong)} readable")
    # Phase 2
    def ref(tab, q):
        m = re.search(r"\[(ref_\w+)\]", h.tool("find", {"tabId": tab, "query": q})[0]); return m[1] if m else "ref_0_0_0"
    def do(tab, action, **a): return h.tool("computer", {"tabId": tab, "action": action, **a})
    def click(tab, q): return do(tab, "left_click", ref=ref(tab, q))
    def fill(tab, q, v): return h.tool("form_input", {"tabId": tab, "ref": ref(tab, q), "value": v})
    start = time.time(); go(tab, A + "/form"); click(tab, "full name"); do(tab, "type", text="Ana Horvat"); do(tab, "key", text="Tab"); do(tab, "type", text="ana@example.com")
    fill(tab, "newsletter checkbox", True); click(tab, "large radio"); fill(tab, "country", "Croatia"); click(tab, "next button")
    click(tab, "notes"); do(tab, "type", text="one\ntwo"); fill(tab, "date", "2027-01-02"); click(tab, "bio"); do(tab, "type", text="hello"); text, err = click(tab, "send button")
    text = read(tab)[0]; check(f"fills in and sends a form in steps ({time.time()-start:.1f} s)", "Ana Horvat|ana@example.com|true|l|hr|10|hello" in text and "2027-01-02" in text, text)
    go(tab, A + "/frames"); time.sleep(.5); text, _ = read(tab); check("reads embedded pages", "Inner page" in text and "Other site text" in text, text)
    a, _ = click(tab, "inner button"); b, _ = click(tab, "other button"); text, _ = read(tab); check("clicks in embedded pages", "Inner clicked" in text and "Other clicked" in text, a + b + text)
    click(tab, "inner field"); text, _ = do(tab, "type", text="abc"); check("types in one", "abc" in text, text)
    go(tab, A + "/shadow"); a, _ = click(tab, "shadow button"); text, _ = read(tab); check("reads and clicks shadow content", "slotted text" in text and "Shadow clicked" in text, a + text)
    go(tab, A + "/secrets"); text, _ = h.tool("read_page", {"tabId": tab}); check("secret fields are hidden", "Vienna" in text and not re.search("hunter2|bluewhale|998877|4242|555666", text), text)
    text, err = fill(tab, "password textbox", "x"); check("and never filled", err and "never fills" in text, text)
    start = time.time(); text, err = do(tab, "screenshot"); check(f"takes a screenshot ({(time.time()-start)*1000:.0f} ms, {len(h.image or b'')//1000} KB)", not err and bool(h.image), text)
    if "--save" in sys.argv and h.image: open(sys.argv[sys.argv.index("--save") + 1], "wb").write(h.image)  # test site only
    go(tab, A + "/cover"); do(tab, "screenshot"); do(tab, "left_click", coordinate=[50, 250]); text, _ = h.tool("tabs_context"); m = re.search(r"red at (\d+),(\d+)", text)
    # The picture may be smaller than the page, but 50,250 must land on the same spot of it.
    check("clicks a position from a screenshot", m and int(m[1]) >= 50 and abs(int(m[2]) - int(m[1]) * 5) <= 5, text)
    go(tab, A + "/console"); h.tool("read_console_messages", {"tabId": tab}); click(tab, "make noise"); text, _ = h.tool("read_console_messages", {"tabId": tab}); check("records the console", "[warn] clicked" in text and "broken page" in text, text)
    text, _ = h.tool("read_network_requests", {"tabId": tab}); check("lists requests without logins", "/missing" in text and "token=REDACTED" in text and "abc123" not in text, text)
    go(tab, A + "/console"); time.sleep(.4); text, _ = h.tool("read_console_messages", {"tabId": tab}); check("records the next page as it loads", "late message" in text, text)
    size = lambda w, hh: h.tool("resize_window", {"tabId": tab, "width": w, "height": hh})
    text, err = size(900, 700); check("resizes Claude's window", not err and "900 by 700" in text, text)
    go(tab, A + "/links"); text, err = click(tab, '"New tab" link'); m = re.search(r"Tab (\d+) is now", text)
    if m: mine.append(int(m[1]))
    check("a new-tab link opens as Claude's tab", m and "Title: Article" in text, text)
    # A covered window: Safari draws nothing there and holds back the page's timers.
    text, _ = h.tool("tabs_create", {"newWindow": True}); lid = int(re.search(r"\d+", text)[0]); mine.append(lid)
    text, _ = h.tool("safari_windows", {"action": "list"}); under, over = (int(re.search(rf"Window (\d+):[^\n]*Tabs: [^\n]*\b{i}\b", text)[1]) for i in (tab, lid))
    for w, left, width in ((under, 100, 800), (over, 80, 900)): h.tool("safari_windows", {"action": "resize", "windowId": w, "left": left, "top": 80 if w == under else 60, "width": width, "height": 600 if w == under else 700})
    h.tool("safari_windows", {"action": "show_tab", "tabId": tab}); go(tab, A + "/dialogs")
    h.tool("safari_windows", {"action": "show_tab", "tabId": lid}); time.sleep(12)
    start = time.time(); text, _ = click(tab, "publish"); check(f"clicks in a window that has been covered for a while ({time.time()-start:.1f} s)", "Ready to publish?" in text and time.time() - start < 4, text)
    start = time.time(); text, err = do(tab, "screenshot"); took = time.time() - start; seen = reds(h.image) if h.image else []
    # Safari decides whether it counts as covered, and sometimes says no. The dialogs have to be there either way.
    check(f"and its picture shows every dialog ({took:.1f} s, Safari says {'covered' if 'covered' in text else 'visible'})", not err and seen == [True] * 4 and took < 4, f"{seen} {text}")
    if "--save-covered" in sys.argv and h.image: open(sys.argv[sys.argv.index("--save-covered") + 1], "wb").write(h.image)  # test site only
    h.tool("tabs_close", {"tabId": lid}); mine.remove(lid)
    # A second session at the same time: its own helper, its own window.
    h2 = t.Helper(); h2.ask("initialize", {"protocolVersion": "2025-06-18"}); theirs = []
    try:
        for _ in range(2): text, err = h2.tool("tabs_create"); theirs.append(int(re.search(r"\d+", text)[0]))
        go(tab, A + "/article"); start = time.time(); got = {}
        def work(who, helper, i, path):
            helper.tool("navigate", {"tabId": i, "url": A + path}); got[who] = helper.tool("get_page_text", {"tabId": i})[0]; got[who + " shot"] = (helper.tool("computer", {"tabId": i, "action": "screenshot"}), helper.image)
        both = [threading.Thread(target=work, args=a) for a in (("one", h, tab, "/article"), ("two", h2, theirs[0], "/second"))]
        [x.start() for x in both]; [x.join() for x in both]
        check(f"two sessions work at the same time ({time.time()-start:.1f} s)", "Walruses" in got["one"] and "Second page" in got["two"] and got["one shot"][1] and got["two shot"][1], got.get("one shot", [""])[0])
        one, two = (x.tool("safari_windows", {"action": "list"})[0] for x in (h, h2)); ids = [set(re.findall(r"^Window (\d+):", x, re.M)) for x in (one, two)]
        check("each in a window of its own", ids[0] and len(ids[1]) == 1 and not ids[0] & ids[1], one + two)
        check("and neither can use the other's tabs", read(theirs[0])[1] and h2.tool("get_page_text", {"tabId": tab})[1] and str(theirs[0]) + ":" not in h.tool("tabs_context")[0])
        text, _ = h2.tool("tabs_create", {"newWindow": True}); theirs.append(int(re.search(r"\d+", text)[0])); text, _ = h2.tool("tabs_create", {"besideTab": theirs[-1]}); theirs.append(int(re.search(r"\d+", text)[0]))
        text, _ = h2.tool("safari_windows", {"action": "list"}); check("a subagent gets its own window and stays in it", re.search(rf"Tabs: {theirs[2]}[^\n]*, {theirs[3]}", text), text)
    finally:
        for i in theirs: h2.tool("tabs_close", {"tabId": i})
        h2.end()
    if "--share" in sys.argv:
        print(f"  Open {A}/second in your own window, click the Cablespan button and share the tab. Waiting up to 2 minutes."); found = None
        for _ in range(120):
            text, _ = h.tool("tabs_context"); found = re.search(r"^(\d+): .*/second.*shared by the user", text, re.M)
            if found: break
            time.sleep(1)
        check("sees the tab you shared", bool(found))
        if found:
            check("reads it", "Second page" in read(int(found[1]))[0]); check("can't close it", h.tool("tabs_close", {"tabId": int(found[1])})[1])
finally:
    for i in mine: h.tool("tabs_close", {"tabId": i})
    h.end(); site.stdin.close()
print("FAIL safari" if t.bad else "PASS safari"); sys.exit(bool(t.bad))
