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
  $("status").textContent = s.stopped ? "Claude is stopped" : !mine ? "Claude isn't using this Safari profile."
    : s.tab === "shared" ? "Claude can use its own tabs, the tab you shared, and in the sidebar the tabs you have open" : "Claude can use its own tabs, tabs you've shared, and in the sidebar the tabs you have open";
  show("access", !await browser.permissions.contains(everySite));
  show("useProfile", !mine); show("stop", !s.stopped); show("resume", s.stopped);
  show("tab", mine && s.site && (s.tab === "private" || s.tab === "shared")); $("host").textContent = s.site ?? "";
  show("share", s.tab === "private"); show("unshare", s.tab === "shared");
  $("askNewSites").checked = s.askNewSites;
  const sites = Object.keys(s.rules).sort();
  $("rules").replaceChildren(...sites.map((site) => row([site, ruleMenu(site, s.rules[site]), button("Remove", () => act("rule", { url: `https://${site}/` }))])));
  $("noRules").hidden = sites.length > 0;
  show("scripts", s.scriptSites.length);
  $("scriptSites").replaceChildren(...s.scriptSites.map((site) => row([site, button("Ask again", () => act("forgetScripts", { url: `https://${site}/` }))])));
  const u = s.update;
  show("updates", u.kind !== "none"); $("version").textContent = s.version; $("autoUpdate").checked = s.autoUpdate;
  $("updateStatus").textContent = { checking: "Checking…", current: "This is the newest one.", available: `Version ${u.version} is ready.`, installing: "Installing…", failed: u.why }[u.kind] ?? "";
  show("installUpdate", u.kind === "available"); show("checkUpdate", u.kind !== "available"); $("checkUpdate").disabled = ["checking", "installing"].includes(u.kind);
  clearTimeout(poll); if (["checking", "installing"].includes(u.kind)) poll = setTimeout(() => act("show"), 700);
  $("log").replaceChildren(...s.log.map((e) => row([new Date(e.time).toLocaleString(), e.site, e.action, e.outcome])));
  $("noLog").hidden = s.log.length > 0;
  return s;
}

let poll;
function row(cells) {
  const tr = document.createElement("tr");
  for (const c of cells) { const td = document.createElement("td"); td.append(c); tr.append(td); }
  return tr;
}
function button(text, action) { const b = document.createElement("button"); b.textContent = text; b.addEventListener("click", action); return b; }
function ruleMenu(site, rule) {
  const menu = $("newRule").cloneNode(true);
  menu.removeAttribute("id"); menu.setAttribute("aria-label", `Rule for ${site}`); menu.value = rule;
  menu.addEventListener("change", () => act("rule", { url: `https://${site}/`, rule: menu.value }));
  return menu;
}

$("askNewSites").addEventListener("change", (e) => act("askNewSites", { on: e.target.checked }));
$("autoUpdate").addEventListener("change", (e) => act("autoUpdate", { on: e.target.checked }));
$("clearLog").addEventListener("click", () => act("clearLog"));
$("add").addEventListener("submit", async (e) => {
  e.preventDefault();
  // Accepts a plain name or a pasted address. Only the site part is kept.
  let host;
  try { host = new URL($("site").value.includes("://") ? $("site").value.trim() : `https://${$("site").value.trim()}`).hostname; } catch { /* reported below */ }
  if (!host) return problem("That isn't a valid site.");
  if (await act("rule", { url: `https://${host}/`, rule: $("newRule").value })) $("site").value = "";
});
for (const id of ["useProfile", "share", "unshare", "stop", "resume", "checkUpdate", "installUpdate"]) $(id).addEventListener("click", () => act(id));
$("allowSites").addEventListener("click", () => browser.permissions.request(everySite).then(() => act("show")));
// The toolbar button was clicked again, or the user came back to this page.
browser.runtime.onMessage.addListener((m) => { if (m.type === "refresh") act("show"); });
document.addEventListener("visibilitychange", () => { if (!document.hidden) act("show"); });
act("show");
