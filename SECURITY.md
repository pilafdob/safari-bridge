# Security policy

Cablespan lets an AI act in a browser where you're signed in, so security reports are very welcome. Only the newest version gets fixes.

## Report a problem

Please **don't open a public issue**. On GitHub, open this repository's **Security** tab and choose **Report a vulnerability**. Include the versions of Cablespan, macOS and Safari, what an attacker could do, and the steps or a small test page. Remove personal data first.

You can expect an answer within a week. The report is published once a fixed version is out, with credit if you like.

## What counts

- Claude reading or using a tab, site or private window it shouldn't
- A web page changing Cablespan's rules, or answering a question meant for you
- Password, one-time code or card fields being read, filled in or shown in a screenshot
- Another program getting past the signature checks, or an update from someone else being installed
- Page content ending up on the disk or in the activity list

## Known and accepted

- Any program running under your Mac account can start the helper, as with every local tool of this kind. The rules, Stop and the tab list still apply.
- Page code you allowed can see everything on that page.
- Claude itself can be misled by a page. The rules limit what that can lead to. They can't make Claude immune.

More in [docs/architecture.md](docs/architecture.md).
