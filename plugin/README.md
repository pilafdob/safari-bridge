# Cablespan for Claude and Codex

Lets Claude or Codex read and act in your own signed-in Safari on a Mac: read pages, fill in forms, click, take screenshots and arrange windows. You decide which tabs and sites it may use, and you can stop it at any time.

## What you need

- macOS 27.3 or later, with Safari
- The Cablespan app in your Applications folder. This plugin holds only instructions and the address of a small program inside that app. Without the app, the tools don't start.

## Set up

1. Open Cablespan and follow its three steps.
2. In Cablespan's settings, under **Skill**, press Install for Claude Code, or for ChatGPT and Codex. Then restart that app.
3. Ask something like "read the page I shared in Safari".

## Claude's desktop chat

The plugin is for Claude Code. For the desktop chat, open Settings > Developer > Edit Config in Claude, add this under `mcpServers` and restart Claude:

```json
"cablespan": { "command": "/Applications/Cablespan.app/Contents/Helpers/safari-bridge", "args": [] }
```

## Privacy

The assistant sees only its own tabs and those you share. Passwords, one-time codes and card fields are never read. There is no telemetry. Page content goes to the assistant you use, so to Anthropic or OpenAI, and nowhere else. Claude Code and Codex keep their own transcripts of chats, which can include page text.

Cablespan is an independent project. It isn't made, approved or supported by Anthropic, OpenAI or Apple. Claude is a trademark of Anthropic. Codex is a product of OpenAI. Safari and Mac are trademarks of Apple Inc., registered in the U.S. and other countries and regions.
