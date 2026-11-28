#!/bin/zsh
# Build PWE Monitor.
#
#   ./build.sh              build build/PWE Monitor.app
#   ./build.sh --run        build, then launch it
#   ./build.sh --dmg        build, then package a drag-to-install disk image
#
# Requires only the Xcode Command Line Tools (`xcode-select --install`). No Xcode project, no
# SwiftPM, no Homebrew, no Rust.
#
# Updates (Sparkle):
#   The app updates itself with Sparkle when this script can find it: SPARKLE_DIR set to a folder
#   holding Sparkle.framework, or ../sparkle-deps.sh beside this checkout (it is, in PWE's own
#   tree; it prints such a folder, pinned by version and SHA-256). Without either — a lone clone,
#   CI — the app is built with no updater and no update items in its menu, and everything else is
#   the same. Tools/release.sh refuses to ship that build.
#
# Signing:
#   By default the app is ad-hoc signed, which is enough to run but leaves Gatekeeper warning the
#   people you send it to. Set SIGN_IDENTITY to a "Developer ID Application" certificate to sign
#   properly, and add NOTARY_PROFILE (see `xcrun notarytool store-credentials`) to notarise and
#   staple the disk image, which removes the warning entirely.
#
#     SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#     NOTARY_PROFILE=pwe ./build.sh --dmg

set -euo pipefail
cd "$(dirname "$0")"

# The bundle, and therefore what Finder shows. Renaming only CFBundleDisplayName does not do it:
# Finder reports kMDItemDisplayName from the filename, so the app would have said "PWE Monitor" in
# its own interface and "PWE MAC MONITOR" everywhere the system named it.
#
# The DMG filename, the cask token, the bundle identifier and the repository all keep the old
# spelling on purpose. Those are addresses — the site's deploy.sh fetches PWE-MAC-MONITOR-x.y.z.dmg
# by name, and an installed cask uninstalls itself using the definition saved when it was
# installed. Renaming an address strands whoever already has it.
APP_NAME="PWE Monitor"
# Build outside the project directory. On iCloud Drive the file provider keeps re-applying
# com.apple.FinderInfo to the bundle, and codesign refuses to sign anything carrying it — stripping
# the attribute and signing is a race you lose intermittently. Assemble and sign somewhere plain,
# then copy the finished product back.
WORK="${TMPDIR:-/tmp}/pwe-mac-monitor-build"
APP="$WORK/$APP_NAME.app"
MACOS="$APP/Contents/MacOS"; RES="$APP/Contents/Resources"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
# A test build may carry another version without touching the tracked Info.plist: the update test
# needs an "old" and a "new" copy of the same source (Tools/update-test.sh). Both or neither.
TEST_VERSION="${PWEMON_TEST_VERSION:-}"; TEST_BUILD="${PWEMON_TEST_BUILD:-}"
[[ -z "$TEST_VERSION" ]] || VERSION="$TEST_VERSION"
# Use a Developer ID Application certificate automatically when one is installed. Without it the
# build falls back to an ad-hoc signature, which runs but makes Gatekeeper warn whoever you send it
# to. Set SIGN_IDENTITY to override the choice, or to "-" to force ad-hoc.
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
[[ "$SIGN_IDENTITY" == "-" ]] && SIGN_IDENTITY=""

# Sparkle, when it can be had. `canImport(Sparkle)` in Updater.swift follows from the -F below, so
# there is no separate switch to forget.
SPARKLE_DIR="${SPARKLE_DIR:-}"
if [[ -z "$SPARKLE_DIR" && -f ../sparkle-deps.sh ]]; then
  SPARKLE_DIR="$(zsh ../sparkle-deps.sh)" || { echo "✗ could not get Sparkle (../sparkle-deps.sh)"; exit 1; }
fi
SPARKLE_FLAGS=()
if [[ -n "$SPARKLE_DIR" ]]; then
  [[ -d "$SPARKLE_DIR/Sparkle.framework" ]] || { echo "✗ no Sparkle.framework in $SPARKLE_DIR"; exit 1; }
  SPARKLE_FLAGS=(-F "$SPARKLE_DIR" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
fi

rm -rf "$APP"; mkdir -p "$MACOS" "$RES" build

echo "▸ compiling $APP_NAME $VERSION (arm64, -O${SPARKLE_DIR:+, with Sparkle})"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 \
  Sources/Core/*.swift Sources/App/*.swift \
  -framework AppKit -framework SwiftUI -framework IOKit -framework ServiceManagement \
  "${SPARKLE_FLAGS[@]}" \
  -o "$MACOS/pwemon"

echo "▸ icon"
if [[ ! -f build/AppIcon.icns || Sources/App/BrandMark.swift -nt build/AppIcon.icns ]]; then
  rm -rf "$WORK/AppIcon.iconset"; mkdir -p "$WORK/AppIcon.iconset"
  swiftc -O Tools/icon/main.swift Sources/App/BrandMark.swift -o "$WORK/make_icon" -framework AppKit
  "$WORK/make_icon" "$WORK/icon_1024.png"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$WORK/icon_1024.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$WORK/icon_1024.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$WORK/AppIcon.iconset" -o build/AppIcon.icns
  cp "$WORK/icon_1024.png" build/icon_1024.png
fi

echo "▸ strings"
# en.lproj is generated from the English written at each L(...) call site; zh-Hans.lproj is the
# only hand-maintained table. Fails the build on a key that is used but not translated, so a
# half-translated panel cannot ship.
swiftc -O Tools/loccheck/main.swift -o "$WORK/loccheck"
"$WORK/loccheck" .

echo "▸ resources"
# ditto --norsrc --noextattr strips the metadata at copy time rather than after the fact.
ditto --norsrc --noextattr --noacl build/AppIcon.icns "$RES/AppIcon.icns"
for lproj in Resources/*.lproj; do
  ditto --norsrc --noextattr --noacl "$lproj" "$RES/$(basename "$lproj")"
done
ditto --norsrc --noextattr --noacl Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "$TEST_VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $TEST_VERSION" \
    -c "Set :CFBundleVersion ${TEST_BUILD:?PWEMON_TEST_BUILD goes with PWEMON_TEST_VERSION}" "$APP/Contents/Info.plist"
fi
ditto --norsrc --noextattr --noacl THIRD-PARTY-NOTICES.md "$RES/THIRD-PARTY-NOTICES.md"
ditto --norsrc --noextattr --noacl LICENSE "$RES/LICENSE"
ditto --norsrc --noextattr --noacl licenses "$RES/licenses"
echo -n "APPL????" > "$APP/Contents/PkgInfo"

# Sparkle's framework, as Xcode would embed it: nothing is built against the shipped copy, so no
# headers or module maps; and no XPC services, which are for sandboxed apps (this one is not).
# Its licence travels with it.
FW="$APP/Contents/Frameworks/Sparkle.framework"
NESTED=()
if [[ -n "$SPARKLE_DIR" ]]; then
  echo "▸ Sparkle"
  mkdir -p "$APP/Contents/Frameworks"
  ditto --norsrc --noextattr --noacl "$SPARKLE_DIR/Sparkle.framework" "$FW"
  for PART in Headers Modules PrivateHeaders XPCServices; do
    rm -rf "$FW/$PART" "$FW/Versions/B/$PART"
  done
  ditto --norsrc --noextattr --noacl "$SPARKLE_DIR/LICENSE" "$RES/licenses/Sparkle-MIT.txt"
  # Signed inside out, in Sparkle's documented order, before the app that holds them.
  NESTED=("$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app" "$FW")
fi

xattr -cr "$APP"
if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "▸ signing as $SIGN_IDENTITY (hardened runtime)"
  for PART in "${NESTED[@]}" "$APP"; do
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$PART"
  done
else
  echo "▸ ad-hoc signing — no Developer ID Application certificate found"
  echo "  Recipients will have to allow the app in System Settings ▸ Privacy & Security."
  for PART in "${NESTED[@]}" "$APP"; do
    codesign --force --sign - "$PART" 2>&1 | grep -v "replacing existing" || true
  done
fi
codesign --verify --deep --strict "$APP"
if [[ -n "$SPARKLE_DIR" ]]; then
  # The framework is found through the rpath, inside the bundle, and nowhere on this Mac.
  otool -L "$MACOS/pwemon" | grep -q "@rpath/Sparkle.framework/Versions/B/Sparkle" \
    || { echo "✗ pwemon does not link Sparkle through @rpath"; exit 1; }
else
  echo "! built without Sparkle — this copy has no updater (see the top of this script)"
fi

# Hand the finished bundle back to the project directory for convenience.
rm -rf "build/$APP_NAME.app"
# Stripped at copy time, like every other ditto in this script: `build/` is inside iCloud Drive,
# and a plain copy brings com.apple.FinderInfo with it — after which `codesign --verify` on the
# copy fails with "detritus not allowed" even though the bundle it came from is perfectly signed.
# Found while giving PWE Lumen Bar the same copy-back step; this one had been wrong all along.
ditto --norsrc --noextattr --noacl "$APP" "build/$APP_NAME.app"
echo "✓ build/$APP_NAME.app"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x pwemon || true
  open "build/$APP_NAME.app"
fi

# Submit a file to Apple and stop unless it was accepted. `notarytool --wait` exits 0 on a finished
# submission whatever Apple decided, so the status is read, and on a rejection the log says why.
notarise() {
  local out id
  out="$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1)" || true
  echo "$out" | sed 's/^/    /'
  if ! grep -q "status: Accepted" <<<"$out"; then
    id="$(grep -m1 "  id: " <<<"$out" | awk '{print $2}')"
    echo "✗ Apple did not accept $(basename "$1")"
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" 2>&1 | sed 's/^/    /'
    exit 1
  fi
}

# Staple, waiting for the ticket if Apple has not published it yet. Right after "Accepted" the
# ticket's record can still be missing: stapler fails with "Record not found", error 65 (AI Bar's
# app, 2026-10-18, stapled fine on a retry seconds later). Five tries, ten seconds apart.
staple() {
  local i
  for i in 1 2 3 4 5; do
    xcrun stapler staple "$1" >/dev/null 2>&1 && { xcrun stapler validate "$1"; return 0; }
    echo "    ticket not published yet — retrying in 10 s ($i/5)"; sleep 10
  done
  echo "✗ could not staple $(basename "$1")"; xcrun stapler staple "$1"; exit 1
}

if [[ "${1:-}" == "--dmg" ]]; then
  DMG="build/PWE-MAC-MONITOR-$VERSION.dmg"
  # The app gets its own ticket before it goes into the image. Stapling only the image left the
  # installed app without one (2026-10-16: `stapler validate` on /Applications/PWE Monitor.app),
  # so its first launch had to reach Apple to be recognised. Loan Bar and Lumen Bar already did this.
  if [[ -n "$NOTARY_PROFILE" ]]; then
    echo "▸ notarising the app (this takes a few minutes)"
    ditto -c -k --keepParent "$APP" "$WORK/app.zip"
    notarise "$WORK/app.zip"
    rm -f "$WORK/app.zip"
    staple "$APP"
    rm -rf "build/$APP_NAME.app"
    ditto --norsrc --noextattr --noacl "$APP" "build/$APP_NAME.app"
  fi
  STAGE="$WORK/dmg"
  echo "▸ packaging $DMG"
  rm -rf "$STAGE" "$DMG"; mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/$APP_NAME.app"
  ln -s /Applications "$STAGE/Applications"
  ditto --norsrc --noextattr --noacl docs/INSTALL.txt "$STAGE/Read Me First 请先阅读.txt"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO -quiet "$WORK/out.dmg"
  rm -rf "$STAGE"
  ditto "$WORK/out.dmg" "$DMG"

  if [[ -n "$SIGN_IDENTITY" ]]; then
    codesign --force --sign "$SIGN_IDENTITY" "$DMG"
  fi
  if [[ -n "$NOTARY_PROFILE" ]]; then
    echo "▸ notarising the disk image"
    notarise "$DMG"
    staple "$DMG"
    spctl -a -t open --context context:primary-signature -vv "$DMG" || true
    echo "✓ notarised and stapled — opens with no warning on any Mac"
  elif [[ -n "$SIGN_IDENTITY" ]]; then
    echo "! signed but not notarised. Store credentials once with:"
    echo "    xcrun notarytool store-credentials pwe --apple-id <id> --team-id <team>"
    echo "  then rebuild with NOTARY_PROFILE=pwe"
  else
    echo "! not signed for distribution — recipients must allow it in Privacy & Security"
  fi
  shasum -a 256 "$DMG"
  echo "✓ $DMG"
fi
exit 0
