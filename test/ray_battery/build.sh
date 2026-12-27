#!/bin/bash
# usage: build.sh <godot-3.5.2-stable tree with the port's patch applied> <untouched godot-3.5.2-stable tree>
# Builds the ray comparison harness twice: nat_patched (the physics library of the patched tree, its ray code
# included as text so that its file-local parts are the real ones) and nat_ref (the untouched library).
# Then:  python3 battery.py    (22 kinds of test worlds, about four minutes)
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
TREE="$1"; PRISTINE="$2"
FLAGS="-std=gnu++14 -O2 -fno-exceptions -w -DBT_USE_OLD_DAMPING_METHOD -DBT_THREADSAFE"
lib() { # <name> <tree>: everything of the tree's Bullet but btCollisionWorld.cpp, plus the module's ray shape
  local OBJ="$HERE/obj_$1" SRC="$2"
  rm -rf "$OBJ"; mkdir -p "$OBJ"
  grep -v "btCollisionWorld.cpp" "$HERE/srclist.txt" | while read -r f; do
    echo "$f"
  done | xargs -P 8 -I{} sh -c 'f="$1"; clang++ '"$FLAGS"' -I"'"$SRC"'/thirdparty/bullet" -I"'"$SRC"'/modules/bullet" -I"'"$HERE"'/stub" -c "'"$SRC"'/thirdparty/bullet/$f" -o "'"$OBJ"'/$(echo "$f" | tr / _ | sed "s/\.cpp$/.o/")"' _ {}
  clang++ $FLAGS -I"$SRC/thirdparty/bullet" -I"$SRC/modules/bullet" -I"$HERE/stub" -c "$SRC/modules/bullet/btRayShape.cpp" -o "$OBJ/btRayShape.o"
  ar rcs "$OBJ/libbt.a" "$OBJ"/*.o
}
lib patched "$TREE"
lib pristine "$PRISTINE"
clang++ $FLAGS -I"$TREE/thirdparty/bullet" -I"$TREE/modules/bullet" -I"$HERE/stub" \
  -DBTCW="\"$TREE/thirdparty/bullet/BulletCollision/CollisionDispatch/btCollisionWorld.cpp\"" "$HERE/nat.cpp" "$HERE/obj_patched/libbt.a" -o "$HERE/nat_patched"
clang++ $FLAGS -DNO_SKIP -I"$PRISTINE/thirdparty/bullet" -I"$PRISTINE/modules/bullet" -I"$HERE/stub" \
  -DBTCW="\"$PRISTINE/thirdparty/bullet/BulletCollision/CollisionDispatch/btCollisionWorld.cpp\"" "$HERE/nat.cpp" "$HERE/obj_pristine/libbt.a" -o "$HERE/nat_ref"
echo "built nat_patched and nat_ref"
