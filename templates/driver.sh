#!/usr/bin/env bash
# Generic macOS app driver — build, launch, screenshot, package.
# Copy into <repo>/scripts/, set the three variables below, delete what
# you don't need. Pairs with gen_project.rb (same directory).
#
# Run from repo root:  scripts/driver.sh <cmd>
#   build   regen project + xcodebuild (signed with your Apple Development team)
#   run     launch the built .app
#   shot    bring window frontmost, capture it to scripts/shots/app.png
#   reload  flush widgetd/chronod cache so a rebuilt widget shows (widget apps)
#   stop    quit the app
#   dist    Release build -> dist/<app>.dmg, ready for a GitHub release
#   all     build + run + shot
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || echo "$PWD")"

# ---- EDIT ME ---------------------------------------------------------------
APP_NAME="MyApp"          # app target name == scheme == window owner name
EXT_NAME="MyAppWidget"    # widget/app-extension target; set to "" if none
# ----------------------------------------------------------------------------

SCRIPTS="scripts"
APP="build/Build/Products/Debug/$APP_NAME.app"

team() {
  # Team ID = the OU field of your Apple Development cert. No hardcoding.
  security find-certificate -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | grep -oE 'OU=[A-Z0-9]+' | head -1 | cut -d= -f2
}

case "${1:-all}" in
  build)
    ruby "$SCRIPTS/gen_project.rb"
    T=$(team); [ -n "$T" ] || { echo "No Apple Development cert found"; exit 1; }
    xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" -configuration Debug \
      -destination 'platform=macOS' -derivedDataPath build \
      DEVELOPMENT_TEAM="$T" -allowProvisioningUpdates build \
      | grep -E "error:|warning: .*(deprecated|unused)|BUILD (SUCCEEDED|FAILED)" || true
    ;;
  run)
    killall "$APP_NAME" 2>/dev/null || true
    open "$APP"
    ;;
  shot)
    osascript -e "tell application \"$APP_NAME\" to activate" 2>/dev/null || true
    sleep 2
    mkdir -p "$SCRIPTS/shots"
    WID=$(APP_NAME="$APP_NAME" python3 - <<'PY'
import os, Quartz
for w in Quartz.CGWindowListCopyWindowInfo(Quartz.kCGWindowListOptionOnScreenOnly, Quartz.kCGNullWindowID):
    if w.get('kCGWindowOwnerName') == os.environ['APP_NAME'] and w.get('kCGWindowLayer') == 0:
        print(w['kCGWindowNumber']); break
PY
)
    if [ -n "$WID" ]; then
      screencapture -o -l"$WID" "$SCRIPTS/shots/app.png"
    else
      screencapture -o -x "$SCRIPTS/shots/app.png"   # fallback: full display
    fi
    echo "wrote $SCRIPTS/shots/app.png"
    ;;
  reload)
    # WidgetKit caches the old extension; nuke widgetd so a rebuilt widget
    # re-registers. Note: this does NOT re-request timelines — only
    # WidgetCenter.reloadAllTimelines() from the app does (call it onAppear).
    killall chronod widgetd 2>/dev/null || true
    pluginkit -m -p com.apple.widgetkit-extension 2>/dev/null || true
    ;;
  stop) killall "$APP_NAME" 2>/dev/null || true ;;
  dist)
    ruby "$SCRIPTS/gen_project.rb"
    T=$(team); [ -n "$T" ] || { echo "No Apple Development cert found"; exit 1; }
    xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" -configuration Release \
      -destination 'platform=macOS' -derivedDataPath build \
      DEVELOPMENT_TEAM="$T" -allowProvisioningUpdates build \
      | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
    RAPP="build/Build/Products/Release/$APP_NAME.app"
    [ -d "$RAPP" ] || { echo "Release build missing"; exit 1; }
    # Development provisioning profiles are device-locked to this Mac; strip
    # them so other Macs don't trip over them (team-prefixed App Group needs
    # no profile). Re-sign inside-out after the edit.
    rm -f "$RAPP/Contents/embedded.provisionprofile"
    if [ -n "$EXT_NAME" ]; then
      rm -f "$RAPP/Contents/PlugIns/$EXT_NAME.appex/Contents/embedded.provisionprofile"
      codesign --force --options runtime --timestamp=none \
        --entitlements "$EXT_NAME/$EXT_NAME.entitlements" \
        --sign "Apple Development" "$RAPP/Contents/PlugIns/$EXT_NAME.appex"
    fi
    codesign --force --options runtime --timestamp=none \
      --entitlements "$APP_NAME/$APP_NAME.entitlements" \
      --sign "Apple Development" "$RAPP"
    codesign --verify --deep --strict "$RAPP" && echo "codesign OK"
    mkdir -p dist/stage && rm -rf dist/stage/* "dist/$APP_NAME.dmg"
    cp -R "$RAPP" dist/stage/
    ln -s /Applications dist/stage/Applications
    hdiutil create -volname "$APP_NAME" -srcfolder dist/stage -ov -format UDZO \
      "dist/$APP_NAME.dmg" >/dev/null
    rm -rf dist/stage
    echo "wrote dist/$APP_NAME.dmg"
    ;;
  all) "$0" build && "$0" run && sleep 3 && "$0" shot ;;
  *) echo "usage: driver.sh {build|run|shot|reload|stop|dist|all}"; exit 2 ;;
esac
