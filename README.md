# Cruelty Squad, native on Apple Silicon Macs (unofficial, version 2.1)

Build scripts and patches that turn your own Windows copy of Cruelty Squad into a native
arm64 macOS app. No game files are in this repository: you need the game (the folder with
`crueltysquad.pck`, for example from Steam's Windows depot).

What you get compared with running the Windows build through a translation layer, measured
on an M5 Max: every level starts above 1000 fps at 1280×720, levels load in about a quarter
of a second each, behaviour is the same at any frame rate, and the settings screen gains
VSync, an FPS cap, an FPS counter, and hardware ray traced reflections that also show your
own body. Details, measurements, known differences and what was not tested: [NOTES.md](NOTES.md).

Spoiler note: `tools/make_script_patches.py`, `gamepatch/port/player_body.gd` and `test/`
contain names and short lines of code from the game.

## Building

Needs an Apple Silicon Mac, macOS 14 or later, Xcode, Python 3 and `pip install scons`.

1. Engine. Get the official `godot-3.5.2-stable.tar.xz` source from the Godot releases, then:

   ```
   tar xf godot-3.5.2-stable.tar.xz && cd godot-3.5.2-stable
   patch -p1 < ../engine/godot-3.5.2-macos-native.patch
   scons platform=osx arch=arm64 target=release tools=no production=yes module_camera_enabled=no
   ```

   The engine is `bin/godot.osx.opt.arm64`.

2. Steam libraries. Download the GodotSteam GDNative plugin for Godot 3 (version 3.20 was
   used) and take `libgodotsteam.dylib` and `libsteam_api.dylib` from its
   `addons/godotsteam/osx/` folder.

3. App (about 20 seconds; a window opens briefly):

   ```
   ./rebuild.sh "<folder with crueltysquad.pck>" "<engine binary>" "<folder with the two dylibs>" "<output folder>"
   ```

   `rebuild.sh` refuses a version of the game whose scripts differ from the one it was made
   for. The app has no icon unless you put an `icon.icns` into `pkg/`.

Saves and settings are in `~/Library/Application Support/Godot/app_userdata/Cruelty Squad/`,
in the same formats as the Windows version.

## Status

Tested by scripts on one Mac only (M5 Max, macOS 27.3); nobody has played it through, and
Steam achievements and playtime were not tested. The engine patch is a change to Godot
(MIT licensed); the game belongs to its developer. Not affiliated with either.
