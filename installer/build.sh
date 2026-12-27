#!/bin/bash
# Builds "Silicon Squad Installer.app" and its disk image.
#
#   installer/build.sh <engine binary> <folder with libgodotsteam.dylib + libsteam_api.dylib> <output folder> [<signing identity>]
#
# <engine binary>: Godot 3.5.2 with engine/godot-3.5.2-macos-native.patch, see README.md.
# <output folder>: must not hold an installer already (nothing is overwritten).
# <signing identity>: a "Developer ID Application" certificate in the keychain, by name or hash.
# Without one the installer is signed for this Mac only.
#
# installer/payload/ holds what goes with the engine: the list of files the port changes in the game,
# as binary differences (made by make_payload.py from an original pack and one built by rebuild.sh).
set -euo pipefail
ENGINE="$1"; LIBS="$2"; OUT="$3"; ID="${4:--}"
HERE="$(cd "$(dirname "$0")" && pwd)"
NAME="Silicon Squad Installer"
mkdir -p "$OUT"
for f in "$OUT/$NAME.app" "$OUT/$NAME.dmg"; do
	if [ -e "$f" ]; then echo "$f is there already, move it away first"; exit 1; fi
done
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK:?}"' EXIT
APP="$WORK/image/$NAME.app"; C="$APP/Contents"
mkdir -p "$C/MacOS" "$C/Helpers" "$C/Frameworks" "$C/Resources/Payload/port"

echo "== compile"
clang -c -O2 -fobjc-arc -target arm64-apple-macos14.0 "$HERE/Sources/Scene.m" -o "$WORK/Scene.o"
swiftc -O -swift-version 5 -suppress-warnings -target arm64-apple-macos14.0 -import-objc-header "$HERE/Sources/Scene.h" "$HERE"/Sources/*.swift "$WORK/Scene.o" -o "$C/MacOS/$NAME"

echo "== collect"
cp "$HERE/Info.plist" "$C/Info.plist"; printf 'APPL????' > "$C/PkgInfo"
cp "$ENGINE" "$C/Helpers/squad-engine"; chmod 755 "$C/Helpers/squad-engine"
cp "$LIBS/libgodotsteam.dylib" "$LIBS/libsteam_api.dylib" "$C/Frameworks/"
cp -R "$HERE/payload/manifest.json" "$HERE/payload/convert.gd" "$HERE/payload/patches" "$C/Resources/Payload/"
cp "$HERE/../gamepatch/port/port_settings.gd" "$HERE/../gamepatch/port/player_body.gd" "$C/Resources/Payload/port/"
cp "$HERE/../pkg/Info.plist" "$C/Resources/Payload/Game-Info.plist"
cp "$HERE/Sources/Shaders.metal" "$HERE/LICENSES.txt" "$C/Resources/"

echo "== icon (drawn by the installer itself)"
"$C/MacOS/$NAME" --pictures "$WORK/pictures" icon > /dev/null
cp "$WORK/pictures/still.png" "$C/Resources/"
SET="$WORK/Installer.iconset"; mkdir "$SET"
for s in 16 32 128 256 512; do
	sips -z $s $s "$WORK/pictures/icon.png" --out "$SET/icon_${s}x${s}.png" > /dev/null
	sips -z $((s * 2)) $((s * 2)) "$WORK/pictures/icon.png" --out "$SET/icon_${s}x${s}@2x.png" > /dev/null
done
iconutil -c icns "$SET" -o "$C/Resources/Installer.icns"

echo "== sign"
xattr -cr "$APP"
if [ "$ID" = "-" ]; then T=(--timestamp=none); else T=(--timestamp --options runtime); fi
codesign --force "${T[@]}" -s "$ID" "$C/Frameworks/libgodotsteam.dylib"
# Valve's library keeps Valve's signature if it has one
if [ "$ID" = "-" ] || ! codesign --verify --strict "$C/Frameworks/libsteam_api.dylib" 2> /dev/null; then codesign --force "${T[@]}" -s "$ID" "$C/Frameworks/libsteam_api.dylib"; fi
codesign --force "${T[@]}" --entitlements "$HERE/engine.entitlements" -i io.github.headlesz.silicon-squad.engine -s "$ID" "$C/Helpers/squad-engine"
codesign --force "${T[@]}" -s "$ID" "$APP"
codesign --verify --deep --strict "$APP"

echo "== disk image"
cp "$C/Resources/Installer.icns" "$WORK/image/.VolumeIcon.icns"
hdiutil create -quiet -fs HFS+ -volname "Silicon Squad" -srcfolder "$WORK/image" -format UDRW "$WORK/rw.dmg"
MNT="$WORK/mnt"; mkdir "$MNT"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$MNT" "$WORK/rw.dmg"
xattr -wx com.apple.FinderInfo "0000000000000000040000000000000000000000000000000000000000000000" "$MNT" # "has its own icon"
hdiutil detach -quiet "$MNT"
hdiutil convert -quiet "$WORK/rw.dmg" -format ULFO -o "$OUT/$NAME.dmg"
if [ "$ID" != "-" ]; then codesign --force --timestamp -s "$ID" "$OUT/$NAME.dmg"; fi
ditto "$APP" "$OUT/$NAME.app"
echo "built $OUT/$NAME.app and $NAME.dmg"
