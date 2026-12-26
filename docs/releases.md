# Versions, updates and releases

## One version

There is one build, with the bridge logo everywhere. The user's private version with the Claude logo was dropped on 2026-12-25 at their request.

"Safari Bridge" was the working name. It lives on in file names and identifiers (`org.safaribridge.app`). Changing the identifier would lose everyone's settings.

## Updates

The app asks GitHub for the newest release once a day (can be turned off in settings) and on **Check for updates**. It installs only when the user clicks **Install and Restart** in the update window, which shows the release's notes first.

1. It asks `api.github.com` without signing in.
2. The download has to be signed by the same team with the app's identifier, be the version it claims, and be newer. Otherwise nothing changes.
3. The two copies are swapped in one step and the app restarts. That clears the sidebar's chat. Claude sessions that are open keep working: their helper notices that its file was replaced and hands over to the new one (from 0.2.0; sessions opened with 0.1.0 need a restart of Claude).
4. The new version says what changed (`Version.news`) and, if the user left that box ticked, updates the skill.

**The skill.** The app carries a copy of `plugin/` in `Contents/Resources/Skill`, and installs it from there into the user's Claude Code or Codex (`Skill.swift`). The user does that in the settings, where it can also be removed. The programs' own commands do the work (`plugin marketplace add`, `plugin install` or `plugin add`), after checking their makers' signatures. ChatGPT's app and Codex share `~/.codex`, so one install covers both. Ask Codex only about our own marketplace: its whole plugin list also asks OpenAI's online catalogue, which hung for minutes in a real account (0.177.4). `build/sidebar-test skill-install` does for real what the settings page's buttons do. The update window offers to update every place where the skill is older; without a yes it only offers a button. Claude's desktop chat needs nothing: its instructions are in the helper (`Tools.guide`). Keep the plugin's version equal to the app's; `scripts/check.sh` checks that.

This is the app's only own network request. It sends nothing about the user beyond what any web request shows. `Tests/update.sh` checks step 2. **Not tested yet: a real GitHub release.**

## Publish a release

1. Raise `Version.current` and rewrite `Version.news` in `Sources/BridgeCore/Version.swift`, describe the version in `CHANGELOG.md` (it becomes the release's notes), and raise `version` in `plugin/.claude-plugin/plugin.json`.
2. Run `scripts/check.sh`, commit and push.
3. `scripts/release.sh --publish` builds the app, checks its logo and creates the release.

**Until there is a Developer ID certificate, publish the source only** (as for 0.4.0), without step 3: the download would be blocked on other Macs and shows the name in the maker's certificate. Create the release with `gh release create` and no file. The app's daily check then stays quiet, and **Check for updates** says there is no usable download.

## The GitHub page

| | |
|---|---|
| Description | Claude in the Safari you already use: a sidebar and tools that ask before they act. Unofficial. |
| Topics | `safari`, `safari-extension`, `macos`, `claude`, `claude-code`, `mcp`, `mcp-server`, `browser-automation`, `ai-assistant`, `sidebar` |
| Social preview | `assets/social-preview.png`, uploaded by hand under Settings > General |

Redraw the pictures after changing the sidebar: `Tests/sidebar/run.sh && swift scripts/pictures.swift`. The scene is `design/readme/scene.html`.

### Website and posts

The website is `site/`, and its design notes are in `website.md`. Once the repository is public: Settings > Pages > Source: GitHub Actions, then run the "Website" workflow by hand. Put https://pilafdob.github.io/cablespan/ in the repository's Website field. Update the site's version and install steps when the first download exists, and only then post what is in `site/social/`.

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
