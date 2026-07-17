# building-macos-apps

A [Claude Code](https://claude.com/claude-code) skill for building macOS apps
from the command line — no Xcode GUI.

Battle-tested facts that contradict common knowledge, verified empirically
while building [PhotoWidget](https://github.com/Vatsal057/PhotoWidget):

- Code signing + App Groups (why ad-hoc signing fails, why `group.*` ids
  break widget extensions, team-prefixed group ids)
- The WidgetKit iteration loop (stale chronod caches, `CHSErrorDomain 1103`,
  blank widget renders from file-backed images)
- Distribution reality (Gatekeeper, notarization, device-locked
  provisioning profiles)
- CI builds on GitHub Actions runners without a signing cert
- A common-errors table mapping exact error strings to fixes

## Install

```bash
git clone https://github.com/Vatsal057/building-macos-apps \
  ~/.claude/skills/building-macos-apps
```

Claude Code picks it up automatically — it triggers on macOS build/sign/
package work and on the error messages listed in the skill's description.

## Contents

- [SKILL.md](SKILL.md) — the skill itself
- [templates/driver.sh](templates/driver.sh) — copy-in build/run/screenshot/dmg
  driver for any macOS app (fill in `APP_NAME`/`EXT_NAME`)
- [templates/gen_project.rb](templates/gen_project.rb) — `.xcodeproj` generator
  (project file stays disposable, config lives in git)
