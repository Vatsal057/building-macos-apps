---
name: building-macos-apps
description: Use when creating, building, signing, running, or packaging a macOS app from the command line — SwiftUI apps, WidgetKit extensions, App Groups, xcodebuild/codesign errors ("entitlements require signing with a development certificate", sandbox-DENIED, CHSErrorDomain 1103), stale desktop widgets, blank widget renders, Gatekeeper/notarization questions, dmg releases, or macOS CI builds.
---

# Building macOS Apps (CLI-first)

Battle-tested facts for building macOS apps without the Xcode GUI. Several
contradict common knowledge — they were verified empirically.

## Bootstrapping a new app

Don't write build tooling from scratch. Prereq: `gem install xcodeproj`.
Copy the templates next to this skill and fill in the `EDIT ME` blocks:

- `templates/driver.sh` → `scripts/driver.sh` — build / run / shot / reload /
  stop / dist subcommands (set `APP_NAME`, `EXT_NAME`)
- `templates/gen_project.rb` → `scripts/gen_project.rb` — regenerates the
  `.xcodeproj` from source dirs (set `APP_NAME`, `EXT_NAME`, `PREFIX`;
  delete widget section if no extension)
- `templates/app.entitlements` → `<AppName>/<AppName>.entitlements` AND
  `<ExtName>/<ExtName>.entitlements` (set the App Group id or delete it)
- `templates/widget-Info.plist` → `<ExtName>/Info.plist`

Expected layout: `<AppName>/<AppName>App.swift` + `<AppName>.entitlements`;
widget: `<ExtName>/<ExtName>.swift` + `Info.plist` + `.entitlements`.
Gitignore `build/`, `dist/`, `scripts/shots/`, and `<AppName>.xcodeproj/`.

## Project setup

- Generate `.xcodeproj` from config: XcodeGen (`project.yml`) or a Ruby
  `xcodeproj` script. Treat the `.xcodeproj` as a build artifact — gitignore
  it, never hand-edit settings in Xcode.
- A widget extension needs a **checked-in Info.plist** with
  `NSExtensionPointIdentifier = com.apple.widgetkit-extension`, wired via
  `INFOPLIST_FILE`. Auto-generated Info.plists cannot express this.
- Widget bundle id must be prefixed by the app's bundle id
  (`com.you.app.widget`). Bundle ids must be unique to your team —
  `com.example.*` fails registration.

## Signing (verified the hard way)

- **App Group entitlements reject ad-hoc signing.** `CODE_SIGN_IDENTITY=-`
  fails at build: `"has entitlements that require signing with a development
  certificate"`. A real Apple Development cert (free Apple ID works) +
  `DEVELOPMENT_TEAM` + `-allowProvisioningUpdates` is mandatory. First build
  needs network (registers bundle ids, fetches profile).
- **App Group id must be TEAM-ID-prefixed on macOS** (`TEAMID.com.you.app`),
  NOT iOS-style `group.*`. Free-team provisioning profiles lack the app-group
  entitlement; `group.*` containers then get sandbox-DENIED reads inside the
  widget extension (stat succeeds, `Data(contentsOf:)` fails, maddening).
  Team-prefixed groups are implicitly authorized, no profile support needed.
- The group id is duplicated in source AND both `.entitlements` files —
  change all together or app writes where widget can't read.
- Find team id (OU field): `security find-identity -v -p codesigning`.
- Sign inside-out: appex first (with its entitlements), then the app. Never
  `--deep` for releases.
- Before distributing, delete `Contents/embedded.provisionprofile` from app
  and appex — development profiles are device-locked and break other Macs.
  Re-sign after stripping.
- **Plain apps (no App Groups, no extensions, e.g. swiftc builds): below
  Developer ID + notarization, the signing tier does NOT change what
  strangers see.** Verified on macOS 26 (Apple Silicon): quarantined ad-hoc
  and Apple-Development-signed apps get the *identical* "Not Opened / Apple
  could not verify…" dialog (only Move to Trash / Done), and both then offer
  **Open Anyway** under System Settings → Privacy & Security. Right-click →
  Open stopped bypassing Gatekeeper in macOS 15. On older macOS, ad-hoc apps
  reportedly showed a dead-end "damaged" dialog (fix: `xattr -cr`) while
  cert-signed apps got right-click → Open — version-dependent, unverified.
  So: ad-hoc is fine for plain apps; xcodebuild-provisioned dev builds must
  still have `embedded.provisionprofile` stripped + re-signed or they won't
  launch elsewhere at all. Auto-detect a Developer ID cert and fall back to
  ad-hoc, so the script upgrades itself when a paid cert appears.
- Ad-hoc signing cannot use `--timestamp` or notarization; add
  `--options runtime --timestamp` only on the real-cert path.
- **Never silently fall back when codesign fails** (`codesign … 2>/dev/null
  || codesign --sign - APP` without entitlements ships a bundle missing
  entitlements while printing success — runtime features die mysteriously).
  After signing: `codesign --verify --strict`, and grep
  `codesign -d --entitlements - --xml` for each entitlement the app needs.

## Build

```bash
xcodebuild -project App.xcodeproj -scheme App -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build \
  DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates build
```

Editor shows `@main cannot be used in a module that contains top-level code`
red squiggle when loose files have top-level `let`s — SourceKit noise;
xcodebuild compiles fine. Trust the build, not the squiggle.

## Widget iteration loop

- After rebuilding widget code, `widgetd`/`chronod` serve the stale cached
  appex — `killall chronod widgetd`. But killing them does NOT re-request
  timelines; only `WidgetCenter.shared.reloadAllTimelines()` from the app
  does. Call it in the app's `onAppear` so relaunching the app = refresh.
- chronod caches widget descriptors keyed by bundle version. Symptom:
  `CHSErrorDomain Code=1103 "Intent configuration is required"` +
  `(noIntent)` in logs, widget frozen. Fix: stamp `CURRENT_PROJECT_VERSION`
  with a timestamp on each project regen; widgets placed before a
  configuration-type change must be removed + re-added manually.
- **Timeline images must be memory-backed**: `NSImage(data:)`, never
  `NSImage(contentsOf:)`. File-backed images archive as file references that
  chronod can't read (no App Group entitlement) → blank widget. Downscale
  before embedding — timelines archive full bitmaps; cap entry count.
- Desktop widgets default to Monochrome accented style → plain `Image`
  renders as a solid tint block. Fix: `.widgetAccentedRenderingMode(.fullColor)`
  (`#available(macOS 15.0, *)`).
- Unified logging: use `/usr/bin/log` — `log` is a zsh builtin.
- Group container lives at `~/Library/Group Containers/<id>/`; the terminal
  often gets TCC `Operation not permitted` there — inspect via the app.
- `screencapture` silently fails without Screen Recording permission for the
  terminal. Capture a specific window by Quartz window id
  (`screencapture -l<id>`), not full-screen.

## Distribution

- dmg: stage dir with the `.app` + `ln -s /Applications` symlink, then
  `hdiutil create -volname App -srcfolder stage -format UDZO App.dmg`.
- Nothing short of notarization survives double-click on download. Verified
  on macOS 26: any non-notarized signature → "Not Opened" dialog, then
  System Settings → Privacy & Security → **Open Anyway** (once). macOS ≤ 14:
  right-click → Open. If an older Mac claims the app "is damaged":
  `xattr -cr /Applications/App.app`. Put these steps in the README, or
  users think the app is broken.
- `hdiutil create` still works but now prints a deprecation warning pointing
  at `diskutil image create` — cosmetic for now.
- Frictionless distribution requires the paid Developer Program: Developer ID
  cert + `--options runtime` (hardened runtime) + `xcrun notarytool submit
  --wait` + `xcrun stapler staple` (then `stapler validate`). One-time
  credential setup: `xcrun notarytool store-credentials <profile> --apple-id
  <email> --team-id <TEAMID> --password <app-specific-pw>`; probe for it in
  scripts with `xcrun notarytool history --keychain-profile <profile>` and
  skip notarization with a clear message when absent.
- Script gotcha: `grep` exits non-zero on no match — under `set -euo
  pipefail`, cert-detection greps kill the build. Append `|| true`.

## CI (GitHub Actions)

- Runners have no signing cert. `CODE_SIGNING_ALLOWED=NO` for xcodebuild,
  then manually `codesign --force --sign - --entitlements ...` (plain
  codesign accepts ad-hoc where xcodebuild refuses). Caveat: team-prefixed
  App Groups only work under a real team signature, so CI artifacts have
  broken group access — publish as convenience, overwrite the release asset
  with a locally signed build (`gh release upload --clobber`) when the app
  needs App Groups.
- With a paid cert: base64 `.p12` in secrets → `security create-keychain` →
  import → `security set-key-partition-list -S apple-tool:,apple:` (prevents
  headless codesign prompt) → sign + notarize in CI.
- Release flow: workflow on tag push `v*`, build, package dmg,
  `gh release create "$GITHUB_REF_NAME" App.dmg --generate-notes`
  (needs `permissions: contents: write`).

## Common errors

| Error | Fix |
|---|---|
| `entitlements … require signing with a development certificate` | Real cert + `DEVELOPMENT_TEAM`, not `CODE_SIGN_IDENTITY=-` |
| `Failed Registering Bundle Identifier` | Prefix you own, not `com.example.*` |
| `No profiles for '…' were found` | Build online with `-allowProvisioningUpdates` |
| Widget blank after config change | Bump bundle version, remove + re-add widget |
| Widget solid gray/white block | `.widgetAccentedRenderingMode(.fullColor)` |
| Widget can't read shared files | Team-prefixed group id, identical in all 4 files |
| App won't launch on other Macs | Strip `embedded.provisionprofile`, re-sign |
| Downloaded app "is damaged" | Older-macOS quarantine behavior — user runs `xattr -cr`; on 15+ use Open Anyway |
| Entitlement-gated feature dead in shipped build only | Silent codesign fallback stripped entitlements — verify post-sign |
| `The timestamp service is not available` | Ad-hoc identity — drop `--timestamp` or use a real cert |
| Build script dies at a detection `grep` | `set -e` + no-match exit code — append `\|\| true` |
| `could not create image from display` | Grant terminal Screen Recording permission |
