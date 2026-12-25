# Versions, updates and releases

## Two versions, one app

| | Public | Personal |
|---|---|---|
| Name | Cablespan | Cablespan |
| Logo in toolbar and sidebar | the bridge | `personal/logo.png`, never committed |
| Logo in Safari's settings, app icon | the bridge | the bridge |
| Sidebar look | grey accent, system font | clay, serif answers |
| Build | `scripts/build.sh public` | `scripts/build.sh personal` |

"Safari Bridge" was the working name. It lives on in the repository, file names and identifiers (`org.safaribridge.app`). Changing the identifier would lose everyone's settings.

## Updates

The app asks GitHub for the newest release once a day (can be turned off in settings) and on **Check for updates**. It installs only when the user clicks.

1. It asks `api.github.com` without signing in. While the repository is private that gives a 404, and only a personal copy then tries the user's own `gh` program.
2. The download has to be signed by the same team with the app's identifier, be the version it claims, and be newer. Otherwise nothing changes.
3. A personal copy puts its logo back and signs the result again with the user's Apple Development certificate, so the Claude logo is never uploaded.
4. The two copies are swapped in one step and the app restarts. That clears the sidebar's chat.

This is the app's only own network request. It sends nothing about the user beyond what any web request shows. `Tests/update.sh` checks steps 2 and 3. **Not tested yet: a real GitHub release.**

## Publish a release

1. Raise `Version.current` in `Sources/BridgeCore/Version.swift` and `version` in `plugin/.claude-plugin/plugin.json`.
2. Run `scripts/check.sh`, commit and push.
3. `scripts/release.sh --publish` builds the public version, refuses one with a personal logo, and creates the release.

## The GitHub page

| | |
|---|---|
| Description | Claude in the Safari you already use: a sidebar and tools that ask before they act. Unofficial. |
| Topics | `safari`, `safari-extension`, `macos`, `claude`, `claude-code`, `mcp`, `mcp-server`, `browser-automation`, `ai-assistant`, `sidebar` |
| Social preview | `assets/social-preview.png`, uploaded by hand under Settings > General |

Redraw the pictures after changing the sidebar: `Tests/sidebar/run.sh && swift scripts/pictures.swift`. The scene is `design/readme/scene.html`.

### Website and posts

The website is `site/`, and its design notes are in `website.md`. Once the repository is public: Settings > Pages > Source: GitHub Actions, then run the "Website" workflow by hand. Put https://pilafdob.github.io/safari-bridge/ in the repository's Website field. Update the site's version and install steps when the first download exists, and only then post what is in `site/social/`.

## Before going public

Checked on 2026-12-25 against [Anthropic's legal page](https://code.claude.com/docs/en/legal-and-compliance), [its trademark rules](https://www.anthropic.com/legal/trademark-guidelines), [the Agent SDK's branding rules](https://code.claude.com/docs/en/agent-sdk/overview) and [Apple's rules](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html). This isn't legal advice.

Done: a name without "Safari" or "Claude", own logo and look, a notice in the app, settings and README that the project is independent, MIT license.

### What Anthropic's pages say (read again on 2026-12-25)

| Question | Answer |
|---|---|
| Publishing the plugin and its tools on GitHub | Fine. A marketplace in a repository needs no approval |
| Listing it in Claude's plugin directory | Possible, but reviewed. Needs a paid claude.ai plan to submit, a privacy policy, a support contact, three examples and a test account. Nothing found about browser control or about plugins that need a separate app, so expect questions |
| Saying "runs Claude Code" in plain text | Allowed. "Claude" in the product's name, and Anthropic's logos, need written permission |
| The sidebar with a Claude **API key** sign-in | The clearly supported way: developers "should use API key authentication" |
| The sidebar with a **Pro or Max plan** | **Not settled.** For: users may sign in to "the unmodified Claude Code binary with their own Claude subscription", which is what happens here. Against: developers may not offer Claude.ai login in their apps or route requests through users' plans |
| Whether starting the user's own copy counts as "running Claude Code in your products" (which needs the Commercial Terms) | **Not settled.** The page says to contact sales about such cases |

Sources: [legal page](https://code.claude.com/docs/en/legal-and-compliance), [plugin checklist](https://claude.com/docs/plugins/pre-submission-checklist.md), [directory policy](https://support.claude.com/en/articles/13145358), [third-party tools](https://support.claude.com/en/articles/13189465).

What the sidebar already does right: it never shows a login, never reads the sign-in, doesn't change or bundle Claude Code, and costs nothing.

### Still open

- **The sidebar and paid plans.** Anthropic can't be asked (user, 2026-12-25), so the public version takes the clear route: the README and website name the API account as the recommended sign-in, and nothing advertises the sidebar for Pro or Max plans. The risk that remains: Anthropic could object to people using it with a plan.
- **The certificate.** Apple Development signing is for the maker's own Macs. Downloads for others need a paid Developer ID and notarization.
- **The name.** A quick search on 2026-12-25 found no product called Cablespan. That isn't a trademark search.
- `.claude/skills` holds other people's skills with their licenses. The app doesn't need them.

The first commit holds the Claude logo in `Extension/icon.png`. The user decided on 2026-12-25 that this is fine.
