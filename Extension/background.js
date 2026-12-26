"use strict";
// Runs once per Safari profile. Carries out commands from the Mac app, only in tabs Claude may use.

const handled = new Set();
let port;

// Session storage lives in memory only and is wiped when the extension reloads or Safari quits. That matters: Safari
// renumbers tabs then, so an ID kept longer could point at a private tab. It does outlast this script, which Safari
// stops when idle. `run` is kept with it, so the app knows whether these tab IDs still mean the same tabs.
let run;
// The windows opened for Claude. Each session has its own, so several can work at once.
const claudeWindows = new Set();
// The tab the user last clicked the toolbar button on. The only one the settings page can share.
let clicked;
const allowed = new Set();
// Claude's tabs that haven't been anywhere yet.
const blank = new Set();
const ready = (async () => {
  const s = await browser.storage.session.get(["run", "allowed", "blank", "claudeWindows", "clicked"]);
  run = s.run ?? crypto.randomUUID();
  clicked = s.clicked;
  for (const id of s.claudeWindows ?? []) claudeWindows.add(id);
  if (s.run) {
    const open = new Set((await browser.tabs.query({})).map((t) => t.id));
    for (const id of s.allowed ?? []) if (open.has(id)) allowed.add(id);
    for (const id of s.blank ?? []) if (open.has(id)) blank.add(id);
  }
  await save();
})();
function save() { return browser.storage.session.set({ run, allowed: [...allowed], blank: [...blank], claudeWindows: [...claudeWindows], clicked: clicked ?? null }); }

const profile = browser.storage.local.get("profile").then(async (saved) => {
  if (saved.profile) return saved.profile;
  const id = crypto.randomUUID();
  await browser.storage.local.set({ profile: id });
  return id;
});

async function tell(message) {
  await ready;
  const answer = await browser.runtime.sendNativeMessage("app", { ...message, profile: await profile, run });
  if (answer?.reconnect && message.type !== "hello") { await hello(); return tell(message); }
  if (answer?.isClaudeProfile !== undefined) stayAwake(answer.isClaudeProfile);
  return answer ?? {};
}

const everySite = { origins: ["http://*/*", "https://*/*"] };
const hello = async () => tell({ type: "hello", everySite: await browser.permissions.contains(everySite) });

/// Safari puts the extension to sleep after a while, and the app can't wake it: messages sent then are lost.
/// So in Claude's profile only, a timer wakes it every 30 seconds to say it's here.
/// It's set once and then left alone. Setting it again after every message could lose it if Safari stopped the script right then.
let awake;
async function stayAwake(on) {
  if (awake === on) return;
  awake = on;
  if (!on) await browser.alarms.clear("awake");
  else if (!await browser.alarms.get("awake")) await browser.alarms.create("awake", { periodInMinutes: 0.5 });
}
browser.alarms.onAlarm.addListener(() => { connect(); hello(); });
browser.permissions.onAdded?.addListener(hello);
browser.permissions.onRemoved?.addListener(hello);

function connect() {
  if (port) return;
  port = browser.runtime.connectNative("app");
  port.onMessage.addListener((m) => onCommand(m.userInfo ?? m));
  port.onDisconnect.addListener(() => { port = undefined; });
}

async function onCommand(m) {
  await ready;
  if (m.command === "hello") return hello();
  if (m.profile !== await profile || m.run !== run) return;
  // Safari can deliver a command late or twice. Each runs once, and never after it has expired.
  if (handled.has(m.id) || Date.now() > m.expires) return;
  handled.add(m.id);
  if (handled.size > 500) handled.delete(handled.values().next().value);
  let reply;
  try {
    if (!Object.hasOwn(commands, m.command)) throw new Error("Unknown command.");
    const { tabId } = m.args;
    if (tabId !== undefined && !allowed.has(tabId)) throw new Error("Claude can't use this tab.");
    if (tabId !== undefined) working.set(tabId, m.who === "Codex" ? "Codex" : "Claude");
    reply = { result: (await commands[m.command](m.args)) ?? {} };
    await save();
  } catch (e) { reply = { error: e?.message ?? String(e) }; }
  await tell({ type: "reply", id: m.id, ...reply });
}

const commands = {
  // Claude's tabs start empty, never on an extension page: Safari replaces a tab, ID included, when it goes from one
  // to a website.
  /// `reuse` is for the sidebar: an empty tab the user has open, or else a new tab in the window they're using.
  /// `beside` lists tabs of the session asking. The first one still in a window of Claude's says where the new tab goes.
  async open({ reuse, beside = [] }) {
    let tab = reuse ? await besideTheUser() : undefined;
    for (const id of tab ? [] : beside) {
      const { windowId } = await browser.tabs.get(id).catch(() => ({}));
      if (claudeWindows.has(windowId)) tab = await browser.tabs.create({ windowId, url: "about:blank", active: true }).catch(() => undefined);
      if (tab) break;
    }
    if (!tab) {
      const w = await browser.windows.create({ url: "about:blank" });
      claudeWindows.add(w.id);
      tab = w.tabs?.[0] ?? (await browser.tabs.query({ windowId: w.id }))[0];
    }
    allowed.add(tab.id); blank.add(tab.id);
    return { tabId: tab.id };
  },
  async close({ tabId }) {
    allowed.delete(tabId); await browser.tabs.remove(tabId);
  },
  async info({ tabId }) {
    const tab = await browser.tabs.get(tabId);
    if (blank.has(tabId) && !/^https?:/i.test(tab.url ?? "")) return { url: "" };
    if (!tab.url) return { hidden: true };
    return /^https?:/i.test(tab.url ?? "") ? { url: tab.url, title: tab.title } : { url: "" };
  },
  async navigate({ tabId, url, origin }) {
    blank.delete(tabId); focused.delete(tabId);
    // A page loads without waiting for us, so the recorder is offered at every sign of progress until the load is over.
    // Safari runs timers here only about 8 times a second, so a timer alone would miss quick pages.
    const record = () => { recorder(tabId, origin, false).catch(() => {}); }, progress = (id) => { if (id === tabId) record(); };
    let timer;
    if (recorded.has(tabId)) { browser.tabs.onUpdated.addListener(progress); timer = setInterval(record, 100); }
    try { await loading(tabId, () => browser.tabs.update(tabId, { url })); } finally { clearInterval(timer); browser.tabs.onUpdated.removeListener(progress); }
  },
  async history({ tabId, direction }) { await loading(tabId, () => direction === "back" ? browser.tabs.goBack(tabId) : browser.tabs.goForward(tabId)); },
  async leave({ tabId }) { blank.add(tabId); await loading(tabId, () => browser.tabs.update(tabId, { url: "about:blank" })); },
  /// Every page shown in the tab, embedded ones included. The app decides which of them Claude may use.
  async frames({ tabId }) {
    const all = await browser.scripting.executeScript({ target: { tabId, allFrames: true }, func: () => ({ origin: /^https?:$/.test(location.protocol) ? location.origin : self.origin }) });
    if (!all?.length) throw new Error("Safari doesn't allow the extension on this page. The user can allow it in Safari's extension settings.");
    return { frames: all.filter((f) => f.result).map((f) => ({ id: f.frameId, ...f.result })) };
  },
  /// `frames` lists the pages the app allowed: frame number -> the origin it was allowed for.
  async page({ tabId, frames, action, args }) {
    const ids = Object.keys(frames).map(Number).sort((a, b) => a - b);
    if (["text", "tree", "find", "network", "has"].includes(action) && !args.ref) {
      if (action === "has") await keepDrawing(tabId, frames, ids, 300);
      const pages = await Promise.all(ids.map(async (id) => {
        try { return { frame: id, ...(await inPage(tabId, frames, id, action, args)) }; } catch (e) { if (id === 0) throw e; return undefined; }
      }));
      return { pages: pages.filter(Boolean) };
    }
    if (args.ref) {
      const frame = Number(args.ref.split("_")[1]);  // ref_<frame>_<document>_<element>
      if (action === "tree") return { pages: [{ frame, ...(await inPage(tabId, frames, frame, action, args)) }] };
      return act(tabId, frames, frame, action, args);
    }
    return act(tabId, frames, 0, action, args);
  },
  /// Runs Claude's code as the page itself. The app has asked the user, for this origin only.
  async script({ tabId, origin, code }) {
    // The browser turns a function into text and runs that text, so the code needs no eval, which many sites forbid.
    const func = () => {};
    func.toString = () => `async (origin) => {
      if (location.origin !== origin) return { moved: true };
      try {
        const value = await (async () => {\n${code}\n})();
        let text; try { text = typeof value === "string" ? value : JSON.stringify(value); } catch {}
        return { text: (text ?? String(value)).slice(0, 50001) };
      } catch (e) { return { threw: String(e?.stack && e?.message ? e.name + ": " + e.message : e).slice(0, 2000) }; }
    }`;
    const r = (await browser.scripting.executeScript({ target: { tabId, frameIds: [0] }, world: "MAIN", func, args: [origin] }))[0]?.result;
    if (r?.moved) throw new Error("The page moved to another site. Use tabs_context to see where it is now.");
    await settled(tabId);
    return r ?? { threw: "The page gave no answer. It may have moved on while the code ran." };
  },
  async console({ tabId, origin, clear }) {
    recorded.add(tabId);
    const r = await recorder(tabId, origin, clear);
    if (!r) throw new Error("Safari doesn't allow the extension on this page. The user can allow it in Safari's extension settings.");
    if (r.moved) throw new Error("The page moved to another site. Use tabs_context to see where it is now.");
    return r;
  },
  // Comes from the user's click in the sidebar.
  async settings() {
    const [tab] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
    if (!tab) throw new Error("Safari has no window open.");
    await openSettings(tab);
  },
  // Three for the sidebar only. The app decides who may ask, and leaves out what the user has blocked.
  /// Which tabs are open. Runs nothing in them.
  async tabs() {
    const front = (await browser.tabs.query({ active: true, lastFocusedWindow: true }))[0]?.id;
    const all = (await browser.tabs.query({})).filter((t) => !t.incognito);
    return {
      tabs: all.filter(isPage).map((t) => ({ id: t.id, url: t.url, origin: new URL(t.url).origin, title: t.title, front: t.id === front })),
      empty: all.filter(isEmpty).length,
    };
  },
  async take({ id, origin }) {
    const tab = await browser.tabs.get(id).catch(() => undefined);
    if (!tab || tab.incognito || !isPage(tab) || new URL(tab.url).origin !== origin) throw new Error("That tab has moved to another page or is closed. Use tabs_context to see where it is now.");
    allowed.add(id);
  },
  async drop({ id }) { allowed.delete(id); },
  /// The sidebar knows its window only by position, so this finds the one that is there.
  async room({ left, width, height, newWidth }) {
    const near = (a, b) => Math.abs(a - b) < 3;
    const w = (await browser.windows.getAll()).filter((w) => near(w.left, left) && near(w.width, width) && near(w.height, height));
    const found = w.find((x) => x.focused) ?? w[0];
    if (!found) throw new Error("That window has moved.");
    if (found.state === "fullscreen") return;  // a new size would end full screen
    await browser.windows.update(found.id, { width: Math.round(newWidth) });
  },
  /// Where Safari's windows are and which tabs they hold. The app decides which of them Claude hears about.
  async windows() {
    const all = await browser.windows.getAll({ populate: true });
    return { windows: all.filter((w) => !w.incognito && w.type === "normal").map((w) => ({
      id: w.id, left: w.left, top: w.top, width: w.width, height: w.height, state: w.state, focused: w.focused, tabs: w.tabs.map((t) => t.id), active: w.tabs.find((t) => t.active)?.id,
    })) };
  },
  async window({ do: what, tabIds = [], windowId, index, ...box }) {
    if (tabIds.some((id) => !allowed.has(id))) throw new Error("Claude can't use this tab.");
    if (windowId !== undefined && (await browser.windows.get(windowId)).incognito) throw new Error("Private windows can't be used.");
    const [first] = tabIds;
    switch (what) {
      case "apart": return apart(tabIds);
      case "alone": {
        const { windowId } = await browser.tabs.get(first);
        return (await browser.tabs.query({ windowId })).length === 1 ? { windowId } : apart([first]);
      }
      case "move": return { windowId, renamed: await moveTabs(tabIds, windowId, index) };
      case "place":
        if ((await browser.windows.get(windowId)).state !== "normal") { await browser.windows.update(windowId, { state: "normal" }); await sleep(700); }
        await browser.windows.update(windowId, box); return;
      case "minimize": await browser.windows.update(windowId, { state: "minimized" }); return;
      case "restore": await browser.windows.update(windowId, { state: "normal" }); await browser.windows.update(windowId, { focused: true }); return;
      case "close": {
        // Asked again here, because the user may have opened a tab in it meanwhile.
        const inside = await browser.tabs.query({ windowId });
        if (inside.some((t) => !tabIds.includes(t.id))) throw new Error("There's another tab in that window now.");
        await browser.windows.remove(windowId); return;
      }
      case "show_tab": { const t = await browser.tabs.update(first, { active: true }); await browser.windows.update((t ?? await browser.tabs.get(first)).windowId, { focused: true }); return; }
      case "reload": await loading(first, () => browser.tabs.reload(first)); return;
      case "duplicate": { const t = await browser.tabs.duplicate(first); if (t) allowed.add(t.id); return { tabId: t?.id }; }
      case "reader": await browser.tabs.toggleReaderMode(first); return;
      default: throw new Error("Unknown command.");
    }
  },
  async resize({ tabId, width, height }) {
    const { windowId } = await browser.tabs.get(tabId);
    if (!claudeWindows.has(windowId)) throw new Error("That tab isn't in Claude's window.");
    const w = await browser.windows.update(windowId, { width, height });
    return { width: w?.width, height: w?.height };
  },
  async shot({ tabId, frames, mayActivate }) {
    const tab = await browser.tabs.get(tabId);
    if (!tab.active) {
      if (!mayActivate) throw new Error("The shared tab isn't in front. Ask the user to switch to it.");
      await browser.tabs.update(tabId, { active: true }); await sleep(200);
    }
    const inFront = async () => (await browser.tabs.query({ windowId: tab.windowId, active: true }))[0]?.id === tabId;
    const ids = Object.keys(frames).map(Number), each = (action) => Promise.all(ids.map((id) => inPage(tabId, frames, id, action, { frames: ids })));
    // Safari can only capture the tab in front. If the user switches tabs meanwhile, the picture could show a private one.
    let switched = false;
    const watch = (a) => { if (a.windowId === tab.windowId) switched = true; };
    browser.tabs.onActivated.addListener(watch);
    try {
      await keepDrawing(tabId, frames, ids, 700);
      const [size] = await each("cover");
      if (!await inFront()) throw new Error("The user switched tabs. Try again.");
      const image = await browser.tabs.captureVisibleTab(tab.windowId, { format: "jpeg", quality: 85 });
      // This also fails if a page moved to another site since it was covered.
      if ((await each("uncover")).some((r) => r.late)) throw new Error("The page changed while it was being captured. Try again.");
      if (switched || !await inFront()) throw new Error("The user switched tabs. Try again.");
      return { image, width: size.width, height: size.height, hidden: size.hidden };
    } catch (e) { await each("uncover").catch(() => {}); throw e; } finally { browser.tabs.onActivated.removeListener(watch); }
  },
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
// Where Claude last clicked, so typing goes to the same embedded page.
const focused = new Map();
// Who is working in each tab, for the sign on the page.
const working = new Map();
const isPage = (t) => /^https?:/i.test(t.url ?? "");
// The address Safari gives its start page. A tab without any address may be a page Safari hides from us, so it doesn't count.
const isEmpty = (t) => t.url === "favorites://" && !allowed.has(t.id);
/// A tab for Claude where the user is: an empty one if there is one, the one in front first, or else a new one in the same window.
async function besideTheUser() {
  const [front] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
  const all = (await browser.tabs.query({})).filter((t) => !t.incognito), near = all.filter((t) => t.windowId === front?.windowId);
  const empty = [...near.filter((t) => t.active), ...near, ...all].find(isEmpty);
  if (empty) return browser.tabs.update(empty.id, { active: true });
  if (near.length) return browser.tabs.create({ windowId: front.windowId, index: front.index + 1, url: "about:blank", active: true });
}
/// Moves tabs to another window and checks that they arrived. Returns the tabs whose ID Safari changed: old -> new.
async function moveTabs(ids, windowId, index) {
  const renamed = {};
  for (const [i, id] of ids.entries()) {
    const before = new Set((await browser.tabs.query({ windowId })).map((t) => t.id)), tab = await browser.tabs.get(id);
    allowed.add(id);
    const moved = [await browser.tabs.move(id, { windowId, index: index < 0 ? -1 : index + i })].flat()[0];
    const now = await browser.tabs.query({ windowId });
    if (now.some((t) => t.id === id)) continue;
    const arrived = now.find((t) => t.id === moved?.id && !before.has(t.id)) ?? now.find((t) => !before.has(t.id) && t.url === tab.url);
    if (!arrived) throw new Error("Safari didn't move the tab.");
    allowed.delete(id); allowed.add(arrived.id); renamed[id] = arrived.id;
  }
  return renamed;
}
/// Gives tabs a new window of their own.
async function apart(ids) {
  const w = await browser.windows.create({ url: "about:blank" }), empty = (await browser.tabs.query({ windowId: w.id })).map((t) => t.id);
  try { return { windowId: w.id, renamed: await moveTabs(ids, w.id, -1) }; }
  finally {
    // Only the empty tab the window came with. If no tab arrived, that closes the window as well.
    for (const id of empty) await browser.tabs.remove(id).catch(() => {});
  }
}
// Tabs whose console Claude has asked for.
const recorded = new Set();

/// Keeps a page's console messages from now on and returns those kept so far. It has to live in the page's own world,
/// so a page could notice it or put in false messages. They are page content like any other.
async function recorder(tabId, origin, clear) {
  return (await browser.scripting.executeScript({ target: { tabId, frameIds: [0] }, world: "MAIN", args: [origin, clear], func: (origin, clear) => {
    if (location.origin !== origin) return { moved: true };
    const key = Symbol.for("safari-bridge-console"), started = !Object.hasOwn(window, key);
    if (started) {
      const messages = [], show = (v) => {
        if (typeof v === "string") return v;
        try { if (v instanceof Error) return `${v.name}: ${v.message}`; return JSON.stringify(v) ?? String(v); } catch { return String(v); }
      };
      const add = (level, values) => { try { messages.push({ level, text: values.map(show).join(" ").slice(0, 1000) }); if (messages.length > 1000) messages.shift(); } catch {} };
      for (const level of ["log", "info", "warn", "error", "debug"]) {
        const old = console[level];
        console[level] = function (...values) { add(level, values); return old.apply(this, values); };
      }
      addEventListener("error", (e) => { if (e.message) add("error", [`${e.message} (${String(e.filename).split(/[?#]/)[0]}:${e.lineno})`]); });
      addEventListener("unhandledrejection", (e) => add("error", ["Unhandled rejection:", e.reason]));
      Object.defineProperty(window, key, { value: messages });
    }
    return { started, messages: clear ? window[key].splice(0) : window[key].slice() };
  } }))[0]?.result;
}
/// Waits for a page load that something Claude did may have caused.
async function settled(tabId) {
  await sleep(150);
  for (let i = 0; i < 100 && (await browser.tabs.get(tabId)).status === "loading"; i++) await sleep(100);
}

/// Runs one action in one page, if the app allowed that page and it hasn't changed site since.
async function inPage(tabId, frames, frameId, action, args) {
  const origin = Object.hasOwn(frames, frameId) ? frames[frameId] : undefined;
  if (origin === undefined) throw new Error("That part of the page belongs to a site Claude can't use.");
  const target = { tabId, frameIds: [frameId] };
  const run = async () => (await browser.scripting.executeScript({ target, func: callPage, args: [origin, action, { ...args, who: working.get(tabId) ?? "Claude" }, frameId] }))[0]?.result;
  let r = await run();
  if (r?.load) { await browser.scripting.executeScript({ target, files: ["page.js"] }); r = await run(); }
  if (!r || r.load) throw new Error("Safari doesn't allow the extension on this page. The user can allow it in Safari's extension settings.");
  if (r.moved) throw new Error("The page moved to another site. Use tabs_context to see where it is now.");
  if (r.error !== undefined) throw new Error(r.error);
  return r;
}
/// Runs inside the page, in the extension's own script world. Must not use anything from outside this function.
async function callPage(origin, action, args, frame) {
  if ((/^https?:$/.test(location.protocol) ? location.origin : self.origin) !== origin) return { moved: true };
  if (!Object.hasOwn(globalThis, "bridgePage")) return { load: true };
  try { return await globalThis.bridgePage(action, args, frame); } catch (e) { return { error: String(e?.message ?? e) }; }
}

/// Does something in a page, following it into embedded pages, then waits for any page load it caused.
async function act(tabId, frames, frameId, action, args) {
  if (["type", "key"].includes(action) && Object.hasOwn(frames, focused.get(tabId) ?? 0)) frameId = focused.get(tabId) ?? 0;
  let r;
  for (let i = 0; ; i++) {
    await keepDrawing(tabId, frames, [frameId], 0);
    r = await inPage(tabId, frames, frameId, action, args);
    if (!r.into) break;
    if (i > 8 || !(r.into.frame > 0)) throw new Error("Claude can't reach into that embedded page by position. Use find or read_page and a ref.");
    frameId = r.into.frame;
    args = { ...args, ref: undefined, x: r.into.x, y: r.into.y };
  }
  if (action.endsWith("click") || action === "form") focused.set(tabId, frameId);
  if (["click", "key", "type", "form", "drag", "scroll", "files"].includes(action)) await settled(tabId);
  // A page that has moved on, or closed, has nothing to report here. The app looks at where the tab is now.
  if (action !== "hover") await keepDrawing(tabId, frames, [frameId], 500);
  if (["click", "key", "form"].includes(action)) r = { ...r, ...(await inPage(tabId, frames, frameId, "after", {}).catch(() => {})) };
  return r;
}
/// Safari draws nothing while its window is covered, and pages wait for the next drawing before they show a dialog. So
/// after Claude's actions, before a screenshot and while waiting, a covered page's waiting drawing functions are called from
/// here, until none is left or `ms` is over. A timer in the page won't do: Safari holds those back, soon for many seconds.
/// This has to live in the page's own world. It changes nothing in a page that is on screen.
async function keepDrawing(tabId, frames, ids, ms) {
  const step = (id) => browser.scripting.executeScript({ target: { tabId, frameIds: [id] }, world: "MAIN", args: [frames[id] ?? null], func: (origin) => {
    if (!document.hidden || (/^https?:$/.test(location.protocol) ? location.origin : self.origin) !== origin) return false;
    const key = Symbol.for("safari-bridge-drawing");
    if (!Object.hasOwn(window, key)) {
      const waiting = new Map(), request = window.requestAnimationFrame.bind(window), cancel = window.cancelAnimationFrame.bind(window);
      Object.defineProperty(window, key, { value: waiting });
      window.requestAnimationFrame = (call) => {
        const id = request((now) => { waiting.delete(id); call(now); });
        if (document.hidden) waiting.set(id, () => { cancel(id); call(performance.now()); });
        return id;
      };
      window.cancelAnimationFrame = (id) => { waiting.delete(id); cancel(id); };
      return true;
    }
    const now = [...window[key]]; window[key].clear();
    for (const [, call] of now) try { call(); } catch (e) { reportError(e); }
    return now.length > 0;
  } }).then((r) => r[0]?.result === true, () => false);
  for (const end = Date.now() + ms; (await Promise.all(ids.map(step))).includes(true) && Date.now() < end;) await sleep(50);
}

/// Starts a page load and waits for it to finish, up to 25 seconds. A slow page is not an error.
function loading(tabId, start) {
  return new Promise((resolve, reject) => {
    let began = false;
    const done = (error) => {
      clearTimeout(limit); clearTimeout(quiet);
      browser.tabs.onUpdated.removeListener(update);
      error ? reject(error) : resolve();
    };
    const update = (id, change) => {
      if (id !== tabId) return;
      if (change.status === "loading") began = true;
      if (change.status === "complete" && began) done();
    };
    const limit = setTimeout(done, 25000);
    let quiet;
    browser.tabs.onUpdated.addListener(update);
    // Moving within the same page never reports "loading", so don't wait for it.
    Promise.resolve(start()).then(() => { quiet = setTimeout(() => { if (!began) done(); }, 1500); }, done);
  });
}

browser.tabs.onRemoved.addListener(async (tabId) => {
  await ready;
  blank.delete(tabId); focused.delete(tabId); recorded.delete(tabId); working.delete(tabId);
  if (allowed.delete(tabId)) { await save(); tell({ type: "closed", tabId }); }
});
browser.windows.onRemoved.addListener(async (id) => { await ready; if (claudeWindows.delete(id)) await save(); });

const settingsPage = browser.runtime.getURL("settings.html");
const isSettings = (t) => t.url?.split(/[?#]/)[0] === settingsPage;
async function openSettings(tab) {
  // The one tab settings can share is the one the user came from.
  if (!isSettings(tab)) { clicked = tab.id; await save(); }
  const open = (await browser.tabs.query({ windowId: tab.windowId })).find(isSettings);
  if (open) { await browser.tabs.update(open.id, { active: true }); browser.runtime.sendMessage({ type: "refresh" }).catch(() => {}); }
  else await browser.tabs.create({ url: settingsPage, windowId: tab.windowId, index: tab.index + 1 });
}
/// Opens or closes the sidebar. Until Claude uses this profile, and when the app isn't running, settings say what to do.
browser.action.onClicked.addListener(async (tab) => {
  await ready;
  const fullScreen = (await browser.windows.get(tab.windowId).catch(() => undefined))?.state === "fullscreen";
  const answer = await tell({ type: "sidebar", fullScreen }).catch(() => ({}));
  if (!answer.isClaudeProfile) await openSettings(tab);
});

browser.runtime.onMessage.addListener((m, sender) => {
  // Only our own settings page may change access. Websites have no way in, and this check keeps it so.
  if (sender.id === browser.runtime.id && sender.url?.split(/[?#]/)[0] === settingsPage) return fromSettings(m);
});

async function fromSettings({ type, url, rule, on, who }) {
  await ready;
  const tab = clicked == null ? undefined : await browser.tabs.get(clicked).catch(() => undefined);
  if (!["show", "useProfile", "share", "unshare", "rule", "stop", "resume", "askNewSites", "clearLog", "forgetScripts", "forgetUploads", "autoUpdate", "checkUpdate", "installUpdate", "assistant", "installSkill", "removeSkill"].includes(type)) return {};
  if (["share", "unshare"].includes(type)) {
    if (!tab) throw new Error("That tab is closed.");
    if (type === "share" && tab.incognito) throw new Error("Private tabs can't be shared.");
    if (type === "unshare") { allowed.delete(tab.id); await save(); }
    const answer = await tell({ type, tabId: tab.id });
    if (type === "share" && answer.tab === "shared") { allowed.add(tab.id); await save(); }
  } else if (type !== "show") await tell({ type, url, rule, on, who });
  const state = await tell({ type: "state", tabId: tab?.id, url: tab?.url });
  return state.ok ? { ...state, ...(await tell({ type: "config" })) } : {};
}

connect();
hello();
