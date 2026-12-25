# Privacy notice

Effective date: December 25, 2026

Cablespan is a free, open-source Mac app that runs on your computer. **Its developer doesn't collect, receive, store or sell any data about you.** There is no Cablespan account, no server, no telemetry and no advertising.

## What leaves your Mac

- **To Anthropic, through Claude.** When you ask Claude something, it receives your message and what it reads to answer: page text, page structure, screenshots, and the titles and addresses of tabs it may see. This goes through your own Claude Code or Claude app, under your account and [Anthropic's terms](https://www.anthropic.com/legal). What Anthropic keeps, and for how long, depends on your account and its settings.
- **To GitHub, when looking for updates.** Once a day, and when you click **Check for updates**, the app asks GitHub for the newest version. GitHub sees your internet address, as with any visit. You can turn off the daily check in the settings.
- **To websites.** What Claude does on a page, such as sending a form, reaches that website as if you had done it.

## What Claude can see

- The sidebar sees the tabs you have open, except private windows and sites you blocked.
- Claude Code and the Claude desktop app see only the tabs Claude opened and those you share.
- Password, one-time code and card fields are never read. They're recognised by their type and name, so an unusually built field could be missed.
- If you allow page code on a site, that code can see everything on the page.

## What stays on your Mac

- **Settings:** site rules, the chosen Safari profile, and whether Claude is stopped.
- **Activity list:** time, site, action and outcome of the last 1000 actions. Never page content or full addresses. You can clear it in the settings.
- **Sidebar chats** are kept in memory only and are gone when you start a new chat or quit the app.
- **Claude Code and the Claude app keep their own chat history** when you use Cablespan from them. It can include text from pages. Their settings control that.

Your Claude sign-in stays with Claude Code. Cablespan never reads it.

## Your choices

Block sites, share single tabs only, stop Claude at any time, or turn off the extension in Safari. To remove everything, delete the app and the folder ending in `org.safaribridge` in `~/Library/Group Containers`.

## Contact

Questions: [open an issue](https://github.com/pilafdob/safari-bridge/issues). Security problems: see [SECURITY.md](SECURITY.md).
