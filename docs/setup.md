# Setup

The app is called Cablespan. Get `Cablespan.app` into Applications: `scripts/build.sh && scripts/install.sh` builds and installs it. Then:

1. In Safari's settings, turn on **Cablespan** in the profile Claude should use. Any profile works, and Claude uses its logins.
2. In that profile, click the Cablespan button in the toolbar. On the settings page it opens, choose **Let Claude work in this profile**. From then on the button opens the chat sidebar, and the gear there opens settings. To switch, do the same in another profile.
3. If the settings page says Safari doesn't allow every website yet, click **Allow websites…**, or allow it in Safari's extension settings. Your own site rules still apply.

Check it with the test site:

```bash
python3 -I Tests/safari.py --share
```

## Connect Claude

| Where | How |
|---|---|
| Claude Code, or ChatGPT and Codex | Cablespan's settings, under **Skill**. Restart the app afterwards |
| Claude Code, by hand | `claude plugin marketplace add <this folder or pilafdob/cablespan>`, then `claude plugin install cablespan@cablespan`. Brings the tools and a skill |
| Claude desktop, chat | An entry under `mcpServers` in Claude's config file (Settings > Developer > Edit Config), shown in [plugin/README.md](../plugin/README.md). Restart Claude afterwards |

The chat can't use plugins, so the helper itself sends short instructions (`Tools.guide`) to every client. Keep them in line with `plugin/skills/cablespan/SKILL.md`.

`scripts/install.sh` quits the running app and opens the new one. That clears the chat in the sidebar. The helper refuses a running copy that no longer matches its files.
