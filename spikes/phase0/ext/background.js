// Feasibility test only. Tab counts are reported, never titles or URLs.
const startedAt = Date.now();
// One copy of this script runs per Safari profile, and all of them get every command.
const instance = browser.storage.local.get("instance").then(async (r) => {
  if (r.instance) return r.instance;
  const v = crypto.randomUUID().slice(0, 6); await browser.storage.local.set({ instance: v }); return v;
});
const seen = new Set();
const send = async (m) => browser.runtime.sendNativeMessage("app", { startedAt, at: Date.now(), instance: await instance, ...m });
let port;
function connect() {
  port = browser.runtime.connectNative("app");
  port.onMessage.addListener(onCommand);
  port.onDisconnect.addListener(() => { port = undefined; });
}
async function onCommand(msg) {
  const { cmd, id, windowId, target } = msg.userInfo ?? msg;
  if (target && target !== await instance) return;
  if (seen.has(id)) return;
  seen.add(id);
  const reply = { id, cmd };
  try {
    if (cmd === "claudeWindow") {  // the title carries a one-time code so the helper can recognise this window
      const w = await browser.windows.create({ url: browser.runtime.getURL("claude.html") + "#" + id, focused: true });
      reply.windowId = w.id;
    } else if (cmd === "window") {
      const w = await browser.windows.create({ url: "https://example.com/", focused: false });
      reply.windowId = w.id;
    } else if (cmd === "newtab") {
      const t = await browser.tabs.create({ windowId, url: "https://example.com/?n=" + id, active: true });
      reply.tabWindow = t.windowId;
    } else if (cmd === "count") {
      const w = await browser.windows.getAll({ populate: true });
      reply.windows = w.map((x) => ({ id: x.id, tabs: x.tabs.length, focused: x.focused, active: x.tabs.findIndex((t) => t.active) }));
    } else if (cmd === "capture") {
      const u = await browser.tabs.captureVisibleTab(windowId, { format: "png" });
      reply.bytes = u.length; reply.image = u;
    } else if (cmd === "read") {
      const [t] = await browser.tabs.query({ windowId, active: true });
      const [r] = await browser.scripting.executeScript({ target: { tabId: t.id }, func: () => document.body.innerText });
      reply.text = r.result;
    } else if (cmd === "close") { await browser.windows.remove(windowId); }
    else if (cmd === "leftover") {  // the test window from an earlier run: exactly one tab, on example.com
      const w = (await browser.windows.getAll({ populate: true })).filter((x) => x.tabs.length === 1 && x.tabs[0].url === "https://example.com/");
      reply.found = w.length; if (w.length === 1) await browser.windows.remove(w[0].id);
    }
    reply.ok = true;
  } catch (e) { reply.ok = false; reply.error = String(e); }
  await send(reply);
}
// Clicking the toolbar button picks the profile Claude works in.
browser.action.onClicked.addListener(() => { if (!port) connect(); send({ event: "clicked" }); });
connect();
send({ event: "started" });
browser.runtime.onStartup.addListener(() => {});
browser.runtime.onInstalled.addListener(() => {});
