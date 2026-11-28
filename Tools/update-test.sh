#!/bin/zsh
# The update, end to end, on this Mac: an "old" copy finds a "new" one on a signed feed served
# from 127.0.0.1, installs it, and the result is checked. Run before a release that changes
# anything about updating (07 TOOLS/AUTO-UPDATE.md §2 step 10). Publishes nothing.
#
#   Tools/update-test.sh              by hand: you click "Check for Updates…" and "Install Update"
#   Tools/update-test.sh --auto       no clicks: automatic updates on, quit, expect it installed
#   … --notarize                      notarise the "new" copy too, so Gatekeeper's verdict is real
#                                     (minutes, and the Mac must stay unlocked)
#
# Both copies are built from this checkout and differ only in version: the old one is the
# version in Info.plist, the new one is that version with ".99" and the next build number.
# The feed and the image are signed with the real update key (login keychain, account pwe-tools),
# so this also proves the key on this Mac is the one the app trusts.
#
# The test copies share the installed app's bundle identifier, and so its preferences: Sparkle's
# SU* keys land in the same domain. They are saved first and put back at the end, whatever happens.
set -euo pipefail
cd "$(dirname "$0")/.."

AUTO=0; NOTARIZE=0
for ARG in "$@"; do
  case "$ARG" in
    --auto) AUTO=1 ;;
    --notarize) NOTARIZE=1 ;;
    *) echo "usage: Tools/update-test.sh [--auto] [--notarize]"; exit 1 ;;
  esac
done

ID=au.com.pwe.macmonitor
if [[ -z "${SPARKLE_DIR:-}" ]]; then
  [[ -f ../sparkle-deps.sh ]] || { echo "✗ set SPARKLE_DIR, or run from a checkout beside ../sparkle-deps.sh"; exit 1; }
  SPARKLE_DIR="$(zsh ../sparkle-deps.sh)"
fi
export SPARKLE_DIR
SIGN=("$SPARKLE_DIR/bin/sign_update" --account pwe-tools)

OLD_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
NEW_VERSION="$OLD_VERSION.99"
NEW_BUILD=$(( $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist) + 1 ))
BUILT="${TMPDIR:-/tmp}/pwe-mac-monitor-build/PWE Monitor.app"     # where build.sh assembles it
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/pwemon-update-test.XXXXXX")"
APP="$STAGE/PWE Monitor.app"
mkdir -p "$STAGE/feed"

SERVER=""; RUN=""
# build.sh is noisy and its warnings are not this test's subject; the log is shown if a build fails.
build() { "$@" >"$STAGE/build.log" 2>&1 || { tail -30 "$STAGE/build.log"; echo "✗ build failed"; exit 1; }; }
cleanup() {
  local rc=$?
  [[ -z "$RUN" ]] || kill "$RUN" 2>/dev/null || true
  # A copy Sparkle relaunched has another PID; find it by where it runs from. By the folder's
  # name, not its path: $TMPDIR ends in a slash and sits under /var, and the relaunched copy
  # reports /private/var with one slash, so the full path never matched (2026-11-28: one copy
  # was left running after a hand test).
  pkill -f "/${STAGE:t}/PWE Monitor.app/Contents/MacOS/pwemon" 2>/dev/null || true
  [[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null || true
  if [[ -f "$STAGE/prefs.plist" ]]; then
    # `defaults import` only adds and replaces; a key the test created has to be deleted by name.
    defaults import $ID "$STAGE/prefs.plist"
    for KEY in $(defaults read $ID 2>/dev/null | sed -n 's/^ *\(SU[A-Za-z]*\) = .*/\1/p') updateChecks; do
      /usr/libexec/PlistBuddy -c "Print :$KEY" "$STAGE/prefs.plist" >/dev/null 2>&1 || defaults delete $ID $KEY 2>/dev/null || true
    done
    echo "▸ preferences put back as they were"
  fi
  if pgrep -f "/${STAGE:t}/PWE Monitor.app/Contents/MacOS/pwemon" >/dev/null; then
    echo "✗ a test copy is still running: pgrep -lf ${STAGE:t}"
    [[ $rc -ne 0 ]] || rc=1
  fi
  rm -rf "$STAGE" "build/PWE-MAC-MONITOR-$NEW_VERSION.dmg"
  exit $rc
}
trap cleanup EXIT INT TERM

echo "── build: old $OLD_VERSION, new $NEW_VERSION ($NEW_BUILD) ─────────────"
build ./build.sh
ditto "$BUILT" "$APP"
"$APP/Contents/MacOS/pwemon" --updatecheck >/dev/null || { echo "✗ pwemon --updatecheck fails on the old copy"; exit 1; }
NOTARY=""; (( NOTARIZE )) && NOTARY="${NOTARY_PROFILE:-pwe}"
build env PWEMON_TEST_VERSION="$NEW_VERSION" PWEMON_TEST_BUILD="$NEW_BUILD" NOTARY_PROFILE="$NOTARY" ./build.sh --dmg
DMG="$STAGE/feed/PWE-MAC-MONITOR-$NEW_VERSION.dmg"
mv "build/PWE-MAC-MONITOR-$NEW_VERSION.dmg" "$DMG"
build ./build.sh               # leave build/ holding the real version again
echo "✓ both built"

echo "── feed ──────────────────────────────────────────────────"
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
SIG="$("${SIGN[@]}" "$DMG")"
cat > "$STAGE/feed/macmonitor.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>PWE Monitor</title>
    <item>
      <title>$NEW_VERSION</title>
      <sparkle:version>$NEW_BUILD</sparkle:version>
      <sparkle:shortVersionString>$NEW_VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="http://127.0.0.1:$PORT/${DMG:t}" type="application/octet-stream" $SIG/>
    </item>
  </channel>
</rss>
XML
"${SIGN[@]}" "$STAGE/feed/macmonitor.xml" >/dev/null
"${SIGN[@]}" --verify "$STAGE/feed/macmonitor.xml" || { echo "✗ the signed feed does not verify"; exit 1; }
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$STAGE/feed" >"$STAGE/server.log" 2>&1 &
SERVER=$!
echo "✓ signed feed on http://127.0.0.1:$PORT/macmonitor.xml"

echo "── run ───────────────────────────────────────────────────"
defaults export $ID "$STAGE/prefs.plist"
for KEY in SULastCheckTime SUAutomaticallyUpdate SUEnableAutomaticChecks updateChecks; do
  defaults delete $ID $KEY 2>/dev/null || true
done
(( AUTO )) && defaults write $ID SUEnableAutomaticChecks -bool true
PWE_UPDATE_FEED="http://127.0.0.1:$PORT/macmonitor.xml" "$APP/Contents/MacOS/pwemon" >/dev/null 2>&1 &
RUN=$!

installed() { [[ "$(defaults read "$APP/Contents/Info" CFBundleShortVersionString 2>/dev/null)" == "$NEW_VERSION" ]]; }
if (( AUTO )); then
  echo "▸ automatic updates on; waiting for the download"
  for i in {1..30}; do grep -q "${DMG:t}" "$STAGE/server.log" && break; sleep 2; done
  grep -q "${DMG:t}" "$STAGE/server.log" || { echo "✗ the old copy never asked for the image"; exit 1; }
  sleep 5
  echo "▸ quitting the old copy; Sparkle installs now"
  kill "$RUN"; RUN=""
  for i in {1..30}; do installed && break; sleep 2; done
else
  cat <<STEPS
  A second wing is in the menu bar: the test copy, version $OLD_VERSION.
  1. Right-click it and choose "Check for Updates…".
     Expect Sparkle's window offering $NEW_VERSION.
  2. Click "Install Update".
     Expect the copy to quit and come back; its menu then reads "Version $NEW_VERSION ($NEW_BUILD)".
  3. While any Sparkle window is open, watch the wing: it should keep moving.
STEPS
  read "?Press Return when done (or to give up) "
fi

echo "── result ────────────────────────────────────────────────"
installed || { echo "✗ the copy is still $(defaults read "$APP/Contents/Info" CFBundleShortVersionString)"; exit 1; }
echo "✓ the copy is now $NEW_VERSION ($(defaults read "$APP/Contents/Info" CFBundleVersion))"
codesign --verify --deep --strict "$APP" && echo "✓ its signature verifies"
if (( NOTARIZE )); then
  spctl -a -vv "$APP" 2>&1 | sed 's/^/  /'
  spctl -a "$APP" 2>/dev/null || { echo "✗ Gatekeeper does not accept the installed copy"; exit 1; }
  xcrun stapler validate "$APP" >/dev/null && echo "✓ ticket stapled"
else
  echo "  (not notarised: Gatekeeper's verdict was not asked — add --notarize for that)"
fi
echo "✓ update test passed"
