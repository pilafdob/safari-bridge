"use strict";
// Added to a page only when Claude uses it. Runs in the extension's own script world: the page can't see or change it.
// A ref is ref_<frame>_<document>_<element>. The random document number keeps a ref from an earlier page or another
// tab from pointing at something here.
// Checked as an own property, because a page element with this ID would otherwise look like it.
if (!Object.hasOwn(globalThis, "bridgePage")) Object.defineProperty(globalThis, "bridgePage", { value: (() => {
  const doc = crypto.getRandomValues(new Uint32Array(1))[0] % 1e6;
  let frame = 0, count = 0;
  const refs = new Map(), numbers = new WeakMap();

  // ---- Elements ----

  // Only elements a website can give shadow content. The browser builds others, such as fields, from hidden parts of
  // its own, and those hold the plain text of a password.
  const hosts = new Set(["article", "aside", "blockquote", "body", "div", "footer", "h1", "h2", "h3", "h4", "h5", "h6", "header", "main", "nav", "p", "section", "span"]);
  const root = (el) => hosts.has(el.localName) || el.localName.includes("-") ? globalThis.browser?.dom?.openOrClosedShadowRoot?.(el) ?? el.shadowRoot : null;
  const isFrame = (el) => ["iframe", "frame"].includes(el?.localName);
  /// Editors often type into an embedded page without an address, which the extension can't enter by itself. The browser
  /// opens one from here only if it belongs to this same site, so it counts as part of this page.
  function blankPage(el) {
    if (!isFrame(el)) return null;
    try { const d = el.contentDocument; return d?.documentElement && d.location.protocol === "about:" ? d : null; } catch { return null; }
  }
  /// Children as shown on screen: shadow content instead of the host's own, slotted content where its slot is.
  function children(node) {
    if (blankPage(node)) return [blankPage(node).documentElement];
    if (node.localName === "slot") { const given = node.assignedNodes(); if (given.length) return given; }
    return [...((node.nodeType === 1 && root(node)) || node).childNodes];
  }
  // Sites usually hide the real file field behind a button of their own. Claude needs it to upload.
  const isFile = (el) => el.localName === "input" && el.type === "file";
  // display:contents, as every slot has, means no box of its own, but what's inside can still show.
  const visible = (el) => el.localName !== "claude-bridge-sign" && (el.checkVisibility({ visibilityProperty: true }) || getComputedStyle(el).display === "contents");
  function* all(node = document.documentElement) {
    for (const c of children(node)) if (c.nodeType === 1) { yield c; yield* all(c); }
  }
  function active() {
    let el = document.activeElement;
    for (let inner; el && (inner = (blankPage(el) ?? root(el))?.activeElement);) el = inner;
    return el ?? document.body;
  }
  function elementAt(x, y, page = document) {
    let el = page.elementFromPoint(x, y);
    for (let inner; el && (inner = root(el)?.elementFromPoint(x, y)) && inner !== el;) el = inner;
    return el;
  }
  /// The number of the frame an element holds, so the extension can go on inside it.
  function frameId(el) { try { return browser.runtime.getFrameId(el); } catch { return -1; } }

  function ref(el) {
    let n = numbers.get(el);
    if (!n) { n = ++count; numbers.set(el, n); refs.set(n, new WeakRef(el)); }
    return `ref_${frame}_${doc}_${n}`;
  }
  function byRef(text) {
    const [, , inDoc, n] = text.split("_"), el = Number(inDoc) === doc ? refs.get(Number(n))?.deref() : undefined;
    if (!el?.isConnected) throw new Error("That element is gone. Read the page again.");
    return el;
  }

  // ---- Fields Claude must never read or fill ----

  const secretWords = /passw|passcode|\bpin\b|\botp\b|one.?time|2fa|mfa|totp|security.?code|verif\w*.?code|card.?num|\bcc.?(num|csc|cvc|exp)|\bcvv|\bcvc|\bcsc\b/i;
  const seenAsPassword = new WeakSet();
  function secret(el) {
    if (!["input", "textarea", "select"].includes(el?.localName)) return false;
    // "Show password" buttons turn a password field into a plain one. It stays off limits.
    if (el.type === "password") seenAsPassword.add(el);
    if (seenAsPassword.has(el)) return true;
    if (["checkbox", "radio", "submit", "button", "reset", "image", "file", "range", "color"].includes(el.type)) return false;
    const purpose = (el.getAttribute("autocomplete") ?? "").toLowerCase().split(/\s+/);
    if (purpose.some((p) => p === "one-time-code" || p.endsWith("-password") || p.startsWith("cc-"))) return true;
    const words = [el.name, el.id, el.placeholder, el.getAttribute("aria-label"), ...[...(el.labels ?? [])].map((l) => l.textContent)];
    return words.some((w) => w && secretWords.test(w.replace(/([a-z])([A-Z])/g, "$1 $2").replace(/[_-]/g, " ")));
  }
  function refuseSecret(el) {
    if (secret(el)) throw new Error("This looks like a password, one-time code or card field. Claude never fills those. Ask the user to do it.");
  }

  // ---- Describing ----

  const roles = { a: "link", button: "button", select: "combobox", textarea: "textbox", nav: "navigation", main: "main", header: "banner", footer: "contentinfo",
    aside: "complementary", form: "form", table: "table", tr: "row", td: "cell", th: "columnheader", ul: "list", ol: "list", li: "listitem", img: "image", dialog: "dialog",
    summary: "button", option: "option", iframe: "frame", frame: "frame", video: "video", audio: "audio", p: "paragraph", label: "label", fieldset: "group" };
  const inputs = { checkbox: "checkbox", radio: "radio", submit: "button", button: "button", reset: "button", image: "button", range: "slider", number: "spinbutton", search: "searchbox", file: "file" };
  const actionRoles = new Set(["link", "button", "combobox", "textbox", "checkbox", "radio", "slider", "spinbutton", "searchbox", "file", "switch", "tab", "menuitem", "menuitemcheckbox", "menuitemradio", "option", "treeitem"]);

  function role(el) {
    const given = el.getAttribute("role")?.trim().split(/\s+/)[0];
    if (given && given !== "presentation" && given !== "none") return given;
    if (el.localName === "a") return el.hasAttribute("href") ? "link" : "";
    if (el.localName === "input") return el.type === "hidden" ? "" : inputs[el.type] ?? "textbox";
    if (/^h[1-6]$/.test(el.localName)) return "heading";
    if (el.isContentEditable && !el.parentElement?.isContentEditable) return "textbox";
    return roles[el.localName] ?? "";
  }
  const actionable = (el) => actionRoles.has(role(el)) || el.hasAttribute("onclick") || el.tabIndex >= 0 && el.hasAttribute("tabindex");
  const short = (s, max = 150) => { const t = (s ?? "").replace(/\s+/g, " ").trim(); return t.length > max ? t.slice(0, max) + "…" : t; };

  function name(el) {
    const by = el.getAttribute("aria-labelledby")?.split(/\s+/).map((id) => el.getRootNode().getElementById?.(id)?.textContent).join(" ");
    const label = short(by) || short(el.getAttribute("aria-label")) || short([...(el.labels ?? [])].map((l) => l.textContent).join(" ")) || short(el.alt);
    if (label) return label;
    if (el.localName === "input" && ["submit", "button", "reset"].includes(el.type)) return short(el.value || el.type);
    if (["link", "button", "heading", "option", "tab", "menuitem", "switch", "treeitem", "columnheader", "label"].includes(role(el)) && short(textOf(el))) return short(textOf(el));
    return short(el.title) || short(el.placeholder);
  }
  function describe(el) {
    const n = name(el), facts = [];
    if (["input", "textarea", "select"].includes(el.localName)) {
      if (el.type === "checkbox" || el.type === "radio") { if (el.checked) facts.push("checked"); }
      else if (secret(el)) facts.push("value hidden from Claude");
      else if (el.localName === "select") facts.push(`value="${short(el.selectedOptions[0]?.text)}"`);
      else if (el.type !== "file" && role(el) !== "button" && el.value) facts.push(`value="${short(el.value)}"`);
      if (el.required) facts.push("required");
    } else if (el.isContentEditable && role(el) === "textbox") facts.push(`value="${short(el.innerText)}"`);
    for (const a of ["expanded", "selected", "checked", "pressed"]) { const v = el.getAttribute(`aria-${a}`); if (v) facts.push(v === "true" ? a : `${a}=${v}`); }
    if (el.disabled || el.getAttribute("aria-disabled") === "true") facts.push("disabled");
    if (role(el) === "link") facts.push(`href="${short(el.getAttribute("href"), 200)}"`);
    return `${role(el) || el.localName}${n ? ` "${n}"` : ""} [${ref(el)}]${facts.length ? " " + facts.join(" ") : ""}`;
  }

  function textOf(node) {
    let out = "";
    for (const c of children(node)) {
      if (c.nodeType === 3) out += c.data;
      else if (c.nodeType === 1 && !["script", "style", "noscript", "template", "textarea", "select"].includes(c.localName) && visible(c)) {
        const block = !getComputedStyle(c).display.startsWith("inline") || c.localName === "br";
        out += block ? `\n${textOf(c)}\n` : textOf(c);
      }
    }
    return out;
  }
  function text({ max }) {
    const hasShadow = [...all()].some((el) => root(el) || blankPage(el));
    const t = (hasShadow ? textOf(document.body ?? document.documentElement).replace(/[ \t]+/g, " ").replace(/\s*\n\s*/g, "\n") : document.body?.innerText ?? "").trim();
    return { title: document.title, text: t.slice(0, max), total: t.length };
  }

  function onScreen(el) { const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0 && r.bottom > 0 && r.right > 0 && r.top < innerHeight && r.left < innerWidth; }

  function tree({ filter, depth, max, ref: start }) {
    const lines = []; let size = 0, cut = false;
    const add = (level, s) => { const l = "  ".repeat(level) + s; if (cut || size + l.length > max) { cut = true; return; } size += l.length + 1; lines.push(l); };
    const walk = (node, level, listed = false) => {
      if (cut || level > depth) return;
      // Text gets the ref of its element, once, unless the line above already gave it.
      let given = listed;
      for (const c of children(node)) {
        if (c.nodeType === 3) { if (filter !== "interactive" && c.data.trim()) { add(level, short(c.data, 500) + (given ? "" : ` [${ref(node)}]`)); given = true; } continue; }
        if (c.nodeType !== 1 || ["script", "style", "noscript", "template"].includes(c.localName)) continue;
        if (!visible(c) && !isFile(c)) continue;
        const useful = filter === "interactive" ? actionable(c) && (start || onScreen(c) || isFile(c)) : actionable(c) || (role(c) && !["paragraph", "label"].includes(role(c))) || (c.localName === "p" && c.isContentEditable && !c.textContent.trim());
        if (!useful) { walk(c, level); continue; }
        add(level, describe(c));
        // The name of these already holds their text.
        const leaf = ["select", "textarea"].includes(c.localName) || (["link", "button", "heading", "option"].includes(role(c)) && !c.querySelector("a,button,input,select,textarea,img,[role]") && !root(c));
        if (!leaf) walk(c, level + 1, true);
      }
    };
    if (start) { const el = byRef(start); add(0, describe(el)); walk(el, 1, true); } else walk(document.body ?? document.documentElement, 0);
    return { text: lines.join("\n"), cut };
  }

  const skipped = new Set(["script", "style", "noscript", "template", "textarea", "select"]);
  const inline = (el) => getComputedStyle(el).display.startsWith("inline");
  /// The text an element shows itself, bold words and links in it included, but not the blocks inside it. Empty if an
  /// element around it already holds this text, or if it has no text of its own.
  function ownText(el) {
    const direct = (n) => children(n).some((c) => c.nodeType === 3 && c.data.trim());
    if (skipped.has(el.localName) || !direct(el) || (inline(el) && el.parentElement && !actionable(el.parentElement) && direct(el.parentElement))) return "";
    const gather = (n) => children(n).map((c) => c.nodeType === 3 ? c.data : c.nodeType !== 1 || skipped.has(c.localName) || !visible(c) ? "" : c.localName !== "br" && inline(c) ? gather(c) : " ").join("");
    return gather(el).replace(/\s+/g, " ").trim();
  }
  /// The part of a long text that holds the first of the words.
  function around(text, words) {
    const low = text.toLowerCase(), at = Math.min(...words.map((w) => low.indexOf(w)).filter((i) => i >= 0)), from = Number.isFinite(at) && at > 100 ? at - 50 : 0;
    return (from ? "…" : "") + short(text.slice(from));
  }

  const fillers = new Set(["the", "a", "an", "to", "for", "of", "in", "on", "with", "and", "or", "that", "containing", "element"]);
  function find({ query }) {
    const words = query.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter((w) => w && !fillers.has(w));
    const found = [];
    for (const el of all()) {
      if (!visible(el) && !isFile(el)) continue;
      const named = actionable(el) || ["heading", "image"].includes(role(el)), own = named ? "" : ownText(el);
      if (!named && !own) continue;
      const line = describe(el);
      const hay = `${line.replace(/\[ref_\w+\]/, "")} ${own} ${secret(el) ? "" : [el.id, el.getAttribute("name")].join(" ")} ${["input", "textarea", "select"].includes(el.localName) || role(el) === "textbox" ? `input field box ${el.type ?? ""}` : ""}`.toLowerCase();
      const score = words.filter((w) => hay.includes(w)).length;
      if (score) found.push({ score: score + (actionable(el) ? 0.5 : 0), line: own ? `${line} "${around(own, words)}"` : line });
    }
    found.sort((a, b) => b.score - a.score);
    const best = Math.floor(found[0]?.score ?? 0);
    return { found: found.filter((f) => f.score >= best).slice(0, 21) };
  }

  // ---- Acting ----

  /// A short pause. Safari holds back a covered page's timers, soon for many seconds, but not its messages.
  function tick(ms = 0) {
    if (!document.hidden) return new Promise((r) => setTimeout(r, ms));
    const end = performance.now() + ms, { port1, port2 } = new MessageChannel();
    return new Promise((r) => { port1.onmessage = () => { if (performance.now() < end) port2.postMessage(0); else { port1.close(); r(); } }; port2.postMessage(0); });
  }
  /// Finds what an action is aimed at. A point inside an embedded page is handed on to that page.
  function target({ ref: r, x, y }) {
    let el;
    if (r) {
      el = byRef(r);
      el.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });
      const b = el.getBoundingClientRect();
      if (!b.width && !b.height && !visible(el)) throw new Error("That element isn't visible.");
      x = b.left + b.width / 2; y = b.top + b.height / 2;
      const top = elementAt(x, y, el.ownerDocument);
      // Something laid over the element would get a real click, so say so instead of clicking through it.
      if (top && top !== el && !holds(el, top) && !holds(top, el) && ![...(el.labels ?? [])].some((l) => holds(l, top))) throw new Error(`Something covers that element: ${describe(top)}`);
      if (top && holds(el, top)) el = top;
    } else {
      el = elementAt(x, y);
      for (let d; (d = blankPage(el));) { const b = el.getBoundingClientRect(); x -= b.left + el.clientLeft; y -= b.top + el.clientTop; el = elementAt(x, y, d); }
      if (!el) throw new Error("There is nothing at that position. Take a new screenshot.");
    }
    if (isFrame(el)) { const b = el.getBoundingClientRect(); return { into: { frame: frameId(el), x: x - b.left - el.clientLeft, y: y - b.top - el.clientTop } }; }
    return { el, x, y };
  }
  function holds(a, b) { for (let n = b; n; n = n.assignedSlot ?? n.parentNode ?? n.host) if (n === a) return true; return false; }

  const mods = (m = "") => { const s = m.toLowerCase().split("+"); return { ctrlKey: s.includes("ctrl"), shiftKey: s.includes("shift"), altKey: s.includes("alt") || s.includes("option"), metaKey: s.some((k) => ["cmd", "meta", "command", "win", "windows"].includes(k)) }; };
  function mouse(el, type, x, y, more = {}) {
    const pointer = type.startsWith("pointer"), bubbles = !type.endsWith("enter") && !type.endsWith("leave");
    const init = { bubbles, cancelable: bubbles, composed: true, view: window, clientX: x, clientY: y, screenX: screenX + x, screenY: screenY + y, ...more };
    return el.dispatchEvent(pointer ? new PointerEvent(type, { pointerId: 1, isPrimary: true, pointerType: "mouse", ...init }) : new MouseEvent(type, init));
  }
  let under;
  function moveTo(el, x, y, more) {
    if (under !== el) {
      if (under?.isConnected) for (const t of ["pointerout", "pointerleave", "mouseout", "mouseleave"]) mouse(under, t, x, y, more);
      for (const t of ["pointerover", "pointerenter", "mouseover", "mouseenter"]) mouse(el, t, x, y, more);
      under = el;
    }
    mouse(el, "pointermove", x, y, more); mouse(el, "mousemove", x, y, more);
  }
  function focus(el) {
    for (let n = el; n; n = n.parentElement ?? n.getRootNode().host) {
      if (n.isContentEditable) { while (n.parentElement?.isContentEditable) n = n.parentElement; n.focus({ preventScroll: true }); return; }
      if (n.localName === "label" && n.control) { n.control.focus({ preventScroll: true }); return; }
      if (n.tabIndex >= 0) { n.focus({ preventScroll: true }); return; }
    }
    active()?.blur?.();
  }

  /// Runs a click and reports a link that would have opened a new tab, so the app can check it and open it as Claude's own.
  async function click(args) {
    if (args.ref && isFile(byRef(args.ref))) throw new Error("Clicking can't choose files. Use file_upload with this ref.");
    const t = target(args); if (t.into) return t;
    const { el, x, y } = t, keys = mods(args.modifiers), right = args.kind === "right_click", times = { double_click: 2, triple_click: 3 }[args.kind] ?? 1;
    const choice = el.closest("select");
    if (choice) return { note: `This is a menu that only opens for real clicks. Use form_input on ${ref(choice)} with one of: ${[...choice.options].slice(0, 50).map((o) => `"${short(o.text, 60)}"`).join(", ")}` };
    if (el.closest("input[type=file]") || el.closest("label")?.control?.type === "file") throw new Error("Clicking can't choose files. Use file_upload with the file field's ref.");
    let open;
    const catchNewTab = (e) => {
      const a = e.composedPath().find((n) => n.localName === "a" && n.href);
      if (!a || e.defaultPrevented) return;
      const where = (a.getAttribute("target") ?? document.querySelector("base[target]")?.target ?? "").toLowerCase();
      const newTab = where && !["_self", "_top", "_parent"].includes(where) && !document.getElementsByName(where).length;
      if (newTab || keys.metaKey) { e.preventDefault(); open = a.href; }
    };
    moveTo(el, x, y, keys);
    addEventListener("click", catchNewTab);  // on the window, so it runs after the page's own handlers
    try {
      for (let i = 1; i <= times; i++) {
        const more = { ...keys, detail: i, button: right ? 2 : 0 }, buttons = right ? 2 : 1;
        mouse(el, "pointerdown", x, y, { ...more, buttons });
        if (mouse(el, "mousedown", x, y, { ...more, buttons })) focus(el);
        await tick(20);
        const now = el.isConnected ? el : elementAt(x, y, el.ownerDocument) ?? document.body;
        mouse(now, "pointerup", x, y, more); mouse(now, "mouseup", x, y, more);
        if (right) mouse(now, "contextmenu", x, y, more);
        else mouse(now, "click", x, y, more);
        if (i === 2) mouse(now, "dblclick", x, y, more);
      }
    } finally { removeEventListener("click", catchNewTab); }
    if (times > 1) selectAt(el, x, y, times === 3);
    else if (!right && el.isConnected && el.isContentEditable) caretAt(el, x, y);
    return { done: describe(el), open };
  }
  /// A simulated click doesn't move the text cursor, so typing would go on where it was.
  function caretAt(el, x, y) {
    const at = el.ownerDocument.caretRangeFromPoint?.(x, y);
    if (at && holds(el, at.startContainer)) el.ownerDocument.getSelection().collapse(at.startContainer, at.startOffset);
  }
  function selectAt(el, x, y, line) {
    if (["input", "textarea"].includes(el.localName)) return el.select();
    const at = el.ownerDocument.caretRangeFromPoint?.(x, y); if (!at) return;
    const s = el.ownerDocument.getSelection(); s.removeAllRanges(); s.addRange(at);
    for (const [how, dir] of [["move", "backward"], ["extend", "forward"]]) s.modify(how, dir, line ? "paragraphboundary" : "word");
  }

  async function hover(args) { const t = target(args); if (t.into) return t; moveTo(t.el, t.x, t.y); await tick(50); return { done: describe(t.el) }; }

  async function drag({ from, to }) {
    const a = target({ x: from[0], y: from[1] });
    if (a.into) throw new Error("Dragging inside an embedded page isn't supported yet.");
    const held = { buttons: 1 };
    moveTo(a.el, a.x, a.y); mouse(a.el, "pointerdown", a.x, a.y, held); if (mouse(a.el, "mousedown", a.x, a.y, held)) focus(a.el);
    const data = new DataTransfer(), source = a.el.closest("[draggable=true]");
    const dnd = (el, type, x, y) => el.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y, dataTransfer: data }));
    if (source) dnd(source, "dragstart", a.x, a.y);
    let el = a.el, x, y;
    for (let i = 1; i <= 10; i++) {
      x = from[0] + (to[0] - from[0]) * i / 10; y = from[1] + (to[1] - from[1]) * i / 10; el = elementAt(x, y) ?? el;
      if (source) { dnd(el, i === 1 ? "dragenter" : "dragover", x, y); } else moveTo(el, x, y, held);
      await tick(16);
    }
    if (source) { dnd(el, "drop", x, y); dnd(source, "dragend", x, y); }
    if (a.el.type === "range") {
      const b = a.el.getBoundingClientRect(), min = Number(a.el.min || 0), max = Number(a.el.max || 100);
      setValue(a.el, String(min + (max - min) * Math.min(1, Math.max(0, (x - b.left) / b.width))));
    }
    mouse(el, "pointerup", x, y); mouse(el, "mouseup", x, y);
    return { done: `Dragged ${describe(a.el)}` };
  }

  function scroll(args) {
    const t = target(args); if (t.into) return t;
    const amount = (args.amount ?? 3) * 100, dx = { left: -amount, right: amount }[args.direction] ?? 0, dy = { up: -amount, down: amount }[args.direction] ?? 0;
    for (let n = t.el; n; n = n.parentElement ?? n.getRootNode().host) {
      const before = [n.scrollLeft, n.scrollTop];
      if (/auto|scroll/.test(getComputedStyle(n).overflow)) { n.scrollBy({ left: dx, top: dy, behavior: "instant" }); if (n.scrollLeft !== before[0] || n.scrollTop !== before[1]) return { done: `Scrolled ${describe(n)}` }; }
    }
    scrollBy({ left: dx, top: dy, behavior: "instant" });
    const end = Math.max(0, document.documentElement.scrollHeight - innerHeight);
    return { done: `Scrolled the page. Now at ${Math.round(scrollY)} of ${end} pixels.` };
  }
  function scrollTo({ ref: r }) { const el = byRef(r); el.scrollIntoView({ block: "center", behavior: "instant" }); return { done: describe(el) }; }

  // ---- Keyboard ----

  const editable = (el) => el?.isContentEditable || el?.localName === "textarea" || (el?.localName === "input" && role(el) !== "button" && !["checkbox", "radio", "file", "range", "color"].includes(el.type));
  function setValue(el, value) {
    // The browser's own setter, because frameworks such as React replace the element's.
    const proto = { input: HTMLInputElement, textarea: HTMLTextAreaElement, select: HTMLSelectElement }[el.localName].prototype;
    Object.getOwnPropertyDescriptor(proto, "value").set.call(el, value);
    el.dispatchEvent(new InputEvent("input", { bubbles: true, composed: true, inputType: "insertReplacementText" }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
  }
  function insert(el, s) {
    if (el.ownerDocument.execCommand("insertText", false, s) || el.isContentEditable) return;
    const at = el.selectionStart ?? el.value.length, to = el.selectionEnd ?? at;
    setValue(el, el.value.slice(0, at) + s + el.value.slice(to));
  }

  const keyNames = { enter: "Enter", return: "Enter", tab: "Tab", escape: "Escape", esc: "Escape", backspace: "Backspace", delete: "Delete", space: " ", up: "ArrowUp", down: "ArrowDown", left: "ArrowLeft", right: "ArrowRight",
    arrowup: "ArrowUp", arrowdown: "ArrowDown", arrowleft: "ArrowLeft", arrowright: "ArrowRight", home: "Home", end: "End", pageup: "PageUp", pagedown: "PageDown", page_up: "PageUp", page_down: "PageDown" };
  const keyCodes = { Enter: 13, Tab: 9, Escape: 27, Backspace: 8, Delete: 46, " ": 32, ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39, Home: 36, End: 35, PageUp: 33, PageDown: 34 };
  const punctuation = { ";": 186, ":": 186, "=": 187, "+": 187, ",": 188, "<": 188, "-": 189, "_": 189, ".": 190, ">": 190, "/": 191, "?": 191, "`": 192, "~": 192, "[": 219, "{": 219, "\\": 220, "|": 220,
    "]": 221, "}": 221, "'": 222, '"': 222, "!": 49, "@": 50, "#": 51, "$": 52, "%": 53, "^": 54, "&": 55, "*": 56, "(": 57, ")": 48 };
  function press(el, type, key, m = {}) {
    const code = key === " " ? "Space" : /^[a-z]$/i.test(key) ? `Key${key.toUpperCase()}` : /^\d$/.test(key) ? `Digit${key}` : key.length > 1 ? key : "";
    // Holding a key down reports the key, typing reports the character.
    const keyCode = type === "keypress" ? (key === "Enter" ? 13 : key.charCodeAt(0)) : keyCodes[key] ?? punctuation[key] ?? (/^[a-z0-9]$/i.test(key) ? key.toUpperCase().charCodeAt(0) : 0);
    return el.dispatchEvent(new KeyboardEvent(type, { key, code, keyCode, which: keyCode, charCode: type === "keypress" ? keyCode : 0, bubbles: true, cancelable: true, composed: true, view: window, ...m }));
  }
  function tabbable() { return [...all()].filter((el) => el.tabIndex >= 0 && !el.disabled && visible(el) && (el.matches("a[href],button,input,select,textarea,summary,iframe,[tabindex],[contenteditable]"))); }

  /// Simulated keys don't do what real ones do, so the usual effect of each is done here.
  function effect(el, key, m) {
    const cmd = m.metaKey || m.ctrlKey, field = editable(el), document = el.ownerDocument;
    if (cmd && key.toLowerCase() === "a") { if (field && el.select) el.select(); else document.execCommand("selectAll"); return; }
    if (cmd && key.toLowerCase() === "z") { document.execCommand(m.shiftKey ? "redo" : "undo"); return; }
    if (cmd && "cvx".includes(key.toLowerCase())) throw new Error("Claude can't use the clipboard. Type the text instead.");
    if (cmd) return;
    switch (key) {
      case "Enter":
        if (el.localName === "textarea" || el.isContentEditable) { document.execCommand(m.shiftKey || el.localName === "textarea" ? "insertLineBreak" : "insertParagraph"); return; }
        if (el.localName === "input" && el.form && field) {
          const button = el.form.querySelector("button:not([type]),[type=submit],[type=image]");
          el.dispatchEvent(new Event("change", { bubbles: true }));
          button ? button.click() : el.form.requestSubmit();
        } else if (actionable(el) && !field) el.click();
        return;
      case " ": if (field) insert(el, " "); else if (actionable(el) && role(el) !== "link") el.click(); else scrollBy({ top: innerHeight * 0.9 }); return;
      case "Backspace": if (field) document.execCommand("delete"); return;
      case "Delete": if (field) document.execCommand("forwardDelete"); return;
      case "Tab": { const list = tabbable(), i = list.indexOf(el); list.at((i + (m.shiftKey ? -1 : 1) + list.length) % list.length)?.focus(); return; }
      case "ArrowLeft": case "ArrowRight": case "ArrowUp": case "ArrowDown": case "Home": case "End": {
        const back = ["ArrowLeft", "ArrowUp", "Home"].includes(key), vertical = ["ArrowUp", "ArrowDown"].includes(key);
        if (el.type === "radio" && key.startsWith("Arrow")) { const g = [...all()].filter((r) => r.type === "radio" && r.name === el.name && r.form === el.form && !r.disabled); const n = g.at((g.indexOf(el) + (back ? -1 : 1) + g.length) % g.length); n.focus(); n.click(); return; }
        if (el.localName === "select" && vertical) { const i = el.selectedIndex + (back ? -1 : 1); if (el.options[i]) setValue(el, el.options[i].value); return; }
        if (["range", "number"].includes(el.type) && key.startsWith("Arrow")) { back !== (el.type === "number" || vertical) ? el.stepUp() : el.stepDown(); setValue(el, el.value); return; }
        if (field) document.getSelection().modify(m.shiftKey ? "extend" : "move", back ? "backward" : "forward", key.startsWith("Arrow") ? (vertical ? "line" : "character") : "lineboundary");
        else if (key === "Home" || key === "End") window.scrollTo({ top: back ? 0 : document.documentElement.scrollHeight });
        else scrollBy({ left: vertical ? 0 : back ? -40 : 40, top: vertical ? (back ? -40 : 40) : 0 });
        return;
      }
      case "PageUp": case "PageDown": scrollBy({ top: innerHeight * (key === "PageUp" ? -0.9 : 0.9) }); return;
      default: if (key.length === 1 && field) insert(el, key);
    }
  }
  async function stroke(key, m = {}) {
    const el = active();
    if (key.length === 1 || ["Backspace", "Delete"].includes(key)) refuseSecret(el);
    if (press(el, "keydown", key, m) && (key.length !== 1 && key !== "Enter" || m.metaKey || m.ctrlKey || press(el, "keypress", key, m))) effect(active(), key, m);
    press(active(), "keyup", key, m);
  }
  function focusedFrame() { const el = active(); return isFrame(el) ? { into: { frame: frameId(el) } } : undefined; }

  async function type({ text: s }) {
    const inside = focusedFrame(); if (inside) return inside;
    const el = active(); refuseSecret(el);
    if (!editable(el)) throw new Error("No text field is selected. Click one first.");
    if (el.disabled || el.readOnly) throw new Error("That field can't be changed.");
    // Long text goes in at once per line. Shorter text key by key, for pages that react to each one.
    for (const [i, line] of s.split(/\r?\n/).entries()) {
      if (i) await stroke("Enter");
      if (line.length > 200) insert(active(), line); else for (const c of line) await stroke(c);
      refuseSecret(active());
    }
    return { done: `Typed into ${describe(el)}` };
  }
  async function key({ keys, repeat }) {
    const inside = focusedFrame(); if (inside) return inside;
    for (let i = 0; i < repeat; i++) for (const combo of keys.trim().split(/\s+/)) {
      const parts = combo === "+" ? ["+"] : combo.split("+"), last = parts.pop(), k = keyNames[last.toLowerCase()] ?? last;
      if (k.length !== 1 && !keyCodes[k] && !/^F\d+$/i.test(k)) throw new Error(`Unknown key: ${short(last, 20)}`);
      await stroke(k, mods(parts.join("+"))); await tick(10);
    }
    return { done: `Pressed ${short(keys, 60)}. Selected now: ${describe(active())}` };
  }

  function form({ ref: r, value }) {
    const el = byRef(r); refuseSecret(el);
    if (el.disabled || el.readOnly) throw new Error("That field can't be changed.");
    if (el.type === "file") throw new Error("Use file_upload for file fields.");
    el.scrollIntoView({ block: "center", behavior: "instant" });
    if (el.type === "checkbox" || el.type === "radio" || ["checkbox", "switch", "radio"].includes(el.getAttribute("role"))) {
      const on = () => el.checked ?? el.getAttribute("aria-checked") === "true", want = value === true || value === "true" || value === 1;
      if (on() !== want) el.click();
      return { done: describe(el) };
    }
    if (el.localName === "select") {
      const wanted = String(value), o = [...el.options].find((x) => x.value === wanted) ?? [...el.options].find((x) => x.text.trim().toLowerCase() === wanted.trim().toLowerCase());
      if (!o) throw new Error(`There is no such choice. Choices: ${[...el.options].slice(0, 50).map((x) => `"${short(x.text, 60)}"`).join(", ")}`);
      if (el.multiple) { o.selected = true; el.dispatchEvent(new Event("input", { bubbles: true })); el.dispatchEvent(new Event("change", { bubbles: true })); } else setValue(el, o.value);
    } else if (["input", "textarea"].includes(el.localName) && role(el) !== "button") {
      el.focus(); setValue(el, String(value));
      if (value !== "" && el.value === "") throw new Error(`The field didn't accept that value. It's a ${el.type} field.`);
    } else if (el.isContentEditable) { el.focus(); document.execCommand("selectAll"); document.execCommand("insertText", false, String(value)); }
    else throw new Error("That element isn't a form field.");
    return { done: describe(el) };
  }

  /// Puts files the user has approved into a file field, or drops them on a page's drop area.
  function files({ ref: r, files: given }) {
    const at = byRef(r), el = isFile(at) ? at : at.closest("label")?.control;
    const all = new DataTransfer(), names = given.map((f) => f.name).join(", ");
    for (const f of given) all.items.add(new File([Uint8Array.from(atob(f.data), (c) => c.charCodeAt(0))], f.name, { type: f.type }));
    if (!el || !isFile(el)) {
      const box = at.getBoundingClientRect(), where = { clientX: box.x + box.width / 2, clientY: box.y + box.height / 2 };
      const send = (type) => { const e = new DragEvent(type, { bubbles: true, cancelable: true, composed: true, dataTransfer: all, ...where }); at.dispatchEvent(e); return e.defaultPrevented; };
      // A page that takes drops says so by stopping the browser's own answer to dragover.
      send("dragenter");
      if (!send("dragover")) { send("dragleave"); throw new Error("That isn't a file field, and it doesn't take dropped files. Use find with \"file\" to get the field's ref."); }
      send("drop");
      return { done: `Dropped ${names} on ${describe(at)}. Check that the page took it` };
    }
    if (el.disabled) throw new Error("That field can't be changed.");
    if (given.length > 1 && !el.multiple) throw new Error("That field takes only one file.");
    el.files = all.files;
    if (el.files.length !== given.length) throw new Error("The field didn't accept the files.");
    el.dispatchEvent(new Event("input", { bubbles: true, composed: true })); el.dispatchEvent(new Event("change", { bubbles: true }));
    return { done: `${describe(el)} now holds ${names}` };
  }

  // ---- Network ----

  const loginWords = /token|key|auth|secret|sig|sess|pass|pwd|code|jwt|cred|ticket|nonce|state/i;
  /// The address without anything that could work as a login.
  function safeUrl(text) {
    if (!/^(https?|wss?):/i.test(text)) return text.slice(0, 60);
    const u = new URL(text); u.username = u.password = u.hash = "";
    for (const k of [...u.searchParams.keys()]) if (loginWords.test(k) || u.searchParams.get(k).length > 60) u.searchParams.set(k, "REDACTED");
    return u.href.slice(0, 500);
  }
  let requests, observer;
  function network({ clear }) {
    const add = (list) => { for (const e of list) requests.push({ at: performance.timeOrigin + e.startTime, url: safeUrl(e.name), type: e.initiatorType || e.entryType, status: e.responseStatus ?? 0, ms: Math.round(e.duration), size: e.transferSize || e.encodedBodySize || 0 }); requests.splice(0, requests.length - 1000); };
    if (!requests) {
      requests = []; add([...performance.getEntriesByType("navigation"), ...performance.getEntriesByType("resource")]);
      observer = new PerformanceObserver((l) => add(l.getEntries())); observer.observe({ type: "resource" });
    } else add(observer.takeRecords());
    return { requests: clear ? requests.splice(0) : requests.slice() };
  }

  // ---- Waiting ----

  /// Lets short animations end, such as a dialog fading in. Safari stops them while its window is covered or hidden, and
  /// the dialog would stay invisible, so there they are moved to their end.
  async function rest() {
    for (const end = performance.now() + 700; performance.now() < end; await tick(50)) {
      const moving = document.getAnimations().filter((a) => a.playState === "running" && a.timeline === document.timeline && a.effect && a.effect.getComputedTiming().endTime - (a.currentTime ?? 0) <= 1500);
      if (!moving.length) return;
      if (document.hidden) for (const a of moving) try { a.finish(); } catch {}
    }
  }
  /// After an action: the dialogs now open, so a question the page asks isn't missed.
  async function after() {
    await rest();
    const open = [...all()].filter((el) => visible(el) && (el.localName === "dialog" ? el.open : ["dialog", "alertdialog"].includes(role(el)) || el.getAttribute("aria-modal") === "true"));
    return { dialogs: open.filter((el) => !open.some((o) => o !== el && holds(el, o))).slice(-3).map((el) => describe(el) + (name(el) ? "" : ` "${short(textOf(el), 100)}"`)) };
  }
  async function has({ text: wanted }) {
    await rest();
    const flat = (s) => s.replace(/\s+/g, " ").trim().toLowerCase();
    return { has: flat(textOf(document.body ?? document.documentElement)).includes(flat(wanted)), ready: document.readyState !== "loading" };
  }

  // ---- Showing the user, and hiding what a screenshot must not contain ----

  let sign, fade, label;
  function showSign(who) {
    if (window !== window.top) return;
    if (!sign?.isConnected) {
      sign = document.createElement("claude-bridge-sign");
      sign.style.cssText = "all:initial!important;position:fixed!important;inset:0!important;z-index:2147483647!important;pointer-events:none!important";
      // Styles are set one by one, because a page's security policy can forbid style sheets.
      const edge = document.createElement("div"); label = document.createElement("div");
      edge.style.cssText = "position:absolute;inset:0;box-shadow:inset 0 0 0 3px #ee6d3b";
      label.style.cssText = "position:absolute;bottom:12px;left:50%;transform:translateX(-50%);padding:6px 14px;border-radius:99px;background:#ee6d3b;color:#1a1a1a;font:600 13px -apple-system,system-ui;white-space:nowrap";
      edge.append(label); sign.attachShadow({ mode: "closed" }).append(edge);
      document.documentElement.append(sign);
    }
    label.textContent = `${who} is working here`;
    clearTimeout(fade); fade = setTimeout(() => sign.remove(), 6000);
  }
  let undo = [], covered = new Set();
  const forbidden = (el, frames) => secret(el) || (!blankPage(el) && (isFrame(el) || ["object", "embed"].includes(el.localName)) && !frames.includes(isFrame(el) ? frameId(el) : -1));
  /// Covers secret fields and embedded pages Claude may not see, until `uncover`.
  async function cover({ frames }) {
    uncover({ frames });
    await rest();
    const set = (el, prop, value) => { const old = [el.style.getPropertyValue(prop), el.style.getPropertyPriority(prop)]; el.style.setProperty(prop, value, "important"); undo.push(() => el.style.setProperty(prop, ...old)); };
    for (const el of all()) if (forbidden(el, frames)) {
      covered.add(el);
      if (secret(el)) { set(el, "-webkit-text-security", "disc"); set(el, "color", "transparent"); } else set(el, "visibility", "hidden");
    }
    undo.push(() => {});
    if (sign) set(sign, "display", "none");
    // Two frames, so the change is on screen. A hidden page draws none, so don't wait forever.
    await Promise.race([new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))), tick(300)]);
    return { width: innerWidth, height: innerHeight, hidden: document.hidden };
  }
  /// `late` means something appeared after covering, so the picture may show it.
  function uncover({ frames }) {
    const late = undo.length > 0 && [...all()].some((el) => forbidden(el, frames) && !covered.has(el));
    for (const f of undo.reverse()) f();
    undo = []; covered = new Set();
    return { late };
  }

  const actions = { text, tree, find, click, hover, drag, scroll, scrollTo, type, key, form, files, network, after, has, cover, uncover };
  return async (action, args, inFrame) => {
    frame = inFrame;
    if (!["cover", "uncover"].includes(action)) showSign(args.who);
    return actions[action](args);
  };
})() });
