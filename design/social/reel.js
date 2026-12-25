// Runs inside the website for the reel: lays the demo out for a tall screen and presses its buttons on a fixed timetable.
const style = document.createElement("style");
style.textContent = `
  html { font-size: 16.5px } *, ::before, ::after { transition: none !important; caret-color: transparent }
  body { width: 540px; height: 960px; overflow: hidden; background: #d9e2e5 }
  body > :not(main, #tap, #title, #end), main > :not(.hero), .hero > :not(.demo), .check { display: none !important }
  :focus-visible { outline: none !important }
  .hero { margin: 0; width: 100% } .demo { position: absolute; left: 24px; top: 158px; width: 492px; gap: 10px }
  .page { padding: 8px 14px 14px } .working { left: auto; right: 14px; bottom: 15px; transform: none } .page h2 { font-size: 22px } .page h3 { margin: 8px 0 3px } .bar { min-height: 36px }
  .cabins { gap: 5px } .cabins b, .cabins span { margin-right: 7px } .cabins div { padding: 4px 8px; font-size: 13.5px; white-space: nowrap }
  .form { gap: 6px 14px } .book { margin-top: 10px; padding: 6px 14px } .sidebar { height: 304px } .log { flex: 1; height: 0; min-height: 0; padding-top: 10px }
  .buttons { display: flex } .buttons :first-child { margin-right: auto } .buttons [data-answer=chat] { order: 0 } #draft.quiet { display: none }
  .composer { margin-bottom: 12px; padding: 10px 12px }
  #title { position: absolute; left: 24px; top: 70px; width: 492px; font: 700 34px/1 var(--head); height: 76px; display: flex; align-items: end }
  #tap { position: absolute; width: 46px; height: 46px; margin: -23px; border-radius: 50%; background: #12323e66; border: 3px solid #12323e }
  #end { position: absolute; inset: 0; background: #12323e; color: #e8eff1; padding: 330px 40px 0 }
  #end img { width: 92px; border-radius: 20px } #end h2 { font-size: 60px; margin: 18px 0 14px } #end p { font-size: 23px; line-height: 1.45 }`;
document.head.append(style);
document.body.insertAdjacentHTML("beforeend", `<div id="title"></div><div id="tap" hidden></div><div id="end" hidden><img src="media/logo.svg"><h2>Cablespan</h2><p>Claude in your own Safari. Free, open source and unofficial.</p></div>`);
await Promise.all([...document.images].map(i => i.decode().catch(() => 0)));
const byAnswer = a => document.querySelector(`[data-answer="${a}"]`);
const presses = [[1600, () => $("send")], [6300, () => byAnswer("once")], [9400, () => byAnswer("chat")]];
const titles = [[0, "Ask about the page in front of you"], [4100, "Claude asks before it acts"], [7100, "Allow it once or for this chat"], [11600, "Sending it is up to you"]];
let done = 0;
window.film = async t => {
  while (window.advance(t)) await null, await null, await null;
  for (; done < presses.length && presses[done][0] <= t; done++) { presses[done][1]().click(); await null; }
  $("title").textContent = titles.findLast(x => x[0] <= t)[1];
  const press = presses.find(p => t >= p[0] - 550 && t < p[0]);  // the finger is there before the press, then goes
  $("tap").hidden = !press;
  if (press) { const r = press[1]().getBoundingClientRect(), down = t > press[0] - 160; $("tap").style.cssText = `left:${r.x + r.width / 2}px;top:${r.y + r.height / 2}px;transform:scale(${down ? .8 : 1})`; }
  $("end").hidden = t < 14600;
  return document.body.innerHTML + $("log").scrollTop;
};
