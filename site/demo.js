// The demo: Claude's answers are written here, the visitor's choices are real. Nothing is sent or stored.
"use strict";
const $ = id => document.getElementById(id);
document.documentElement.classList.add("js");

const question = $("log").querySelector(".me").textContent;
const steps = [["Cabin", "Pine Cabin"], ["Arrival", "14 March"], ["People", "2"], ["Dogs", "1"]];
const field = name => document.querySelector(`[data-field="${name}"]`);
let run = 0, at = 0, forChat = false, step = null;  // a new run number ends whatever the last run still had planned
const wait = ms => new Promise(r => setTimeout(r, ms));

function say(html, className = "") {
  const box = document.createElement("div");
  box.innerHTML = html;  // only the fixed texts in this file
  if (className) box.className = className;
  $("log").append(box);
  $("log").scrollTop = $("log").scrollHeight;
  return box;
}
const mark = (box, state) => { box.lastElementChild.textContent = state; box.classList.toggle("bad", state === "Not done"); };
const addStep = (name, state) => say(`<span>${name}</span><span>${state}</span>`, "step");
const working = on => { $("page").classList.toggle("on", on); $("working").hidden = !on; };
const button = name => { for (const b of ["send", "stop", "again"]) $(b).hidden = b !== name; };

function reset() {
  run++; at = 0; forChat = false; step = null;
  $("log").replaceChildren();
  say("What should Claude do in Safari?", "hello");
  say("I can see and use the tabs you have open, except private windows and blocked sites.");
  $("draft").textContent = question; $("draft").className = "";
  for (const [name] of steps) field(name).textContent = "";
  $("ask").hidden = true; working(false); button("send");
}

async function send() {
  const mine = ++run;
  $("log").replaceChildren(); say(question, "me");
  $("draft").textContent = "Reply to Claude"; $("draft").className = "quiet"; button("stop"); $("stop").focus({ preventScroll: true });
  const read = addStep("Read page", "Working"); working(true);
  await wait(1100); if (mine !== run) return;
  mark(read, "Done");
  say("Only <b>Pine Cabin</b> is free on 14 March and takes dogs. It costs €84 a night.");
  await wait(900); if (mine !== run) return;
  say("I'll fill in the form now.");
  await wait(500); if (mine === run) next(mine);
}

async function next(mine) {
  if (at === steps.length) return finish();
  const [name, value] = steps[at];
  step = addStep(`Set field to “${value}”`, forChat ? "Working" : "Needs approval");
  if (forChat) { await wait(450); if (mine === run) fill(mine); return; }
  $("ask-what").textContent = `Set field to “${value}”`;
  $("ask-calls").textContent = `The page calls it: textbox "${name}"`;
  const buttons = [...$("ask").querySelectorAll("button")];
  for (const b of buttons) b.setAttribute("aria-disabled", "true");  // as in the app, a hasty click can't approve something unread
  $("ask").hidden = false; $("log").scrollTop = $("log").scrollHeight;
  if (document.activeElement === $("stop")) buttons[0].focus({ preventScroll: true });
  await wait(700); if (mine !== run) return;
  for (const b of buttons) b.removeAttribute("aria-disabled");
}

async function fill(mine) {
  const [name, value] = steps[at++];
  field(name).textContent = value; mark(step, "Done");
  await wait(forChat ? 350 : 500); if (mine === run) next(mine);
}

function end() {
  $("ask").hidden = true; working(false); step = null;
  button("again"); $("again").focus({ preventScroll: true });
}
function finish() {
  say("The form is ready:<ul><li><b>Pine Cabin</b>, 14 March</li><li>2 people, 1 dog</li></ul>");
  say("I haven't sent it. Check it, then click <b>Request booking</b> yourself."); end();
}
function answer(choice) {
  const mine = run;
  if (choice === "deny") {
    mark(step, "Not done");
    const done = steps.slice(0, at).map(s => s[0]);
    say(`You chose Deny, so I didn't set the ${steps[at][0]} field and I've stopped. ${done.length ? `Already filled in: ${done.join(", ")}.` : "The form is still empty."} What would you like instead?`);
    run++; return end();
  }
  if (choice === "chat") { forChat = true; $("stop").focus({ preventScroll: true }); $("ask").hidden = true; }
  mark(step, "Working"); fill(mine);
}
function stop() {
  run++;
  const last = [...$("log").querySelectorAll(".step")].pop();
  if (last && last.lastElementChild.textContent !== "Done") mark(last, "Stopped");
  say("Stopped."); end();
}

$("send").onclick = send; $("stop").onclick = stop;
$("again").onclick = () => { reset(); $("send").focus({ preventScroll: true }); };
$("ask").onclick = e => {
  const b = e.target.closest("button");
  if (!b || b.getAttribute("aria-disabled")) return;
  for (const o of $("ask").querySelectorAll("button")) o.setAttribute("aria-disabled", "true");
  answer(b.dataset.answer);
};
reset();

for (const box of document.querySelectorAll(".code")) {
  const b = document.createElement("button"); name = box.classList.contains("prompt") ? "Copy prompt" : "Copy commands"; b.type = "button"; b.textContent = name;
  b.onclick = async () => {
    try { await navigator.clipboard.writeText(box.querySelector("code").textContent); b.textContent = "Copied"; }
    catch { getSelection().selectAllChildren(box.querySelector("code")); b.textContent = "Selected. Press Command-C"; }
    setTimeout(() => { b.textContent = name; }, 2500);
  };
  b.setAttribute("aria-live", "polite"); box.append(b);
}
