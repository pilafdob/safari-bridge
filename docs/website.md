# Website and social posts

`site/` is plain HTML, CSS and JavaScript with no build step. `design/social/render.swift` draws its pictures and the posts in `site/social/`. The site goes live only when someone runs `.github/workflows/pages.yml` by hand, which needs a public repository with GitHub Pages switched on.

## Rules against generic design

Sources read on 2026-12-25. `uxdesign.cc` refused the request, so nothing here comes from it.

| Rule | Source |
|---|---|
| No purple gradients, glows or gradient text. Also none of the defaults that replace them: cream with terracotta, near-black with one bright accent | [Capital & Compute](https://capitalandcompute.net/blog/fix-ai-slop-design/), [Supercharge](https://supercharge.design/blog/60-signs-of-ai-slop-in-ui-design) |
| No small labels above headings, badges, emoji, arrows on links or status dots that never change | [Supercharge](https://supercharge.design/blog/60-signs-of-ai-slop-in-ui-design), [Yage](https://yage.ai/share/llm-ui-smells-two-step-audit-en-20261212.md) |
| No row of identical cards. Sections differ in weight because their contents do | Supercharge, Capital & Compute |
| Show the product, and take each choice from it. Banning one default only brings the next | Capital & Compute, Yage |
| No number, quote or user without a source. Every claim is in the README, `PRIVACY.md` or `docs/` | Capital & Compute |
| Plain words. No "not X but Y", dashes as glue, or lists of three for rhythm | [Wikipedia](https://en.wikipedia.org/wiki/Wikipedia:Signs_of_AI_writing) |
| Hacker News forbids generated text, and Show HN wants something people can run | [Guidelines](https://news.ycombinator.com/newsguidelines.html), [Show HN](https://news.ycombinator.com/showhn.html) |

## Plan

**Colour.** Fog and deep water around a suspension bridge. Each colour has one job.

| Name | Light | Dark | Job |
|---|---|---|---|
| Fog | `#D9E2E5` | `#12323E` | Ground |
| Deck | `#EEF3F4` | `#1C4351` | Raised surfaces |
| Deep water | `#12323E` | `#E8EFF1` | Text, buttons |
| Cable | `#415E69` | `#A9C0C8` | Secondary text, the drawing |
| Signal orange | `#EE6D3B` | same | Only "Claude is working here", as in the app |

Contrast, computed from these values. The aim is 4.5:1 for all text, also where 3:1 would do.

| Pair | Light | Dark |
|---|---|---|
| Text on ground / deck | 10.3 / 12.1 | 11.6 / 9.2 |
| Secondary on ground / deck | 5.3 / 6.2 | 7.1 / 5.6 |
| "Claude is working here", `#1A1A1A` on orange | 5.7 | 5.7 |

**Type.** Fonts macOS and iOS already have, named in the CSS and never shipped or downloaded. DIN Alternate Bold, a road sign face, for headings: 56, 34 and 21 px. Avenir Next for text: 18 px, 16 px for notes. The demo's sidebar uses the system font, as the real one does. Sizes are in `rem`, so text can grow to 200%.

**Alignment.** Everything starts at one left edge. Lines of text stay under 65 characters.

```
Desktop                                     Phone
name                              GitHub    name      GitHub
Headline                                    Headline
one sentence: what to do here               one sentence
+------------------------+----------+       +------------+
| page                   | sidebar  |       | page       |
| fields fill in         | Deny     |       +------------+
| as you allow           | Allow    |       | sidebar    |
+------------------------+----------+       | Deny Allow |
what it is and its state                    +------------+
What Claude can see: a table                table
Bridge: five checks on five hangers         checks down one cable
two pages, wide          things to ask      picture, then list
What it can't do: running text              text
Install: 1 2 3                              steps
notice and links                            notice
```

**Principles.** The visitor does what a user does: allow or deny. The bridge shows the real order of checks. Limits get as much room as features. Motion only answers something the visitor did.

## Review of the plan

What a page for any other app would have had, and what replaced it:

- **Text left, screenshot right, two buttons.** The demo is the first screen and its Send button the only call to action. There is no download yet, so a large button would lead nowhere.
- **A bridge as background.** That is decoration. Now each hanger is one check, in the order the app makes them. Without the drawing, the list still reads correctly.
- **A dark band between light sections.** Removed. Dark is the reader's choice of appearance.
- **Orange buttons and links.** In the app, orange tells you where Claude is working, so buttons are deep water.
- **Four feature blocks.** Now a table, a drawing, a picture and running text.
- **One template for all posts.** Each post is built from its message: an approval card, a browser bar, two windows, a form with covered fields.

## After looking at it

Checked against the list of traits above and the Human Interface Guidelines on accessibility, colour, type, layout, dark mode, motion, writing and buttons.

| Found | Changed |
|---|---|
| Critical: at 200% text on a 360 px phone, the table and address bar pushed the page sideways | Both wrap now |
| High: on phones "Allow once" fell alone onto a second row | Deny and Allow once share a row at the same size, Allow for this chat sits below |
| High: commands were cut off on phones | They wrap |
| Medium: the hangers didn't meet the checks they stand for | Each one now leads down to its own check |
| Medium: the comparison was unreadable on phones | Phones get a picture of their own |
| One accessory too many: an orange ring around each field as it was filled in | Removed. The app has no such ring, and orange means one thing |

Phone controls are at least 44 px high.
