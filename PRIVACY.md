# Privacy notice

Effective date: December 25, 2026

Cablespan is a free, open-source Mac app that runs on your computer. **Its developer doesn't collect, receive, store or sell any data about you.** There is no Cablespan account, no server, no telemetry and no advertising.

## What leaves your Mac

- **To Anthropic, through Claude.** When you ask Claude something, it receives your message, the files you attach to it, the location of a folder you attach and the names and contents of files Claude looks at in it, and what it reads to answer: page text, page structure, screenshots, and the titles and addresses of tabs it may see. This goes through your own Claude Code or Claude app, under your account and [Anthropic's terms](https://www.anthropic.com/legal). What Anthropic keeps, and for how long, depends on your account and its settings.
- **To OpenAI instead, if you choose Codex for the sidebar.** The same things then go through your own Codex, under your account and [OpenAI's terms](https://openai.com/policies/). The same goes for ChatGPT and Codex if you install the skill there and they use Safari. Otherwise nothing goes to OpenAI.
- **To GitHub, when looking for updates.** Once a day, and when you click **Check for updates**, the app asks GitHub for the newest version. GitHub sees your internet address, as with any visit. You can turn off the daily check in the settings.
- **To websites.** What Claude does on a page, such as sending a form, reaches that website as if you had done it. An uploaded file arrives as it is, including hidden details such as where a photo was taken. Your Mac asks before each upload, unless you always allow uploads on that site.

## What Claude can see

This also applies to Codex in the sidebar.

- The sidebar sees the tabs you have open, except private windows and sites you blocked.
- Claude Code, the Claude desktop app, ChatGPT and Codex see only the tabs Claude opened and those you share.
- Password, one-time code and card fields are never read. They're recognised by their type and name, so an unusually built field could be missed.
- If you allow page code on a site, that code can see everything on the page.

## What stays on your Mac

- **Settings:** site rules, who answers in the sidebar, the chosen Safari profile, and whether Claude is stopped.
- **Activity list:** time, site, action and outcome of the last 1000 actions. Never page content or full addresses. You can clear it in the settings.
- **Sidebar chats and attached files** are kept in memory only, with Claude and with Codex, and are gone when you start a new chat or quit the app. Claude's access to an attached folder ends then too. Cablespan never changes your files.
- **Claude Code, the Claude app, ChatGPT and Codex keep their own chat history** when you use Cablespan from them. It can include text from pages. Their settings control that.

Your Claude sign-in stays with Claude Code, and your OpenAI sign-in with Codex. Cablespan never reads them. For Codex it makes a link to the sign-in file, so that Codex finds it while your other Codex files stay out of the chat.

## Your choices

Block sites, share single tabs only, stop Claude at any time, or turn off the extension in Safari. To remove everything, delete the app and the folder ending in `org.safaribridge` in `~/Library/Group Containers`.

## Contact

Questions: [open an issue](https://github.com/pilafdob/cablespan/issues). Security problems: see [SECURITY.md](SECURITY.md).
