<p align="center">
  <img src="assets/art/banner.png" width="100%" alt="Silicon Squad: Cruelty Squad for Mac. Native on Apple Silicon, unofficial, version 2.1. Three men in suits with microchips for heads stand next to an old monitor with a grinning face in it.">
</p>

# Silicon Squad

**Cruelty Squad as a native Apple Silicon app. Unofficial, version 2.1.**

An installer that turns your own Windows copy of Cruelty Squad into a native Mac app, in
about 15 seconds on an M5 Max. No game files come with it or are in this repository: you
need to own the game.

<p align="center">
  <a href="https://github.com/headlesz/silicon-squad/releases/latest/download/Silicon-Squad-Installer.dmg"><img src="assets/art/download.png" width="300" alt="Download for Mac"></a>
</p>

<p align="center">Apple Silicon, macOS 14 or later. Signed, and notarized by Apple.</p>

<p align="center">
  <img src="assets/art/tiles.png" width="100%" alt="19 of 19 levels start above 1000 fps. 6.5 times the speed of a plain recompile. 1135 fps in the slowest level. Hardware ray traced reflections.">
</p>

Measured on an M5 Max at 1280×720 with vsync off, at the view each level starts with.
The plain recompile is the Windows game built natively for the Mac on the same engine,
before any of the frame rate work in this repository.

<p align="center"><img src="assets/art/divider.png" width="100%" alt=""></p>

## Installing

1. [Download the installer](https://github.com/headlesz/silicon-squad/releases/latest/download/Silicon-Squad-Installer.dmg) and open it.
2. Drop your Cruelty Squad folder on the monitor. That is the Windows version's folder, the one
   with `crueltysquad.exe` and `crueltysquad.pck` in it. If the game is installed in Steam
   (or in Steam inside CrossOver) on the same Mac, the installer usually finds it by itself.
3. Press Install, then Play.

<p align="center">
  <img src="assets/art/installer-feed.png" width="49%" alt="The installer: a low-poly scene with a grinning face in an old monitor, its mouth wide open, and a panel that says Feed me your game.">
  <img src="assets/art/installer-build.png" width="49%" alt="The installer at work: small men with microchips for heads march around the monitor while the panel shows Building, 62 percent.">
</p>

- **The folder** is on any PC that has the game: in Steam, right-click it, then Manage, then
  Browse local files. Copy that folder to your Mac.
- **Your save is safe.** The installer can't write to it, and checks before and after that
  nothing in it changed. Saves have the same format as on Windows and are in
  `~/Library/Application Support/Godot/app_userdata/Cruelty Squad/`.
- **It needs 1 GB of free space** and nothing else: no Xcode, no Terminal. A Cruelty Squad that
  is already in the folder you install to goes to the Trash.

<p align="center"><img src="assets/art/divider.png" width="100%" alt=""></p>

## What you get

- **Speed.** Every level starts above 1000 fps; the slowest runs at 1135.
- **Short loads.** A level loads in about a quarter of a second.
- **The same game at any frame rate.** The scripts whose behaviour depended on the frame
  rate are patched, and nothing else in the game's scripts is changed.
- **Ray traced reflections.** Metal hardware ray tracing in place of the screen-space
  reflections, and they show your own body.
- **Five new settings**, stored next to your saves:

<p align="center">
  <img src="assets/art/settings.png" width="100%" alt="Added to the game's settings screen: VSync, Show FPS, Ray Tracing and Render Thread checkboxes, and an FPS Cap slider from 60 to 1000 or off, used while VSync is off.">
</p>

Details, known differences and what was not tested: [NOTES.md](NOTES.md).

Spoiler note: `tools/make_script_patches.py`, `gamepatch/port/player_body.gd` and `test/`
contain names and short lines of code from the game.

<p align="center"><img src="assets/art/divider.png" width="100%" alt=""></p>

## Numbers

<p align="center">
  <img src="assets/art/chart.png" width="100%" alt="Frames per second at the start of each of the 19 levels. The plain recompile runs at 203 to 371 fps, Silicon Squad at 1135 to 3138, above 1000 fps in every level.">
</p>

| | Plain recompile | Silicon Squad |
|---|---|---|
| Levels at 1000 fps or more | 0 of 19 | **19 of 19** |
| Slowest level | 203 fps | **1135 fps** |
| Fastest level | 371 fps | **3138 fps** |
| With ray traced reflections: levels at 1000 fps or more | no ray tracing | **17 of 19** |

Every level's numbers, ray tracing, other resolutions, loading times and how they were
measured: [NOTES.md](NOTES.md), the development notes, where the plain recompile is called
version 1.

<p align="center"><img src="assets/art/divider.png" width="100%" alt=""></p>

## Building it yourself

Only if you want to; the installer above does all of this for you. Needs an Apple Silicon Mac, macOS 14 or later, Xcode, Python 3 and `pip install scons`.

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

The installer itself is built from the same engine and libraries:

```
installer/build.sh "<engine binary>" "<folder with the two dylibs>" "<output folder>"
```

<p align="center"><img src="assets/art/divider.png" width="100%" alt=""></p>

## Status

I've played it on an M5 Max (macOS 27.3) and it runs great. Beyond that the game and the
installer are tested by scripts on that one Mac only, and Steam achievements and playtime
were not tested. The engine patch is a change to Godot (MIT licensed); the game belongs to
its developer. Not affiliated with either.

The pictures on this page are rendered by `tools/readme_art.m`, a small ray tracer with its
own crude models and textures, in the spirit of the game's look. Nothing in them is taken
from the game.
