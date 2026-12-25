# How it fits together

```
Claude ── stdio ── safari-bridge ── socket ── Cablespan.app ── Safari ── extension
                   (helper)                   (decides everything)            (button, settings page)
```

One app holds everything: `Cablespan.app` contains the extension (`Contents/PlugIns`) and the helper (`Contents/Helpers`). There is no menu bar icon.

| Where | What the user does there |
|---|---|
| Toolbar button in Safari | opens or closes the chat sidebar. Until Claude uses this profile, it opens settings |
| Sidebar | chat with Claude, or Codex if chosen in the settings, who sees the open tabs there, approve or stop its actions. The gear opens settings. See [sidebar.md](sidebar.md) |
| Settings page in the extension | Stop, choose the profile, share the tab they came from, site rules, ask on new sites, activity log |
| App window | setup steps, quit. Only shown when the user opens the app |
| Approval window | For code and uploads it shows the exact code or file paths. Deny, Allow Once, Always Allow. No answer in 2 minutes counts as Deny |

The app has to keep running in the background. Safari ends the extension's native part after each message, so it can't wait for Claude, show a Mac prompt or send a command to the extension's JavaScript. The helper opens the app when Claude needs it.

Decided by the user on 2026-12-25: no menu bar icon, settings in the extension, and real macOS input ("computer use") as an option once Phases 1 and 2 work. The toolbar button opens the chat sidebar, whose gear opens settings. Also, Claude's window has no start page.

**The user picks which Safari profile Claude works in, and there is no tab group** (user's decision, 2026-12-25; it replaces the tab group in `AGENTS.md`). Any profile works, and Claude uses its logins. The orange border on the page shows where Claude is working.

- Extensions have no tab group API, and Safari's AppleScript dictionary (27.4) knows only windows and tabs.
- Pressing Safari's own menu works only with System & App Protection Override, which reaches every Safari window. The user doesn't want it.
- Sharing works only for tabs in the chosen profile.

The logo is our own bridge, drawn from `design/logo.svg`.

### Windows

`safari_windows` (`WindowTools.swift`) lists, opens, arranges, sizes, minimises and closes windows, and moves tabs between them. Claude in Chrome has no such tool.

- The sidebar may arrange the user's windows, because it already sees their tabs. Other clients only get windows that hold nothing but Claude's own tabs.
- Claude only closes windows whose tabs it opened itself. Private windows are left out.
- Tested in Safari 27.4: `tabs.move` between windows keeps the tab's ID. The code still copes with a new ID.

## One tool call

1. The helper connects to the socket, checks the app's signature and sends `{tool, args}`.
2. The app checks the helper's signature. `BridgeService` checks Stop, the profile, tab ownership and `PolicyEngine`, and asks the user if a rule says so.
3. The app sends the command with `SFSafariApplication.dispatchMessage`. It names a profile, a run and an expiry time, and runs once.
4. The extension checks tab ownership again, acts, and sends the result through its native handler to the same socket.
5. After navigating or clicking, the final address is checked again before anything about it is reported.

### On the page

- **Embedded pages** are used only if the user's rules already allow their site. Others are left out of text and hidden in screenshots, and never cause a question.
- **Every page is checked twice:** the app names the site it allowed for each page, and the script refuses if the page has moved since.
- **Links meant for a new tab** go back to the app, which checks the address and opens it as Claude's own tab. Nothing opened by a page is adopted.
- **Password, one-time code and card fields** are never read, filled or shown in a screenshot, even after the page's own "Show password" button.
- **Screenshots** can only show the tab in front. Claude's own tab is brought to the front of its window. The user's shared tab never is, and the picture is thrown away if the user switches tabs meanwhile.
- **Who is asking.** Codex and ChatGPT name themselves when they connect, and the helper passes on "codex" or "claude". The app uses it only for the words in questions and on the page. A program could lie about it, so it never decides what is allowed.
- **"Claude is working here"** shows on the page for 6 seconds after each action.

### Code, uploads and developer tools

- **`javascript_tool` asks on the Mac first, on every site**, showing the code and warning that code can reach password fields. "Always Allow Code Here" covers that exact site, not its subdomains. The settings page can take it back.
- **The yes counts only for the site shown.** The code starts by checking the page's address. The app first confirms that the code is one complete function body, so it can't close that function and run past the check.
- **`file_upload` asks every time** and never offers to remember. Hidden files, hidden folders and Library folders (except iCloud Drive and other cloud storage) are refused. A file is opened only after the yes, and refused if its path has been swapped for a link meanwhile. 10 MB at most. Files attached to the sidebar's chat follow the same question, see [sidebar.md](sidebar.md#attachments). So do files in an attached folder.
- **Drop areas:** if the element isn't a file field, the script drops the files on it, but only if the page accepts the drag.
- **Console recording** adds a fixed script to the page itself, only in tabs where Claude asked for it. The page can notice it or fake messages.
- **Network requests** come from the browser's own timing list, without changing the page. Values that look like logins are replaced with REDACTED.

Each connection carries one request and its answer. If Claude cancels or quits, the connection closes and the request, including an open question, is cancelled.

## Who may connect

The socket is `bridge.sock` in the app group folder `<team>.org.safaribridge`, which macOS keeps other programs out of.

| Check | How |
|---|---|
| App checks extension and helper | Audit token, then a full signature check: Apple-issued certificate, our team, exact identifier |
| Helper checks app | The same |
| Extension checks app | Weaker: signed identifier and app group as reported by the kernel. Safari's sandbox can't read the app's files, which the full check needs. It can't confirm the team, so it relies on macOS protecting the folder |

The team is read from the program's own signature, so people building their own copy change no code. Roles never mix: only the extension can report the user's clicks, only the helper can call tools.

## Known limits

- **Any program running as the user can start the helper** and call tools, as with every stdio MCP server. The policy, Stop and tab list still apply.
- A program with Full Disk Access can get into the app group folder. It could already read Safari's own data.
- After an extension reload or a Safari restart, Claude loses its tabs and starts again with `tabs_create`. This is on purpose: old tab IDs could point at private tabs. An idle extension that Safari stops and starts again keeps them.
- Google Docs draws its text as a picture, so `get_page_text` returns only its menus. Screenshots show the text.
- Clicks and keys are simulated. Sites that insist on real input ignore them, and pages can't open pop-up windows from them.
- `read_network_requests` has no method, status, headers or content: Safari doesn't give them to extensions.
- `read_console_messages` can miss the first moments of a page, and leaves out Safari's own messages and embedded pages.
- Reading List and bookmarks aren't built. Safari has no extension API for them, and AppleScript can only add to the Reading List, for which the app would need permission to control Safari.
- Secret fields are recognised by type, `autocomplete` and words in their name or label, mostly English. A code field with none of these isn't recognised.

## What is stored

In the app group folder: `settings.json` (site rules, sites where code is always allowed, profile, Stop) and `activity.json` (last 1000 entries: time, site, action, outcome). Page content is never written to disk. Stop survives a restart. If the settings file is damaged, Claude stays stopped, because blocks may have been lost.
