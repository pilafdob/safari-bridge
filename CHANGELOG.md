# Changelog

## 0.4.0

- **Several agents at once.** Each Claude Code or Codex session gets its own Safari window and sees only its own tabs and those you shared. Subagents of one session can each open a window too
- **Always allow uploads on a site.** When your Mac asks about an upload, you can choose Always Allow Uploads Here. It covers that exact site and is separate from the yes for code. Take it back in the settings under Uploads
- **Screenshots show dialogs in a covered window.** Safari pauses animations there, so dialogs that fade in were missing. Clicks there no longer get slower the longer the window is covered
- Clicks report which dialog is open afterwards
- `wait` can go on as soon as a text appears or disappears, or the address changes
- `find` also finds text in paragraphs, lists and tables, and `read_page` gives that text a ref
- A click in a text editor puts the cursor where it was clicked

## 0.3.0

- **Codex in the sidebar.** Choose Claude or Codex in the settings. Codex runs from your own installed and signed-in copy, under the same rules, questions and Stop as Claude. Changing it starts a new chat
- Codex gets none of its own tools, and your Codex instructions, skills and servers stay out of these chats
- **The skill for Claude Code, and for ChatGPT and Codex.** Install, update or remove it in the settings at any time. It comes with the app, so nothing is downloaded
- The logo inside the app, and in the toolbar, is an orange bridge. Safari painted the old one blue
- Questions from your Mac and the sign on the page name who is working
- There is one version of Cablespan now, with the bridge logo

## 0.2.0

- **Attachments in the sidebar.** Attach, paste or drop pictures, PDFs, text files and Word documents. Claude reads them, searches for what's in them, and can upload them to websites. Your Mac asks before each upload
- **Folders in the sidebar.** Attach a folder and Claude can search it, also inside files, read what it finds and upload it after you agree. It can't look anywhere else on your Mac
- Uploads also work on pages that only have an area to drop files on
- New settings page that shows at a glance whether Claude can work, with an activity list in plain words
- New update window that says what's new before you install it. If you agree, it updates the Cablespan skill in Claude Code too
- Claude sessions that are open during an update keep working from now on
- The repository is now called `cablespan`

## 0.1.0

First version.

- Chat sidebar beside Safari, which floats in full screen
- 15 tools for reading, clicking, typing, forms, screenshots, windows and developer work
- Rules per site, sharing single tabs, Stop, activity list
- Plugin for Claude Code and connector for Claude's desktop chat
- Updates from GitHub releases
