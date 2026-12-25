# Cablespan for Claude

Lets Claude read and act in your own signed-in Safari on a Mac: read pages, fill in forms, click, take screenshots and arrange windows. You decide which tabs and sites it may use, and you can stop it at any time.

## What you need

- macOS 27.3 or later, with Safari
- The Cablespan app in your Applications folder. This plugin holds only instructions and the address of a small program inside that app. Without the app, the tools don't start.

## Set up

1. Open Cablespan and follow its three steps.
2. Install this plugin, then restart Claude Code:

   ```
   /plugin install cablespan --marketplace pilafdob/safari-bridge
   ```
3. Ask something like "read the page I shared in Safari".

## Claude's desktop chat

Plugins are for Claude Code. For the chat, open Settings > Developer > Edit Config in Claude, add this under `mcpServers` and restart Claude:

```json
"cablespan": { "command": "/Applications/Cablespan.app/Contents/Helpers/safari-bridge", "args": [] }
```

## Privacy

Claude sees only its own tabs and those you share. Passwords, one-time codes and card fields are never read. There is no telemetry. Page content goes to Claude and nowhere else. Claude Code keeps its own transcripts of chats, which can include page text.

Cablespan is an independent project. It isn't made, approved or supported by Anthropic or Apple. Claude is a trademark of Anthropic. Safari and Mac are trademarks of Apple Inc., registered in the U.S. and other countries and regions.
