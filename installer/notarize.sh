#!/bin/bash
# Has Apple check the installer's disk image, so that other people's Macs open it without a warning,
# and attaches Apple's answer to it.
#
#   installer/notarize.sh <disk image made by build.sh with a Developer ID> <keychain profile>
#
# <keychain profile>: made once, by the owner of the certificate, with
#   xcrun notarytool store-credentials <keychain profile> --team-id <team>
set -euo pipefail
DMG="$1"; PROFILE="$2"
codesign --verify --strict "$DMG"
LOG="$(mktemp)"
echo "== upload and wait for Apple"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait --timeout 30m --output-format json > "$LOG" || true
ID="$(plutil -extract id raw "$LOG" 2> /dev/null || true)"; STATUS="$(plutil -extract status raw "$LOG" 2> /dev/null || true)"
echo "status: ${STATUS:-none}   submission: ${ID:-none}"
if [ "$STATUS" != "Accepted" ]; then
	if [ -n "$ID" ]; then xcrun notarytool log "$ID" --keychain-profile "$PROFILE"; else cat "$LOG"; fi
	exit 1
fi
echo "== attach the answer"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -vv -t open --context context:primary-signature "$DMG"
