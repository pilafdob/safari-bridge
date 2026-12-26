<p align="center"><img src="design/logo.svg" alt="Cablespan logo: a suspension bridge with a compass" width="96" height="96"></p>

<h1 align="center">Cablespan</h1>

<p align="center">
  <strong>Claude or Codex in the Safari you already use: signed in and under your control.</strong><br>
  Ask about the page you have open, let it fill in forms and compare tabs,<br>
  and approve what it does before it happens.
</p>

<p align="center">
  <img alt="Version 0.4.0" src="https://img.shields.io/badge/version-0.4.0-orange">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="macOS 27.3 or later" src="https://img.shields.io/badge/macOS-27.3%2B-lightgrey">
  <img alt="Runs Claude Code or Codex" src="https://img.shields.io/badge/runs-Claude%20Code%20or%20Codex-555">
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> · <a href="#features">Features</a> · <a href="#you-stay-in-control">Control</a> · <a href="#how-it-works">How it works</a> · <a href="PRIVACY.md">Privacy</a>
</p>

<p align="center">
  <img src="assets/demo.gif" alt="Demo: the user asks which cabin is free and takes dogs. Claude reads the page, asks before filling in the form, and leaves the last click to the user" width="760">
</p>

### Why Cablespan?

- **Your own browser.** Claude or Codex works in your Safari, where you're already signed in. No second browser, no exported cookies.
- **It asks first.** In the sidebar, every click, key press and form field waits for your yes, unless you choose otherwise.
- **You see where it works.** An orange border marks the page it's using. Stop ends everything at once.
- **Private by design.** Passwords, one-time codes and card fields are never read. No telemetry, no Cablespan server, no open network port.

## Quick start

### Let your AI install it

Copy this into Claude Code, Codex or another AI that can run commands on your Mac. It asks before it installs anything, and you do the clicks in Safari yourself. An AI that only chats can still guide you through it.

```text
Install Cablespan on this Mac for me. It's a free, open-source app that lets Claude or Codex work in my own Safari: https://github.com/pilafdob/cablespan

Go step by step and tell me what you find:

1. Check that this Mac has Apple silicon, macOS 27.3 or later and Apple's Command Line Tools. If only the tools are missing, run "xcode-select --install" and wait until I've finished the installer.
2. Run "security find-identity -v -p codesigning" and look for an "Apple Development" certificate. If there is none, help me make one: I install Xcode from the App Store, add my Apple Account in its settings and create an Apple Development certificate there. Wait until I'm done.
3. Clone the repository into a new folder called cablespan, somewhere you're allowed to write. If I already have a copy, update that one. Read README.md, docs/setup.md, scripts/build.sh and scripts/install.sh. Tell me briefly what the two scripts do and ask if you may run them.
4. After my yes, run scripts/build.sh, then scripts/install.sh. Cablespan opens when it's installed.
5. Guide me through the three steps in Cablespan's window, one at a time. I click everything in Safari myself.
6. Check that Claude Code or Codex is installed and signed in, because the sidebar needs one of them. If I use Codex, tell me to choose it in Cablespan's settings.
7. Tell me how to install the skill from Cablespan's settings, in case I also want to use Safari from Claude Code, ChatGPT or Codex.

Don't use sudo, don't turn off any security setting on my Mac, and never ask for my passwords. If a step fails, show me the error and explain it before you try something else.
```

### Or do it yourself

1. **Get the app.** For now you build it yourself, which takes about a minute (see [Build](#build)). A ready-made download follows once it's notarized by Apple.
2. **Open Cablespan** and follow its three steps: turn on the extension, choose the Safari profile, allow websites.
3. **Click the bridge in Safari's toolbar** and ask something.

To use it from Claude Code, or from ChatGPT and Codex, install the skill in Cablespan's settings.

For Claude's desktop chat, see [plugin/README.md](plugin/README.md).

### What you need

- A Mac with Apple silicon and macOS 27.3 or later, with Safari.
- [Claude Code](https://code.claude.com/docs/en/overview), installed and signed in, for the sidebar. Cablespan starts your own copy and never sees your sign-in. Your use counts towards your Claude account, and its limits and prices apply. For other developers' apps, Anthropic recommends an API account over a Pro or Max plan. To use one, sign in with `claude auth login --console`.
- Or [Codex](https://learn.chatgpt.com/docs/codex), installed and signed in, if you choose it in the settings. The same applies: your own copy, your OpenAI account, its limits and prices.

Cablespan is free and open source.

## Features

### Claude or Codex

Choose in the settings who answers in the sidebar. Both see the same tabs, follow the same rules and ask you the same questions. Claude Code and the desktop chat work as before, whatever you choose.

### Ask about the page in front of you

The sidebar sits beside Safari and knows which tabs you have open. In full screen it floats over the page, and you can drag it.

<p align="center">
  <img src="assets/screenshots/01-chat.png" alt="The sidebar beside a booking page. Claude has found the right cabin and filled in the form, and leaves sending it to the user" width="760">
</p>

### Approve each step

Choose **Ask before acting** or **Act without asking**. Page code and file uploads are different: your Mac asks every time, unless you always allow code or uploads on that site. The two are separate, and you can take either back in the settings.

<p align="center">
  <img src="assets/screenshots/02-approve.png" alt="Claude wants to set the Cabin field to Pine Cabin. Buttons: Deny, Allow for this chat, Allow once" width="760">
</p>

### Attach files

Add a picture, PDF, text file or Word document to your message, or paste a screenshot. Claude can search for what it shows, compare it with a page, or put it on a website. Your Mac asks before each upload, unless you always allow uploads on that site.

You can also attach a whole folder. Claude then finds the right file itself, by name or by what's inside. It can only look in that folder, only until the chat ends, and never at hidden files.

### Put things side by side

Claude can open, move, resize and tidy up windows, and move tabs between them. It only closes windows that hold nothing but its own tabs.

Several agents can work at once. Each Claude Code or Codex session gets its own window and doesn't see the tabs of the others.

<p align="center">
  <img src="assets/screenshots/03-windows.png" alt="Two pages side by side, with Claude's comparison in the sidebar" width="760">
</p>

<sub>In these pictures the sidebar is the real one. The browser window, the websites and the answers are made up.</sub>

### Things to try

- "Summarise this page and list the open questions."
- "Compare the two tabs I have open and put them side by side."
- "Fill in this form with my details from the other tab, but don't send it."
- "Where can I buy the lamp in this photo?"
- "Find my newest invoice from March in this folder and upload it here."
- "Attach my CV to this application, but don't send it."
- "This page looks broken. Check the console and the failed requests."

### Tools for Claude and Codex

| For | Tools |
|---|---|
| Tabs and windows | `tabs_context`, `tabs_create`, `tabs_close`, `navigate`, `safari_windows`, `resize_window` |
| Reading | `get_page_text`, `read_page`, `find`, screenshots through `computer` |
| Acting | `computer` (click, type, scroll, drag), `form_input`, `file_upload` |
| Attached folders (sidebar only) | `attached_folder` |
| Developing | `javascript_tool`, `read_console_messages`, `read_network_requests` |

## You stay in control

<p align="center">
  <img src="assets/screenshots/04-settings.png" alt="The settings page: Stop Claude, share a tab, site rules set to allow, ask or block, and the activity list" width="620">
</p>

| | |
|---|---|
| **The sidebar** | sees the tabs you have open, except private windows and blocked sites |
| **Claude Code, Claude's desktop chat, ChatGPT and Codex** | see only their own tabs and the ones you share |
| **Blocked sites** | refused everywhere, also when a link or redirect leads there |
| **Passwords, one-time codes, card fields** | never read, filled in or shown in screenshots |
| **Page code** | your Mac shows you the code and asks. Code can reach password fields, and the question says so |
| **History, cookies, private windows** | not supported at all |
| **Activity list** | time, site and action. Never what was on the page |

**Web pages can try to trick an AI.** Claude and Codex are told to treat page text as information, not as orders, and Cablespan's rules can't be changed by a page. Still, watch what they do on important sites, and block the ones they should never touch.

## How it works

```
Claude or Codex ── small helper ── Cablespan.app ── Safari extension ── the page
                                   rules, questions,
                                   Stop, activity list
```

- **The app decides.** Every request passes one set of rules in the app. The extension checks again before it touches a tab.
- **Nothing runs on your pages until the AI needs one.** There are no permanent page scripts.
- **No network port.** The parts talk through a private file on your Mac and check each other's signature.
- **Updates come from GitHub releases.** The app looks once a day, which you can turn off. It shows what's new and installs only when you click. If you agree, it also updates the Cablespan skill where you installed it.

More in [docs/architecture.md](docs/architecture.md).

### Known limits

- Clicks and keys are simulated. A few sites ignore them.
- Google Docs draws its text as a picture, so Claude reads it from screenshots.
- Safari doesn't let extensions manage tab groups.

## Build

You need Apple's Command Line Tools, not Xcode's full app, and an Apple Development certificate in your keychain.

```sh
scripts/build.sh       # builds and signs the app
scripts/install.sh     # puts it in Applications and opens it
scripts/check.sh              # runs all tests that need no Safari
```

See [docs/testing.md](docs/testing.md) and [docs/releases.md](docs/releases.md).

## Help and security

Something broken? [Open an issue](https://github.com/pilafdob/cablespan/issues). Found a security problem? Please report it privately, as described in [SECURITY.md](SECURITY.md).

## Licence and credits

Cablespan is [MIT licensed](LICENSE). [claude-for-safari](https://github.com/SDLLL/claude-for-safari) and [MCPSafari](https://github.com/Epistates/MCPSafari) (both MIT) showed what's possible with Safari and gave us ideas. No code was copied from them.

Cablespan is an independent project. It isn't made, approved or supported by Anthropic, OpenAI or Apple. Claude is a trademark of Anthropic. Codex is a product of OpenAI. Safari and Mac are trademarks of Apple Inc., registered in the U.S. and other countries and regions.
