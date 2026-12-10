#!/bin/zsh
# Build, sign (Developer ID + hardened runtime), notarize and package a release.
#
# One-time setup (shared with webcam-control):
#   - "Developer ID Application" certificate in the login keychain
#   - xcrun notarytool store-credentials webcam-control-notary --apple-id <id> --team-id <team>
#
# Usage: scripts/release.sh            (version from the latest git tag, e.g. v0.1.0)
#        NOTARY_PROFILE=other scripts/release.sh
set -euo pipefail
cd "${0:A:h}/.."

PROFILE="${NOTARY_PROFILE:-webcam-control-notary}"
VERSION=$(git describe --tags --abbrev=0 | sed 's/^v//')
PLUGIN_UUID="io.github.markcsegal.keylight-control.streamdeck"
DIST="build/release"

IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
[[ -n "$IDENTITY" ]] || { echo "No 'Developer ID Application' certificate found in the keychain." >&2; exit 1; }
echo "Signing as: $IDENTITY"
[[ -z "$(git status --porcelain)" ]] || echo "warning: working tree has uncommitted changes" >&2

sign() { codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"; }

notarize() { # $1 = zip to submit
  echo "Notarizing $(basename "$1") (this can take a few minutes)…"
  local log="build/notary-logs/$(basename "$1").log"; mkdir -p build/notary-logs
  xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait | tee "$log"
  grep -q "status: Accepted" "$log" || { echo "Notarization failed. See: xcrun notarytool log <id> --keychain-profile $PROFILE" >&2; exit 1; }
}

rm -rf "$DIST"; mkdir -p "$DIST"

# --- CLI ---
swift build -c release --product keylightctl
mkdir -p "$DIST/cli"
cp .build/release/keylightctl "$DIST/cli/keylightctl"
sign "$DIST/cli/keylightctl"
ditto -c -k "$DIST/cli" "$DIST/keylightctl-${VERSION}-macos.zip"
notarize "$DIST/keylightctl-${VERSION}-macos.zip"   # bare binaries can't be stapled; Gatekeeper checks online
rm -rf "$DIST/cli"

# --- Stream Deck plugin ---
scripts/build-plugin.sh --package >/dev/null       # builds build/<uuid>.sdPlugin
PLUGIN="build/${PLUGIN_UUID}.sdPlugin"
python3 - "$PLUGIN/manifest.json" "$VERSION" <<'PY'
import json, sys
p, v = sys.argv[1], sys.argv[2]
m = json.load(open(p)); parts = (v.split(".") + ["0"] * 4)[:4]; m["Version"] = ".".join(parts)
json.dump(m, open(p, "w"), indent=2, ensure_ascii=False)
PY
sign "$PLUGIN/bin/keylight-control-streamdeck"
(cd build && ditto -c -k --keepParent "${PLUGIN_UUID}.sdPlugin" "release/plugin-notarize.zip")
notarize "$DIST/plugin-notarize.zip"
rm "$DIST/plugin-notarize.zip"
(cd build && rm -f "release/${PLUGIN_UUID}.streamDeckPlugin" && zip -qr "release/${PLUGIN_UUID}.streamDeckPlugin" "${PLUGIN_UUID}.sdPlugin")

# --- Checks ---
codesign --verify --strict --verbose=2 "$PLUGIN/bin/keylight-control-streamdeck"
(cd "$DIST" && shasum -a 256 *.zip *.streamDeckPlugin > SHA256SUMS.txt)
echo
echo "Release ${VERSION} ready in ${DIST}:"
ls -1 "$DIST"
