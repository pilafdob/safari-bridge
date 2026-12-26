"use strict";
const product = browser.runtime.getManifest().name;
for (const el of document.querySelectorAll(".name")) el.textContent = product;
document.title = `${product} settings`;
const $ = (id) => document.getElementById(id);
const problem = (text) => { $("problem").textContent = text ?? ""; $("problem").hidden = !text; };

const everySite = { origins: ["http://*/*", "https://*/*"] };

async function act(type, more = {}) {
  let s;
  try { s = await browser.runtime.sendMessage({ type, ...more }); } catch (e) { s = { error: e.message }; }
  $("main").hidden = !s?.ok;
  if (!s?.ok) return problem(s?.error ?? `${product} isn't running. Open the app, then reload this page.`);
  problem();
  const show = (id, on) => { $(id).hidden = !on; }, mine = s.isClaudeProfile;
  const works = mine && !s.stopped, who = { claude: "Claude", codex: "Codex" }[s.assistant];
  for (const el of document.querySelectorAll(".who")) el.textContent = who;
  for (const el of document.querySelectorAll("[name=assistant]")) el.checked = el.value === s.assistant;
  $("now").classList.toggle("up", !works);
  $("headline").textContent = !mine ? `${who} isn't using this Safari profile` : s.stopped ? `${who} is stopped` : `${who} can work in this profile`;
  $("status").textContent = !mine ? "It uses the logins of the one profile you choose."
    : s.stopped ? "Every request is refused until you let it continue."
    : s.tab === "shared" ? "It can use its own tabs, the tab you shared, and in the sidebar the tabs you have open."
    : "It can use its own tabs, tabs you've shared, and in the sidebar the tabs you have open.";
  if (who !== "Claude") $("status").textContent += " Claude in your other apps follows the same rules.";
  show("access", !await browser.permissions.contains(everySite));
  show("useProfile", !mine); show("stop", !s.stopped); show("resume", s.stopped);
  show("tab", mine && s.site && (s.tab === "private" || s.tab === "shared")); $("host").textContent = s.site ?? "";
  show("share", s.tab === "private"); show("unshare", s.tab === "shared");
  $("askNewSites").checked = s.askNewSites;
  const sites = Object.keys(s.rules).sort();
  $("rules").replaceChildren(...sites.map((site) => row([site, ruleMenu(site, s.rules[site]), button("Remove", () => act("rule", { url: `https://${site}/` }), `Remove the rule for ${site}`)])));
  $("noRules").hidden = sites.length > 0;
  for (const [section, list, forget, what] of [["scripts", "scriptSites", "forgetScripts", "code"], ["uploads", "uploadSites", "forgetUploads", "uploads"]]) {
    show(section, s[list].length);
    $(list).replaceChildren(...s[list].map((site) => row([site, button("Ask again", () => act(forget, { url: `https://${site}/` }), `Ask again about ${what} on ${site}`)])));
  }
  $("skills").replaceChildren(...[["claude", "Claude Code"], ["codex", "ChatGPT and Codex"]].map(([id, name]) => {
    const { kind, version } = s.skills[id] ?? { kind: "missing" }, li = row([name]);
    const status = { checking: "Checking…", working: "Working…", missing: "not found on this Mac", none: "not installed", failed: "That didn't work. Try again.", installed: `version ${version}`, old: `version ${version} is older than the app` }[kind];
    li.firstChild.append(" ", make("span", status, "quiet"));
    if (["none", "failed", "old"].includes(kind)) li.append(button(kind === "old" ? "Update" : "Install", () => act("installSkill", { who: id }), `${kind === "old" ? "Update" : "Install"} the skill in ${name}`));
    if (["installed", "old"].includes(kind)) li.append(button("Remove", () => act("removeSkill", { who: id }), `Remove the skill from ${name}`));
    return li;
  }));
  const u = s.update;
  show("updates", u.kind !== "none"); $("version").textContent = s.version; $("autoUpdate").checked = s.autoUpdate;
  $("updateStatus").textContent = { checking: "Checking…", current: "is the newest version.", available: `Version ${u.version} is ready.`, installing: "Installing the update…", failed: u.why }[u.kind] ?? "";
  show("installUpdate", u.kind === "available"); show("checkUpdate", u.kind !== "available"); $("checkUpdate").disabled = ["checking", "installing"].includes(u.kind);
  clearTimeout(poll); if (["checking", "installing"].includes(u.kind) || Object.values(s.skills).some((k) => ["checking", "working"].includes(k.kind))) poll = setTimeout(() => act("show"), 700);
  showLog(s.log);
  return s;
}

let poll;
function make(tag, text, name) { const el = document.createElement(tag); el.textContent = text; if (name) el.className = name; return el; }
function row([first, ...controls]) { const li = make("li", "", "row"); li.append(make("span", first), ...controls); return li; }
function button(text, action, label) { const b = make("button", text); if (label) b.setAttribute("aria-label", label); b.addEventListener("click", action); return b; }

const words = {
  tabs_create: "Open a tab", tabs_close: "Close a tab", navigate: "Open a page", get_page_text: "Read the page", read_page: "Read the page", find: "Search the page",
  form_input: "Fill in a field", computer: "Use the page", javascript_tool: "Run code", file_upload: "Upload files", read_console_messages: "Read the console", read_network_requests: "Read network activity",
  resize_window: "Resize a window", "open window": "Open a window", "move tabs": "Move tabs", "arrange windows": "Arrange windows", "close window": "Close a window", "minimize window": "Minimise a window", "restore window": "Bring a window back", "resize window": "Resize a window",
  "look in folder": "Look in your folder", "search folder": "Search your folder", "read file": "Read a file in your folder",
  "share tab": "You shared a tab", "unshare tab": "You stopped sharing a tab", stop: "You pressed Stop",
};
const results = { done: "", allowed: "", "by user": "", refused: "Refused", "refused by user": "You refused", "allowed once": "You allowed it once", "always allowed": "You always allow it" };
let everything = false;
/// By day, newest first. The same thing done again and again takes one line.
function showLog(log) {
  const lines = [];
  for (const e of log) {
    const day = new Date(e.time).toLocaleDateString(undefined, { weekday: "long", day: "numeric", month: "long" }), last = lines.at(-1);
    if (last && last.day === day && last.site === e.site && last.action === e.action && last.outcome === e.outcome) last.count += 1; else lines.push({ ...e, day, count: 1 });
  }
  const shown = everything ? lines : lines.slice(0, 12), out = [];
  for (const l of shown) {
    if (out.at(-1)?.title !== l.day) { const list = make("ul", ""); out.push({ title: l.day, list }); }
    const li = make("li", ""), what = make("span", words[l.action] ?? l.action), result = results[l.outcome] ?? l.outcome;
    if (l.site) what.append(" ", make("span", l.site, "where"));
    if (l.count > 1) what.append(make("span", `, ${l.count} times`, "where"));
    li.append(make("time", new Date(l.time).toLocaleTimeString(undefined, { timeStyle: "short" })), what, make("span", result, result.includes("efused") ? "result no" : "result where"));
    out.at(-1).list.append(li);
  }
  $("log").replaceChildren(...out.flatMap((d) => [make("h3", d.title), d.list]));
  $("noLog").hidden = lines.length > 0; $("clearLog").hidden = !lines.length; $("moreLog").hidden = shown.length === lines.length;
}
function ruleMenu(site, rule) {
  const menu = $("newRule").cloneNode(true);
  menu.removeAttribute("id"); menu.setAttribute("aria-label", `Rule for ${site}`); menu.value = rule;
  menu.addEventListener("change", () => act("rule", { url: `https://${site}/`, rule: menu.value }));
  return menu;
}

$("askNewSites").addEventListener("change", (e) => act("askNewSites", { on: e.target.checked }));
$("autoUpdate").addEventListener("change", (e) => act("autoUpdate", { on: e.target.checked }));
$("moreLog").addEventListener("click", () => { everything = true; act("show"); });
$("clearLog").addEventListener("click", () => act("clearLog"));
$("add").addEventListener("submit", async (e) => {
  e.preventDefault();
  // Accepts a plain name or a pasted address. Only the site part is kept.
  let host;
  try { host = new URL($("site").value.includes("://") ? $("site").value.trim() : `https://${$("site").value.trim()}`).hostname; } catch { /* reported below */ }
  if (!host) return problem("That isn't a valid site.");
  if (await act("rule", { url: `https://${host}/`, rule: $("newRule").value })) $("site").value = "";
});
for (const el of document.querySelectorAll("[name=assistant]")) el.addEventListener("change", () => act("assistant", { who: el.value }));
for (const id of ["useProfile", "share", "unshare", "stop", "resume", "checkUpdate", "installUpdate"]) $(id).addEventListener("click", () => act(id));
$("allowSites").addEventListener("click", () => browser.permissions.request(everySite).then(() => act("show")));
// The toolbar button was clicked again, or the user came back to this page.
browser.runtime.onMessage.addListener((m) => { if (m.type === "refresh") act("show"); });
document.addEventListener("visibilitychange", () => { if (!document.hidden) act("show"); });
act("show");
