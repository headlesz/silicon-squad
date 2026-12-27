#!/bin/bash
# Rebuilds "Cruelty Squad.app" from the original Windows files.
#
#   ./rebuild.sh <folder with crueltysquad.pck> <engine binary> <folder with libgodotsteam.dylib + libsteam_api.dylib> <output folder> [<engine binary for the tool runs>]
#
# <engine binary> is Godot 3.5.2 built with engine/godot-3.5.2-macos-native.patch
# (see README.md), e.g. the one inside an existing "Cruelty Squad.app/Contents/MacOS".
# It goes into the app and, unless a fifth argument names another build of the same engine,
# it is also what converts the scenes and compiles the scripts below.
#
# What is done to the game's files (everything else goes into the pack byte for byte):
#   - text scenes/resources are additionally stored in Godot's binary format (".remap" files)
#   - 26 scripts get frame rate independence fixes (tools/make_script_patches.py)
#   - one shader gets an explicit mipmap level (tools/patch_shader.py)
#   - the two add-ons of the port are added (gamepatch/port/port_settings.gd: the extra options
#     of the settings screen; gamepatch/port/player_body.gd: the player's body in ray traced
#     reflections)
#   - seven project settings (audio latency, the two add-ons, resources kept loaded between
#     levels, rendering on its own thread and where the player's choice about that is stored)
set -euo pipefail
SRC="$1"; ENGINE="$2"; STEAMLIBS="$3"; OUT="$4"; TOOL_ENGINE="${5:-$2}"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "== extract"
python3 -I "$HERE/tools/pck_extract.py" "$SRC/crueltysquad.pck" extract "$WORK/project" >/dev/null

echo "== convert text scenes/resources to binary (opens a window briefly)"
mkdir -p "$WORK/project/_tools" "$WORK/project/addons/godotsteam/osx" "$WORK/home"
cp "$HERE/tools/convert.gd" "$WORK/project/_tools/"
cp "$STEAMLIBS/libgodotsteam.dylib" "$STEAMLIBS/libsteam_api.dylib" "$WORK/project/addons/godotsteam/osx/"
# HOME is redirected so the converter run never touches your save files
HOME="$WORK/home" CS_CONV_OUT="$WORK/convert.jsonl" "$TOOL_ENGINE" --path "$WORK/project" -s res://_tools/convert.gd > "$WORK/convert.log" 2>&1 || true
grep "CONVERT: done" "$WORK/convert.log"
rm -rf "$WORK/project/_tools" "$WORK/project/addons/godotsteam/osx"

echo "== script fixes"
# The scripts are shipped as bytecode. Decompile, patch (every edit checks the line it replaces),
# and compile again with the engine's own compiler.
python3 -I "$HERE/tools/gdc_decompile.py" --tree "$WORK/project" "$WORK/scripts_src" >/dev/null
python3 -I "$HERE/tools/make_script_patches.py" "$WORK/scripts_src" "$WORK/scripts_patched" > "$WORK/patched.txt"
head -1 "$WORK/patched.txt"
mkdir -p "$WORK/empty_project"
printf 'config_version=4\n' > "$WORK/empty_project/project.godot"
: > "$WORK/gdc_list.txt"
tail -n +2 "$WORK/patched.txt" | sed 's/^  //' | while read -r rel; do
  printf '%s\t%s\n' "$WORK/scripts_patched/$rel" "$WORK/project/${rel}c" >> "$WORK/gdc_list.txt"
done
HOME="$WORK/home" GDC_LIST="$WORK/gdc_list.txt" "$TOOL_ENGINE" --path "$WORK/empty_project" -s "$HERE/tools/compile_scripts.gd" --no-window > "$WORK/compile.log" 2>&1 || true
grep "^GDC: compiled" "$WORK/compile.log"
grep -q "failed 0" "$WORK/compile.log"

echo "== shader and add-ons"
python3 -I "$HERE/tools/patch_shader.py" "$WORK/project" >/dev/null
mkdir -p "$WORK/project/port"
cp "$HERE/gamepatch/port/port_settings.gd" "$HERE/gamepatch/port/player_body.gd" "$WORK/project/port/"

echo "== project settings"
python3 -I "$HERE/tools/projcfg_edit.py" "$WORK/project/project.binary" "$WORK/project/project.binary" \
  'audio/output_latency=30' \
  'autoload/PortSettings="*res://port/port_settings.gd"' \
  'autoload/PortBody="*res://port/player_body.gd"' \
  'resource_loader/retained_resource_classes="StreamTexture,AudioStreamSample,AudioStreamOGGVorbis,AudioStreamMP3"' \
  'rendering/threads/thread_model=2' \
  'rendering/threads/user_settings_file="user://port_settings.cfg"' \
  'memory/limits/command_queue/multithreading_queue_size_kb=2048'

echo "== pack"
python3 -I "$HERE/tools/pck_pack.py" "$WORK/project" "$WORK/Cruelty Squad.pck"

echo "== bundle"
APP="$OUT/Cruelty Squad.app"
rm -rf "$APP.new"
mkdir -p "$APP.new/Contents/MacOS" "$APP.new/Contents/Resources" "$APP.new/Contents/Frameworks"
cp "$ENGINE" "$APP.new/Contents/MacOS/Cruelty Squad"; chmod 755 "$APP.new/Contents/MacOS/Cruelty Squad"
cp "$WORK/Cruelty Squad.pck" "$APP.new/Contents/Resources/"
# The game's icon is not part of this repository: put an icon.icns into pkg/ if you want one.
if [ -f "$HERE/pkg/icon.icns" ]; then cp "$HERE/pkg/icon.icns" "$APP.new/Contents/Resources/"; fi
cp "$HERE/pkg/Info.plist" "$APP.new/Contents/Info.plist"
printf 'APPL????' > "$APP.new/Contents/PkgInfo"
cp "$STEAMLIBS/libgodotsteam.dylib" "$STEAMLIBS/libsteam_api.dylib" "$APP.new/Contents/Frameworks/"
codesign --force -s - "$APP.new/Contents/Frameworks/libgodotsteam.dylib"
codesign --force -s - "$APP.new"
codesign --verify --deep --strict "$APP.new"
rm -rf "$APP"; mv "$APP.new" "$APP"
echo "built $APP"
