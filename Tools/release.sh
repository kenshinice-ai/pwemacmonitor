#!/bin/zsh
# Cut a signed, notarised release and publish it everywhere.
#
#   Tools/release.sh 1.0.1
#
# Does, in order: preflight checks · version bump · build · notarise · staple · verify with
# Gatekeeper · ship-content check · Sparkle signature · tag · GitHub release · Homebrew cask
# update. Stops at the first failure, and
# refuses to start unless the signing identity and notarisation credentials are both in place —
# there is no point discovering that halfway through.
#
# One-time setup, both of which only you can do (they involve your Apple credentials):
#   1. A "Developer ID Application" certificate in your login keychain.
#   2. xcrun notarytool store-credentials pwe --apple-id <id> --team-id <team>
#      (it prompts for an app-specific password from appleid.apple.com)

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-pwe}"
TAP_REPO="${TAP_REPO:-kenshinice-ai/homebrew-tap}"
REPO="${REPO:-kenshinice-ai/pwemacmonitor}"

if [[ -z "$VERSION" ]]; then
  echo "usage: Tools/release.sh <version>    e.g. Tools/release.sh 1.0.1"
  exit 1
fi

MOUNT=""
BUMPED=""
cleanup() {
  local rc=$?
  [[ -n "$MOUNT" ]] && hdiutil detach "$MOUNT" -quiet 2>/dev/null
  # A failure after the version bump used to leave Info.plist modified, and the next run then
  # stopped at "working tree is dirty" pointing at debris this script itself created.
  if [[ $rc -ne 0 && -n "$BUMPED" ]]; then
    git checkout -- Resources/Info.plist 2>/dev/null && echo "! failed — Info.plist restored, tree left clean"
  fi
  exit $rc
}
trap cleanup EXIT

echo "── preflight ─────────────────────────────────────────────"

IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
  | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
if [[ -z "$IDENTITY" ]]; then
  cat <<'MISSING'
✗ No "Developer ID Application" certificate found in your keychain.

  Enrolling in the Developer Program is not enough — the certificate is issued separately:

  1. Keychain Access ▸ menu Keychain Access ▸ Certificate Assistant ▸
     Request a Certificate From a Certificate Authority…
       User Email Address : your Apple ID
       Common Name        : your name or company
       CA Email Address   : leave empty
       Request is         : Saved to disk
     Save the .certSigningRequest file.

  2. https://developer.apple.com/account/resources/certificates/add
       Choose "Developer ID Application", upload the CSR, download the .cer.

  3. Double-click the .cer to add it to your login keychain, then run this again.
MISSING
  exit 1
fi
echo "✓ signing identity: $IDENTITY"

if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  cat <<MISSING
✗ No stored notarisation credentials under the profile "$NOTARY_PROFILE".

  Create an app-specific password at https://appleid.apple.com ▸ Sign-In and Security,
  then run (it will prompt for that password — nothing else needs to see it):

    xcrun notarytool store-credentials $NOTARY_PROFILE \\
      --apple-id <your-apple-id> --team-id <your-team-id>

  Your Team ID is on https://developer.apple.com/account under Membership details.
MISSING
  exit 1
fi
echo "✓ notarisation credentials: profile \"$NOTARY_PROFILE\""

if [[ -n "$(git status --porcelain)" ]]; then
  echo "✗ working tree is dirty — commit or stash first:"
  git status --short
  exit 1
fi
echo "✓ working tree clean"
# The tag must sit on main as GitHub has it. From another branch the commit and tag below land
# there while `git push origin main` sends a different main; behind origin, the push is refused
# after the tag already exists (external review, 2026-12-16).
[[ "$(git symbolic-ref --short HEAD 2>/dev/null)" == main ]] || { echo "✗ not on main ($(git symbolic-ref --short HEAD 2>/dev/null || echo detached))"; exit 1; }
git fetch -q origin main || { echo "✗ could not fetch origin/main"; exit 1; }
git merge-base --is-ancestor origin/main HEAD || { echo "✗ main is behind or apart from origin/main — pull first"; exit 1; }
echo "✓ on main, at or ahead of origin/main ($(git rev-parse --short origin/main))"
gh auth status >/dev/null 2>&1 || { echo "✗ gh is not authenticated (run: gh auth login)"; exit 1; }
echo "✓ gh authenticated"

# Sparkle (07 TOOLS/AUTO-UPDATE.md). build.sh builds without it when it cannot be found, which is
# right for a lone clone and wrong for a release: installed copies would never hear of the next one.
[[ -f ../sparkle-deps.sh ]] || { echo "✗ ../sparkle-deps.sh not found — a release must carry Sparkle"; exit 1; }
SPARKLE_DIR="$(zsh ../sparkle-deps.sh)" || { echo "✗ could not get Sparkle (../sparkle-deps.sh)"; exit 1; }
export SPARKLE_DIR
# The key that will sign the disk image must be the one installed copies trust. Always
# --account pwe-tools: without it Sparkle's tools use another key, or make a new one.
SPARKLE_PUBLIC="$("$SPARKLE_DIR/bin/generate_keys" --account pwe-tools -p 2>/dev/null)" || SPARKLE_PUBLIC=""
[[ -n "$SPARKLE_PUBLIC" && "$SPARKLE_PUBLIC" == "$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" Resources/Info.plist)" ]] || {
  echo "✗ the update-signing key (login keychain, account pwe-tools) is missing, or is not the"
  echo "  SUPublicEDKey in Info.plist — copies already installed would refuse this release"
  exit 1
}
echo "✓ update-signing key matches SUPublicEDKey"

echo
# Sources that several PWE apps carry a copy of. This app left the list in 1.9, when Sparkle
# replaced its copy of UpdateCheck; the check stays so that a file shared again later is covered
# from the first release. Skipped quietly when the script is not beside this app.
if [[ -x ../check-shared-sources.py ]]; then
  echo "== shared sources =========================================="
  ../check-shared-sources.py || exit 1
fi

# iCloud writes "Forecast 2.swift" beside "Forecast.swift" and nothing warns; a published tag
# once carried fourteen of them. Same "skip quietly when absent" rule as above.
if [[ -x ../check-icloud-copies.py ]]; then
  ../check-icloud-copies.py . || exit 1
fi

echo "── self-checks ───────────────────────────────────────────"
# The update check is the only outgoing request this app makes. That it stays off until turned
# on, and what it sends, are printed in the app and on the download page. Gate that promise the
# way the build gates a missing translation: before anything is built to ship. It also fails on a
# build without Sparkle.
./build.sh >/dev/null
"build/PWE Monitor.app/Contents/MacOS/pwemon" --updatecheck | sed 's/^/  /'
# Two hundred samples must not cost a Mach port. Every release up to 1.5.2 leaked one per sample
# and was ended by the kernel after about six days; nothing shorter than this notices.
"build/PWE Monitor.app/Contents/MacOS/pwemon" --portcheck | sed 's/^/  /'
# The figures in the menu bar must not push the icons beside them about.
"build/PWE Monitor.app/Contents/MacOS/pwemon" --widthcheck | tail -1 | sed 's/^/  /'
# Every band in the interface, swept across every reachable reading.
CHECKS="${TMPDIR:-/tmp}/pwe-mac-monitor-build"
swiftc -O Sources/Core/*.swift Tools/thresholds/main.swift -o "$CHECKS/thresholds"
"$CHECKS/thresholds" | tail -1 | sed 's/^/  /'

echo "── version $VERSION ──────────────────────────────────────"
BUILD_NUMBER=$(( $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist) + 1 ))
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Resources/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" Resources/Info.plist
BUMPED=1
echo "✓ Info.plist → $VERSION ($BUILD_NUMBER)"

echo
echo "── build, sign, notarise ─────────────────────────────────"
SIGN_IDENTITY="$IDENTITY" NOTARY_PROFILE="$NOTARY_PROFILE" ./build.sh --dmg

DMG="build/PWE-MAC-MONITOR-$VERSION.dmg"
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
echo "$SHA  $(basename "$DMG")" > build/SHA256SUMS.txt

echo
echo "── Gatekeeper verdict ────────────────────────────────────"
# The real test: what a stranger's Mac decides when it opens this.
VERDICT=$(spctl -a -t open --context context:primary-signature -vv "$DMG" 2>&1)
echo "$VERDICT"
grep -q "source=Notarized Developer ID" <<<"$VERDICT" || {
  echo "✗ the disk image is not recognised as notarised — stopping before publishing it"
  exit 1
}
xcrun stapler validate "$DMG" >/dev/null && echo "✓ notarisation ticket stapled to the disk image"

MOUNT=$(hdiutil attach -nobrowse -readonly "$DMG" | awk -F'\t' '/\/Volumes\//{print $NF}' | tail -1)
# Whatever the disk image actually contains, rather than a name spelled here. The 1.4.0 rename
# stopped this script dead at exactly this line — which is the good failure, but a verification
# step that has to be edited whenever the product is renamed is a step that will eventually be
# edited wrongly.
APP_IN_DMG=$(find "$MOUNT" -maxdepth 1 -name "*.app" | head -1)
[[ -n "$APP_IN_DMG" ]] || { echo "✗ no .app inside the disk image"; exit 1; }
spctl -a -vv "$APP_IN_DMG"
xcrun stapler validate "$APP_IN_DMG" >/dev/null || {
  echo "✗ the app inside the disk image carries no ticket — stopping before publishing"; exit 1; }
echo "✓ ticket stapled to the app"

echo
echo "── ship-content check ────────────────────────────────────"
# What is inside the app, which Gatekeeper does not ask: signer, hardened runtime, entitlements,
# what it links, and no local path or staging address in its strings. Shared with the other PWE
# apps (07 TOOLS/ship-check.sh). What this app may carry is in Tools/ship-check.profile: four
# Mach-O with Sparkle's three, no entitlements, and the loopback address of a test update feed.
[[ -x ../ship-check.sh ]] || { echo "✗ ../ship-check.sh not found — it gates the release"; exit 1; }
SHIP=$(../ship-check.sh "$APP_IN_DMG" --profile Tools/ship-check.profile --source Sources) || { echo "$SHIP"; echo "✗ stopping before publishing"; exit 1; }
echo "$SHIP"
SHIP_SUMMARY=$(grep -E '^(ship-check |  (signing|linking|strings|bytes):)' <<<"$SHIP")
hdiutil detach "$MOUNT" -quiet
MOUNT=""

echo
echo "── Sparkle signature ─────────────────────────────────────"
# Over the finished image: notarised and stapled, the bytes people will download. Before anything
# is published, so a keychain that will not sign stops the release here and not after the tag.
SPARKLE_SIG="$("$SPARKLE_DIR/bin/sign_update" --account pwe-tools "$DMG")" \
  || { echo "✗ sign_update failed — installed copies could not be offered this release"; exit 1; }
[[ "$SPARKLE_SIG" == *'sparkle:edSignature="'*'" length="'* ]] \
  || { echo "✗ sign_update printed no signature: $SPARKLE_SIG"; exit 1; }
"$SPARKLE_DIR/bin/sign_update" --account pwe-tools --verify "$DMG" \
  "$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<<"$SPARKLE_SIG")" >/dev/null \
  || { echo "✗ the signature just made does not verify"; exit 1; }
# What the tools site needs for updates/macmonitor.xml (AUTO-UPDATE.md §3), kept beside the image.
SPARKLE_NOTE="version $VERSION
build $BUILD_NUMBER
$SPARKLE_SIG
sha256 $SHA"
echo "$SPARKLE_NOTE" > "build/PWE-MAC-MONITOR-$VERSION.sparkle.txt"
echo "$SPARKLE_NOTE" | sed 's/^/  /'
echo "✓ signed for Sparkle"

echo
echo "── publish ───────────────────────────────────────────────"
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/" Casks/pwe-mac-monitor.rb
# Only what this script changed: the version in Info.plist and the cask.
git add Resources/Info.plist Casks/pwe-mac-monitor.rb
git commit -q -m "Release $VERSION"
git tag -a "v$VERSION" -m "PWE Monitor $VERSION"
git push -q origin main
git push -q origin "v$VERSION"
echo "✓ tagged v$VERSION"

# The ship-check summary goes first in the notes: the record of what this binary is.
SHIP_NOTES=$'**Ship-content check**\n```\n'"$SHIP_SUMMARY"$'\n```'
gh release create "v$VERSION" "$DMG" build/SHA256SUMS.txt \
  --repo "$REPO" --title "PWE Monitor $VERSION" --notes "$SHIP_NOTES" --generate-notes \
  --notes-start-tag "$(git describe --tags --abbrev=0 "v$VERSION^" 2>/dev/null || echo "v$VERSION")" \
  || gh release create "v$VERSION" "$DMG" build/SHA256SUMS.txt \
       --repo "$REPO" --title "PWE Monitor $VERSION" --notes "$SHIP_NOTES" --generate-notes
echo "✓ release published"

TAP_DIR=$(mktemp -d)
git clone -q "https://github.com/$TAP_REPO.git" "$TAP_DIR"
cp Casks/pwe-mac-monitor.rb "$TAP_DIR/Casks/pwe-mac-monitor.rb"
# Strip this repo's setup notes from the published cask. Deleting only comment lines left the
# blank line that followed them, which `brew style` flags.
sed -i '' '1,/^cask /{/^cask /!d;}' "$TAP_DIR/Casks/pwe-mac-monitor.rb"
git -C "$TAP_DIR" add -A
git -C "$TAP_DIR" commit -q -m "pwe-mac-monitor $VERSION"
git -C "$TAP_DIR" push -q origin HEAD
rm -rf "$TAP_DIR"
echo "✓ cask updated in $TAP_REPO"

echo
echo "Done. https://github.com/$REPO/releases/tag/v$VERSION"
echo "  brew install --cask kenshinice-ai/tap/pwe-mac-monitor"
echo
echo "Next, for installed copies to hear of it: give the tools-site session the four lines in"
echo "  build/PWE-MAC-MONITOR-$VERSION.sparkle.txt"
echo "for site/functions/_release.js (build, edSignature, length). Until that site is deployed,"
echo "no installed copy is offered $VERSION."
