<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/banner.png"><img src="assets/art/loops/banner.webp" width="100%" alt="Silicon Squad: Cruelty Squad for Mac. Native on Apple Silicon, unofficial, version 2.1. Three men in suits with microchips for heads march on the spot next to an old monitor with a talking face in it."></picture>
</p>

# Silicon Squad

Cruelty Squad, native on Apple Silicon. Version 2.1. Nobody asked for this.

You own a Mac. You own a Windows game. This is a condition, and it can be treated. The
installer eats your Cruelty Squad folder and about 15 seconds later (on an M5 Max) there is a
Mac app where there was none. It brings no game files of its own. Buy the game.

<p align="center">
  <a href="https://github.com/headlesz/silicon-squad/releases/latest/download/Silicon-Squad-Installer.dmg"><picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/download.png"><img src="assets/art/loops/download.webp" width="300" alt="Download for Mac"></picture></a>
</p>

<p align="center">Apple Silicon, macOS 14 or newer. Signed and notarized: Apple has looked inside and raised no objection.</p>

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/tiles.png"><img src="assets/art/loops/tiles.webp" width="100%" alt="19 of 19 levels start above 1000 fps. 6.5 times the speed of a plain recompile. 1135 fps in the slowest level. Hardware ray traced reflections."></picture>
</p>

M5 Max, 1280×720, vsync off, standing where each level puts you. A plain recompile is what you
have after building the same engine for the Mac and going home. I did not go home.

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/divider.png"><img src="assets/art/loops/divider.webp" width="100%" alt=""></picture>
</p>

## Feeding

1. [Download the installer](https://github.com/headlesz/silicon-squad/releases/latest/download/Silicon-Squad-Installer.dmg) and open it.
2. There is a face in a monitor. Put your Cruelty Squad folder in its mouth. It wants the Windows
   one, with `crueltysquad.exe` and `crueltysquad.pck` inside. If Steam already has the game on
   this Mac, also the Steam in CrossOver, it usually smells it by itself.
3. Press Install. Small men will march in circles. Do not help them.
4. Press Play.

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/installer-feed.png"><img src="assets/art/loops/installer-feed.webp" width="49%" alt="The installer: a low-poly scene with a face in an old monitor that opens its mouth wide, and a panel that says Feed me your game."></picture>
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/installer-build.png"><img src="assets/art/loops/installer-build.webp" width="49%" alt="The installer at work: small men with microchips for heads march around the monitor while the panel shows Building, 62 percent."></picture>
</p>

No folder? Any PC with the game has one. In Steam, right-click the game, Manage, Browse local
files. Carry it to your Mac with your own hands.

Your save is not food. The installer has no way to write to it, and it counts every byte before
and after to be sure. It sits in `~/Library/Application Support/Godot/app_userdata/Cruelty Squad/`
and has the same format as on Windows.

Keep 1 GB free. If a Cruelty Squad already lives in the folder you install to, that one goes to
the Trash.

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/divider.png"><img src="assets/art/loops/divider.webp" width="100%" alt=""></picture>
</p>

## What was done to it

The slowest level starts at 1135 fps and the fastest at 3138. Your display can't show this. Your
eyes can't either. It's there anyway.

A level loads in about a quarter of a second, so consequences arrive sooner.

Parts of the game used to run faster when the frame rate did. Those have been operated on, and it
now behaves the same at 60 and at 1000. The rest of its scripts still have all their original
organs.

Reflections are traced by the ray tracing hardware. You are in them. You turn out to have a body.

Steam still knows. It counts your hours and hands out the achievements, same as on Windows.

The settings screen has grown five new things:

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/settings.png"><img src="assets/art/loops/settings.webp" width="100%" alt="Added to the game's settings screen: VSync, Show FPS, Ray Tracing and Render Thread checkboxes, and an FPS Cap slider from 60 to 1000 or off, used while VSync is off."></picture>
</p>

What else is different, what was never tested and how it was all done is in [NOTES.md](NOTES.md).

Don't read `tools/make_script_patches.py`, `gamepatch/port/player_body.gd` or anything in `test/`
if you haven't finished the game. They have names and bits of its code in them.

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/divider.png"><img src="assets/art/loops/divider.webp" width="100%" alt=""></picture>
</p>

## Performance review

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/chart.png"><img src="assets/art/loops/chart.webp" width="100%" alt="Frames per second at the start of each of the 19 levels. The plain recompile runs at 203 to 371 fps, Silicon Squad at 1135 to 3138, above 1000 fps in every level."></picture>
</p>

| | Plain recompile | Silicon Squad |
|---|---|---|
| Levels at 1000 fps or more | 0 of 19 | **19 of 19** |
| Slowest level | 203 fps | **1135 fps** |
| Fastest level | 371 fps | **3138 fps** |
| Levels at 1000 fps or more with ray tracing | has none | **17 of 19** |

The complete medical records are in [NOTES.md](NOTES.md): every level, other resolutions, loading
times, how it was measured. The plain recompile goes by "version 1" in there.

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/divider.png"><img src="assets/art/loops/divider.webp" width="100%" alt=""></picture>
</p>

## Growing your own

The installer does all of this for you. This part is for people who need to see the meat.

You need an Apple Silicon Mac, macOS 14 or newer, Xcode, Python 3 and `pip install scons`.

1. The engine. Get the official `godot-3.5.2-stable.tar.xz` source from the Godot releases, then:

   ```
   tar xf godot-3.5.2-stable.tar.xz && cd godot-3.5.2-stable
   patch -p1 < ../engine/godot-3.5.2-macos-native.patch
   scons platform=osx arch=arm64 target=release tools=no production=yes module_camera_enabled=no
   ```

   It comes out as `bin/godot.osx.opt.arm64`.

2. The Steam libraries. Download the GodotSteam GDNative plugin for Godot 3 (I used version 3.20)
   and take `libgodotsteam.dylib` and `libsteam_api.dylib` out of its `addons/godotsteam/osx/`
   folder.

3. The game. About 20 seconds, and a window opens for a moment:

   ```
   ./rebuild.sh "<folder with crueltysquad.pck>" "<engine binary>" "<folder with the two dylibs>" "<output folder>"
   ```

   It refuses a copy of the game whose scripts differ from the one it knows. The app has no face
   unless you put an `icon.icns` into `pkg/`.

4. The installer, if you want one of those too:

   ```
   installer/build.sh "<engine binary>" "<folder with the two dylibs>" "<output folder>"
   ```

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="assets/art/divider.png"><img src="assets/art/loops/divider.webp" width="100%" alt=""></picture>
</p>

## Liability

I've played it on an M5 Max with macOS 27.3 and it runs great. That is the only Mac it has ever
touched. Everything I didn't play was tested by scripts on the same machine.

The engine patch is a change to Godot (MIT licensed). The game belongs to its developer, who has
nothing to do with this and neither does Godot.

The pictures are grown in `tools/readme_art.m` and in the installer, out of noise and bad geometry.
Nothing in them was taken from the game.
