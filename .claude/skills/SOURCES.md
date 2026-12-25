# Where these skills come from

Copied on 2026-12-25 and fixed at these commits, so they never update by themselves. Each folder keeps its license.

| Skill | Source | Commit | License |
|---|---|---|---|
| swift-concurrency-pro | github.com/twostraws/Swift-Concurrency-Agent-Skill | bee3f69ba17142da148d3c5406f148ed62592b69 | MIT |
| swift-testing-pro | github.com/twostraws/Swift-Testing-Agent-Skill | 2d6bba14a3c8bf3694f218b92fffe617c41ae43e | MIT |
| macos-spm-app-packaging | github.com/Dimillian/Skills | 05ba982bfeb0d77d3c97d4542b0ee15034d05f84 | MIT |
| safari-extension-control-workflow | github.com/gaelic-ghost/socket | ccbde05d2d542ce20d1645b425c75dc531b53721 | Apache-2.0 |
| macos-privacy-permissions-workflow | github.com/gaelic-ghost/socket | ccbde05d2d542ce20d1645b425c75dc531b53721 | Apache-2.0 |

Left out: the `agents/` folders, which hold settings for other tools.

Changed: in `macos-privacy-permissions-workflow`, the author's name now reads "the user", and one linked reference file is a real copy.

Before using `macos-spm-app-packaging/assets/templates/sign-and-notarize.sh`, change where it writes the App Store Connect key. It uses the fixed path `/tmp/app-store-connect-key.p8`.
