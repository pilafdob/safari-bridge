# Setup

Build once with `scripts/build.sh` and open `build/Safari Bridge.app`, then:

1. In Safari's settings, turn on **Safari Bridge** in the profile Claude should use. Any profile works, and Claude uses its logins.
2. In that profile, click the Claude logo in the toolbar. On the settings page it opens, choose **Let Claude work in this profile**. From then on the logo opens the chat sidebar, and the gear there opens settings. To switch, do the same in another profile.
3. If the settings page says Safari doesn't allow every website yet, click **Allow websites…**, or allow it in Safari's extension settings. Your own site rules still apply.

Check it with the test site:

```bash
python3 -I Tests/safari.py --share
```

Connect Claude Code:

```bash
claude mcp add --scope user safari-bridge -- "$PWD/build/Safari Bridge.app/Contents/Helpers/safari-bridge"
```

After building again, quit and reopen the app. The helper refuses a running copy that no longer matches its files.
