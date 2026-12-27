# Notes on version 2.1: what changed, measurements, checks

The app this builds is the original game data running on a native arm64 build of the
engine version the game shipped with (Godot 3.5.2), with the engine changes listed below.
Version 2 was about speed: several times the frame rate of version 1, faster loading,
hardware ray traced reflections, and the same behaviour at any frame rate. Version 2.1
continues on the same lines: objects that share a material are drawn together, more of the
per-frame work is spread over processor cores, a level's first frame takes less time, the
player's body shows in ray traced reflections, and two more rounds of independent review
went over everything that was added.

Spoiler note: this file names no level, character, item or story detail (levels are
numbered 0–18 in the order the game lists them). `tools/make_script_patches.py`,
`gamepatch/port/player_body.gd` and the `test/` folder do contain names and code from the
game; do not read those if you want to stay unspoiled.

## New in the game's settings screen

| Option | What it does |
|---|---|
| VSync | On: one frame per display refresh. Off: as many frames as the machine makes. |
| FPS Cap | 60–1000 in steps of 10, last position = off. Greyed out while VSync is on. |
| Show FPS | Frame rate counter in the top left corner. |
| Ray Tracing | Replaces the game's screen-space reflections with hardware ray traced ones (Metal). Follows the game's own "Reflections" option; greyed out when that is off. New in 2.1: with it on, reflections also show your own body (see below). |
| Render Thread (after restart) | Rendering on its own processor core, next to the game logic. On by default. Switch it off if something misbehaves; it takes effect at the next start. |

They are stored in `port_settings.cfg` next to the save files; the game's own settings
file is not touched.

## What is different from the Windows release

### Engine (`engine/godot-3.5.2-macos-native.patch`, applies to the official `godot-3.5.2-stable` source)

Version 1 (unchanged): batched collision-shape updates and a use-after-free fix in the
Bullet integration, compiled shader programs kept across level loads, robust native
fullscreen, display-link vsync, a MIDI quit delay, and three build fixes for current Xcode.

Version 2 added:

| Area | Change |
|---|---|
| Rendering | The 3D scene is drawn straight into the texture the viewport shows instead of an intermediate buffer that is copied; tone mapping, glow and the reflection blur do in one pass what took several; the reflection blur is only refreshed as often as the display can show it. |
| Rendering | Skinned meshes upload their bones only when a pose changed; identical objects that follow each other are drawn in one instanced call; light lists are only sent to the GPU when they differ from the previous object's. |
| Presentation | Frames go to the screen through an IOSurface-backed layer instead of `-[NSOpenGLContext flushBuffer]`, which makes a round trip to the window server for every frame. Without vsync only the newest finished frame of a refresh interval is handed over. At most three frames are in flight, so input never queues up behind the GPU. |
| Render thread | Rendering can run on a thread of its own (Godot's "multi-threaded" model, made usable here): window resizes are picked up by the render thread, the two frame signals are emitted on the main thread, every frame handed over is drawn, shader parameters can be read back without waiting for the render thread, and the command queue between the two threads wakes the render thread only when it sleeps. With vsync the main thread waits for the previous frame before reading input, so input-to-screen time is what it is without the thread. |
| Ray tracing | Reflections traced with Metal hardware ray tracing against a mirror of the scene (meshes, skinned meshes, multimeshes, materials, textures, lights, sky, fog), shared with OpenGL through IOSurfaces. Used in place of the screen-space reflection pass; everything else of the frame is the same. |
| Loading | The pack file is memory-mapped; path look-ups inside it are cached; textures and sounds stay loaded between levels; noise textures are generated on all cores and cached; sky lighting and translated shaders are cached; two quadratic loops (navigation mesh stitching, collision-shape removal) have fast paths for the cases this game has. |
| Frame cap | A frame rate cap sleeps until shortly before the next frame is due and waits out the rest, so the cap is exact at several hundred frames per second. |

Version 2.1 adds:

| Area | Change |
|---|---|
| Rendering: merged draws | A draw call that follows a state change costs the processor one to three microseconds in Apple's OpenGL-on-Metal layer, one that follows no change less than a tenth of that. Meshes that have stood still for a quarter of a second are therefore copied into shared vertex buffers, and neighbours in the draw order that share a material and the same lights are drawn with one call: each vertex carries a slot number, and the vertex shader reads the object's transform from a table texture by that number. Moving objects keep their place in the table (it is refreshed once per frame); skinned meshes take part as well. So do materials whose shader transforms the vertices itself, if all it does with the matrices is the built-in transform written out, which is what the shader of the game's characters does; shaders that compute with the world or model-view matrix in other ways are left alone, because their arithmetic then comes out different in the last bit. Macs only (`rendering/gles3/merge_draws`, `rendering/gles3/merge_draws_own_transform`). |
| Rendering: bone table | The bones of all skeletons in view go to the GPU in one table with one upload per frame, instead of one texture and one upload per skeleton (`rendering/gles3/skeleton_bone_table`). |
| Rendering: order | Opaque objects are no longer sorted into sixteen distance bands first, which is of no use on Apple GPUs (they shade only what ends up visible) and splits what could be drawn together; among objects with one material, those lit by the same lights are put next to each other (`rendering/gles3/opaque_depth_layers_disable_for_vendors`, `rendering/gles3/opaque_sort_by_lights`). A list that contains an opaque material that does not write depth, whose look depends on the order, is still drawn in the stock order. |
| Shader set-up | Apple's OpenGL takes most of a millisecond to answer a question about one uniform block of a program that contains the light arrays, and the engine asked seven per program. Which blocks a program has now follows from its source, their numbers are taken from the first program with the same blocks, and one of them is still asked for per program as a check (`rendering/gles3/shaders/fast_uniform_block_setup`). A surface that can be pooled also gets its final vertex layout from the start, so that the driver builds one version of each shader for it, not two. |
| Physics: rays | A ray test asks every shape whose box the ray crosses, however near the closest hit found so far is. Now the test of a convex shape stops as soon as it has passed the closest hit so far, and a triangle mesh that lies wholly behind it is not asked at all. Both give exactly the answers of the unchanged physics library, by construction and in 70 million test rays. The rays of all `RayCast` nodes that are due in one step are cast together on several cores (`physics/3d/bullet_ray_skip_behind_closest_hit`, `physics/3d/bullet_ray_threads`). |
| Main thread | A skeleton sends its bones to the render thread in one command instead of one per bone; symbols looked up in a native library (the Steam plug-in is asked for the same optional callbacks every frame) are remembered until a library is opened or closed. |
| Ray tracing | The list of what can be reflected is kept from frame to frame instead of being gathered from the whole level every frame; two settings add or remove render layers from what reflections show (used by the player body, below). |
| Stock engine bugs fixed on the way | More than 409 omni or spot lights in view wrote past the end of a buffer (found by a reviewer's test scene, not seen in the game); of several instances of one mesh with blend shapes that follow each other in the draw order, all were drawn with the weights of the first. |

The presentation, the ray tracing, the frame cap, the command queue changes and merged draws
are compiled for macOS only. The other renderer, physics and loading changes sit in code that
all platforms share and are active in any non-editor build of this tree; they were only
built and tested on macOS.

### Game scripts

The game was written for 60 frames per second and a number of things were counted in
frames. 26 of its 205 scripts get small changes so that they behave above 60 fps as they do
at 60 fps (at 60 fps and below they take the original code path): fire rates and weapon
handling, the timing of some effects and menus, text that types itself, camera smoothing,
things that move the player, and a few hazards. `tools/make_script_patches.py` holds every
edit; each one checks the line it replaces, so it refuses to patch a different version of
the game. The scripts are shipped as bytecode: they are decompiled, patched and compiled
again with the engine's own compiler. (Recompiling the 205 decompiled scripts unpatched
gives back the original identifiers, constants and token streams.) Unchanged in 2.1.

One shader gets an explicit mipmap level (it samples a texture without mipmaps, which made
the driver do needless work).

### The player's body in reflections (new in 2.1)

The game's player already carries a complete body model, on a render layer its own camera
leaves out, so it was never seen; with ray traced reflections that meant a mirror showed
the first-person arms and weapon floating in the air and nothing else. The add-on
`gamepatch/port/player_body.gd` (no game script is changed) uses that model whenever Ray
Tracing is on; there is no option of its own for it:

- Reflections show the body's layer and leave out the first-person arms and weapon.
- The body is animated from what you do: standing, walking, running, backing up, strafing,
  being in the air, crouching, leaning, looking up and down, holding the weapon in use,
  firing and lowering it. The animations are the game's own, taken from the body's model
  and from the models of the game's armed characters, which share its skeleton; they are
  converted once at start-up because each model was exported with its own rest pose.
  Crouching poses are computed, because no model has one.
- The first-person view is not touched, and with ray tracing off nothing of the add-on
  runs and nothing in the scene is changed. Whenever the game takes over the view or the
  body itself, the add-on steps aside and puts everything back.
- What is not perfect: kicks, melee swings and a muzzle flash are not shown on the
  reflected body. The weapon sits in the hand by one offset per way of holding it, so some
  sit a few centimetres off the grip. The run is another character's run: at full speed
  the feet slide, and once a stride a sole dips about 3 cm into the floor. Crouching and
  standing up take the body a tenth of a second while the camera is quicker, and looking
  steeply up or down bends the spine, so for those moments the reflected head is not
  exactly where your eyes are. In dark places the reflected body is dark.

### Data and settings

As in version 1, every text scene/resource is also stored in Godot's binary format. Project
settings: `audio/output_latency` 120 → 30 ms, the two add-ons as autoloads, the list of
resource classes that stay loaded between levels, the thread model, and the size of the
command queue between the two threads.

## Known differences from the original picture and behaviour

Everything below was measured against the unchanged renderer or physics by switching the
new path off inside the same run.

- **Merged draws, the bone table, the shader set-up, rays, the main-thread changes: none found.** Each was switched off and on inside one run while the scene was frozen, and the pictures compared: merged draws in 152 views of all 19 levels with the render thread off and in 152 with it on, the rule that lets the characters' shader take part in 152, the bone table in 152, and merged draws with ray tracing and the player's body in 76. No pixel differs in any of the 684 comparisons. The characters' kind of shader was also put on test meshes, skinned with two, three and four bone weights and not skinned, snapping and not, lit and unlit, with what the vertex stage hands on made visible to the last bit: 1,530 comparisons of raw 16-bit float pictures, none differs. Rays: every ray of the game's own tests in all 19 levels was cast both ways (1.1 million rays, no answer differs), and the changed physics code gave the answers of the unchanged library for 70 million random rays in 22 kinds of test worlds.
- **Draw order.** Where two opaque surfaces lie at exactly the same depth, the one that is drawn first is the one you see, and the new order (no distance bands, grouping by lights) can draw the other first. Reviewers' test scenes with such surfaces show it; none of the 684 views compared in the game does. A list of draws that holds an opaque material which does not write depth, where the order decides the whole picture, is drawn in the stock order. `GODOT_GLES3_DEPTH_LAYERS=1` and `GODOT_GLES3_SORT_LIGHTS=0` give the stock order everywhere.
- **Automatic instancing (since version 2).** When copies of one mesh that are drawn with one instanced call overlap on screen, the GPU picks the texture detail level across their borders, and isolated pixels of mip-mapped textures come out a shade different from the stock picture (a few hundred pixels of 920,000 in a reviewer's scenes built for it, by up to a quarter of the brightness range; nothing that can be seen at normal size). Fewer bands mean longer instanced runs, so 2.1 has more of it than version 2. `GODOT_GLES3_AUTO_INSTANCING=0` removes it; merged draws do not have this property.
- **Single frames.** In animated test scenes, reviewers saw single frames that differ from a second run in a few pixels by a few steps, about once in several thousand frames, with every new path switched off just as often as with them on (the unchanged renderer against itself). One such frame was seen with merged draws on in about 100,000; it could not be made to happen again. The cause was not found; it looks like the driver or the graphics card.
- **Blend shapes** (a stock engine bug that is fixed, see above): several instances of one mesh with different blend shape weights now each get their own. The game's data has no mesh with blend shapes.
- **Ray traced reflections** differ from the screen-space ones by design (see Notes), and now show the player's body.
- **Above 60 fps** the 26 changed scripts behave as the originals do at 60 fps, which is the point of the change; at 60 fps and below they take the original code path.
- **Memory:** two tours of all levels peak at 929 MB with merged draws against 869 MB without (version 2: 859 MB).

## Measured on this Mac (M5 Max, 120 Hz display)

### Frame rate

Frames per second at the starting view of each level, 1280×720, vsync off, the game's
"Reflections" option on, best of 3 runs per column. Versions 1 and 2 were measured an hour before the final build of 2.1, the same evening on the idle machine (one run of version 2 repeated in the later session came out at 101% of the best of the earlier three, on average over the levels). All runs used builds of the three versions that never show their window, so that measuring does not take over the screen: frames go through the same presentation code but are not composited to the display, and numbers on screen can differ.

| Level | Version 1 | Version 2 | 2.1, render thread off | 2.1 (as shipped) | Version 2 + ray tracing | 2.1 + ray tracing and player body |
|---|---|---|---|---|---|---|
| 0 | 318 | 1262 | 1113 | 1734 | 991 | 1321 |
| 1 | 304 | 861 | 1221 | 1612 | 813 | 1332 |
| 2 | 214 | 527 | 941 | 1149 | 506 | 999 |
| 3 | 231 | 670 | 1166 | 1546 | 564 | 1245 |
| 4 | 244 | 700 | 1127 | 1527 | 635 | 1265 |
| 5 | 211 | 494 | 879 | 1135 | 434 | 853 |
| 6 | 322 | 1556 | 1591 | 1993 | 1077 | 1592 |
| 7 | 203 | 427 | 1110 | 1475 | 360 | 1169 |
| 8 | 306 | 1765 | 2398 | 2841 | 1702 | 2878 |
| 9 | 371 | 2739 | 2307 | 2996 | 1972 | 2491 |
| 10 | 326 | 1236 | 1798 | 2347 | 1008 | 1861 |
| 11 | 357 | 3023 | 2176 | 3138 | 2301 | 2507 |
| 12 | 319 | 1194 | 1256 | 1693 | 1006 | 1321 |
| 13 | 328 | 1131 | 1928 | 2362 | 937 | 1928 |
| 14 | 281 | 752 | 1185 | 1523 | 702 | 1291 |
| 15 | 227 | 938 | 1549 | 1890 | 871 | 1507 |
| 16 | 257 | 898 | 1078 | 1668 | 761 | 1296 |
| 17 | 283 | 967 | 1435 | 1749 | 852 | 1417 |
| 18 | 318 | 1049 | 1740 | 1967 | 908 | 1672 |

- Version 2.1 as shipped is ×1.81 as fast as version 2 on average (×1.04 to ×3.45 depending on the level) and ×6.55 as fast as version 1 (×5.30 to ×9.29).
- Levels at 1000 fps or more: 19 of 19 (version 2: 9, version 1: 0). The slowest level runs at 1135 fps (version 2: 427, version 1: 203).
- With ray traced reflections, now including the player's body: ×1.73 of version 2's ray traced frame rate on average (×1.09 to ×3.24); 17 of 19 levels at 1000 fps or more (version 2: 6), the slowest at 853 fps. Ray tracing costs 18% of the frame rate on average (from +1% to -25% by level).
- The render thread is worth ×1.30 on average (×1.13 to ×1.56).
- Merged draws alone, switched on and off every half second inside one run: +48% frame rate on average, from +2% to +188% by level (19 of 19 levels faster with them).
- Away from the starting view: a camera flown to 16 places spread over each level, turning once at each (about 16 s per level, new parts of the level coming into view all the time), measured on the build before the last change (characters in merged draws), which can only have made it faster. Version 2.1 averages 1926 fps over the 19 tours against 1715 for version 2 (×1.12 on average, ×0.91 to ×1.38 by level); the slowest tour averages 1248 fps (version 2: 1039). Frames longer than 8.3 ms, one refresh of a 120 Hz display, in all tours together: 28 against 29; longer than 16.7 ms: 6 against 16.
- The same tours with ray traced reflections: 1484 fps on average against 1133 (×1.31, ×1.11 to ×1.53 by level); frames longer than 8.3 ms: 30 against 105.
- At 1920×1200 with ray tracing: 759 to 2201 fps by level (version 2: 327 to 1424), ×1.69 on average; frames longer than 8.3 ms in the 76 seconds measured: 0 (version 2: 4).

### Loading

| | Version 1 | Version 2 | Version 2.1 |
|---|---|---|---|
| Loading each of the 19 levels for the first time in a session, from the pack, total (until frames are smooth) | 9.8 s (11.4 s) | 5.0 s (5.6 s) | 4.6 s (5.0 s) |
| Loading a level again | 0.46 s (0.52 s) | 0.18 s (0.19 s) | 0.18 s (0.18 s) |

- The first frame of the first level takes about 0.46 s where it took 0.66 s (switching the new shader set-up off and on with everything else the same), and the first level is playable 0.9 s after it was asked for, against 1.1 to 1.2 s.
- The very first time a level is shown after a new build is installed is slower than all of this: macOS compiles the shaders for the graphics card and keeps them for the next time (measured: 1.7 to 2.0 s for the first frame of a first level, against 0.45 to 0.65 s from the second time on). That cache was not filled in advance for this build, so the first visit to each level shows it once.

### Frame pacing

- VSync on a 120 Hz display: 119.9 to 120.0 fps in every test (1280×720 and 2560×1600, render thread on and off); longest frame 13 to 16 ms standing still, and one of 23 to 24 ms in three seconds of turning at 2560×1600.
- FPS Cap at 60 / 500 / 1000 gives 60.0 / 500.1 / 1000.0 fps; at 240 the median frame takes 4.17 ms (the average of that test is lower because it runs in the first seconds at the main menu, while the menu is still starting up; version 2 shows the same there).
- Without a cap the longest frames (99th percentile 0.7 to 3.9 ms at the starting views, depending on the level) are the ones in which the game's 30-times-a-second simulation step runs.
- Long frames outside level loads were looked for with a log of where each frame spends its time. Every one found was the render thread waiting for the graphics card to finish an earlier frame, in runs made while other test jobs were using the card; a repeat on the idle machine (six levels, seven seconds each) had no such frame.

### Same behaviour at any frame rate

- Held fire rate of five weapons, measured in the running game at caps of 60, 144 and 1000 fps and uncapped: 12, 30, 20, 30 and 60 shots per second at every rate, with the render thread on and off (measured again for 2.1). With the original scripts the same five fired up to 60% faster uncapped than at 60 fps.
- A 30-character on-screen message types itself in 0.45 to 0.49 s at every rate.
- The player's body in reflections was recorded with the same key presses uncapped (about 700 fps) and capped at 60: the same poses at the same moments; a step cycle takes 0.364 and 0.367 s, a crouch 0.09 to 0.105 s at both rates.
- The other script changes were checked by reviewers on copies of the scripts running in the engine at fixed frame rates from 60 to 2000 fps, not in the game itself (version 2; unchanged).
- Where the original itself has two behaviours at 60 fps (a cooldown that is a whole number of frames lasts one frame longer on some displays, depending on how the engine rounds the frame time), frames of 16 ms or longer follow the original arithmetic exactly and faster frame rates use the shorter of the two.

## Checks that were run

- The engine patch applies to the pristine `godot-3.5.2-stable` source and builds from scratch; that binary is the one in the app (compared segment by segment; only the code signature differs).
- All 19 levels loaded twice each from the final pack, with the render thread on and off, release and debug builds: every load completes, and the set of distinct error and warning messages is the same as with the unpatched engine (apart from one harmless message when a level is left while an on-screen message is still typing itself). The same with ray tracing and the player's body on, in front of a test mirror in every level.
- Self-checks built into the test builds, switched on for a run through all 19 levels: 24 million merged draws compared with what the object should have been drawn with (matrix, table entry, bones): none wrong; 2.5 million bone ranges of the shared table against the skeletons' own data: none wrong; 2.3 million runs of lit objects: none holds an object with other lights than the first; 143 shader programs set up the fast way and then asked the slow way: 784 uniform blocks, none wrong; 1.1 million rays cast both the old and the new way, and 1.1 million rays cast in batches on several cores against one at a time: no answer differs.
- A stress test for merged draws written by a reviewer (54 scenarios: things added, removed, moved, re-skinned, hidden, meshes rewritten, 70,000 objects, a 1 MB pool, a minute of random changes; every picture compared with the feature off): passes with the render thread on and off, with ray tracing, with a depth prepass, with MSAA, and under AddressSanitizer in both thread modes. The engine binary that is in the app passes its two-process form, run without a window (49 scenarios; one more differs between two runs with the feature off as well and proves nothing).
- Pictures with each new render path switched off and on inside one run, in all 19 levels: 684 comparisons, no pixel differs (see "Known differences"). Bit-level comparisons for the characters' kind of shader: 1,530, none differs.
- A camera flown through all 19 levels with the self-checks on, new parts of each level coming into view all the time: 78 million merged draws checked, none wrong, while 17,000 copies were moved between pool pages in 56 joins; longest end-of-frame pool update 0.85 ms; no message that the unpatched engine does not print.
- AddressSanitizer build of the final code: all 54 stress scenarios in both thread modes, twelve level loads, and nine level loads with ray tracing switched on and off: no report.
- 60 level loads in a row with ray tracing on: no error, memory and video memory flat after the first round.
- Player body: an independent second pass checked the add-on against a list of hard rules (no physics objects, groups, signals, timers or input handlers of its own; no game variable or save file written), found and fixed six defects in it (feet through the floor while crouching and toes in the floor while moving crouched among them), and measured that with ray tracing off the game is the game without the add-on: the same engine messages and an identical player scene in all 19 levels, and identical pictures when the add-on is switched inside one frozen frame in 7 levels (one pixel of a see-through effect excepted, which flickers the same way without the add-on).
- Two rounds of independent review of the engine changes since version 2, each finding re-checked by a second reviewer who tried to refute it. Round one (the first version of merged draws): 23 findings confirmed, all fixed or designed out. Round two (everything else new): 30 findings, of which 26 were confirmed, 3 refuted with evidence and 1 could not be reproduced, plus 13 more that the second reviewers found themselves. All confirmed ones are fixed except the ones listed under "Left for another day"; the reviewers' own test scenes for each were run again on the final code.
- Unchanged from version 2 and not run again: the ray tracing library's own tests, the script recompilation check, window modes and resolution changes on screen (the window code is the same file, byte for byte).

## What was not checked

- Played only by the owner of this repository, after the scripted tests: on screen, in full screen, with vsync and ray tracing on, and it runs great. That was ordinary play, not a level by level comparison with the Windows release. The scripted tests load levels, stand and turn at the starting point, fly a camera through each level, fire weapons, open the settings screen and press keys.
- No scripted test ran the final app on screen: every run of this round was made with builds that never show their window, because test runs on screen take over keyboard and mouse (the engine binary that is in the app was run that way too, for the stress test). The window appearing, full screen and vsync as seen on the display are covered by that play only; that code did not change since version 2, where it was tested on screen.
- The player's body was looked at in front of a test mirror in five levels and on one reflecting wall that belongs to a level, with scripted key presses; not on stairs, slopes or moving floors, and not while swimming or climbing.
- No race detector run: ThreadSanitizer builds of the engine hang at start-up on this macOS version, so the render thread and the ray threads rest on code review, AddressSanitizer runs and long scripted runs.
- Steam was not part of the scripted tests: no Steam client was running during them. The owner of this repository has since played with Steam running, and both achievements and playtime work.
- Only this Mac (M5 Max, macOS 27.3). Ray tracing needs Apple Silicon and macOS 14 or later; on older systems the option is greyed out. No Intel build was made.

## Left for another day

- Thousands of copies of one mesh that are not instanced (each with its own material, say): the pool gives a surface at most 256 copies, and the candidates beyond that cost a little more than a plain draw. A reviewer's scenes built for this run 4 to 16% slower with merged draws than without; in the game merged draws win in 19 of 19 levels (`GODOT_GLES3_MERGE_DRAWS=0` switches them off).
- Shaders that compute with the world or model-view matrix in any other way than the built-in transform stay out of merged draws, and so do the two of the game's shaders of the characters' kind that are lit per vertex: their arithmetic was seen to come out different in the last bit, and a general way to make it the same was not found.
- A pool that holds more than 8 MB of one vertex layout stays in several pages, and a run of merged draws ends where the page changes. Pages that keep splitting runs are joined when they fit one page; beyond that a handful of extra draw calls per frame remain in the largest levels.
- The bone table sends everything up to the highest range in use whenever a bone changed, also when most skeletons below it have gone (a reviewer has a tested change that sends only the blocks that changed; in the game the table is small).
- Shader programs are still compiled when a material is first seen, 10 ms each; a level's first frame is mostly that. Compiling them while the level loads was tried and dropped: no gain could be measured reliably.

## Rebuilding

Engine (needs Xcode and `pip install scons`):

```
tar xf godot-3.5.2-stable.tar.xz && cd godot-3.5.2-stable
patch -p1 < ../engine/godot-3.5.2-macos-native.patch
scons platform=osx arch=arm64 target=release tools=no production=yes module_camera_enabled=no
```

App, from the Windows folder (about 20 seconds; opens a window briefly; see README.md for the full steps):

```
./rebuild.sh "../Cruelty Squad" "<engine binary>" "<folder with the two Steam dylibs>" ..
```

`tools/` holds the pack extractor/packer, the project-settings editor, the text→binary
converter, the GDScript bytecode decompiler, the script patcher and compiler, and the shader
patch. `gamepatch/` holds the two add-ons. `test/` holds the benchmark harness and its
plans, the physics regression test, `vao_switch_probe.c` (a stand-alone program that shows
the driver defect merged draws work around, see the comment at its top), and two things
written by the independent reviewers that contain no game data: `merge_stress/`, the stress
test for merged draws, and `ray_battery/`, which compares the changed ray code with the
unchanged physics library ray by ray (each has a note on how to run it).

## Switches

Environment variables for troubleshooting (all optional):

| Variable | Effect |
|---|---|
| `GODOT_RENDER_THREAD=0` / `1` | Rendering on the main thread / on its own thread, whatever the settings say. |
| `GODOT_GLES3_MERGE_DRAWS=0` | No merged draws. |
| `GODOT_GLES3_MERGE_OWN_TRANSFORM=0` | Materials whose shader transforms the vertices itself (the game's characters) stay out of merged draws. |
| `GODOT_GLES3_BONE_TABLE=0` | Every skeleton sends its bones in a texture of its own, as stock. |
| `GODOT_GLES3_DEPTH_LAYERS=1` | Opaque objects are sorted into distance bands first, as stock. |
| `GODOT_GLES3_SORT_LIGHTS=0` | Objects with one material are not grouped by their lights. |
| `GODOT_GLES3_FAST_UNIFORM_BLOCKS=0` | Every uniform block of every shader program is asked for by name, as stock. |
| `GODOT_BULLET_RAY_SKIP=0` | Ray tests ask every shape to the end, as stock. |
| `GODOT_BULLET_RAY_THREADS=0` | The rays of a physics step are cast one after the other. |
| `GODOT_GLES3_AUTO_INSTANCING=0` | No automatic instancing. |
| `GODOT_GLES3_DIRECT_3D=0` | The 3D scene goes through the engine's intermediate buffers again (also disables ray tracing). |
| `GODOT_GLES3_BLUR_1PASS=0` | Glow and reflection blur in several passes, as stock. |
| `GODOT_GLES3_SKELETON_LAZY=0` | Skeletons are uploaded every frame, as stock. |
| `GODOT_GLES3_SHADER_TRANSLATION_CACHE=0` | Shaders are translated again every time. |
| `GODOT_GLES3_SKY_CACHE_MB=0` | No cache of sky lighting. |
| `GODOT_GLES3_RT_DEFERRED_SCHEDULING=0` | Ray tracing waits for its work to be handed to the GPU inside the trace call. |
| `GODOT_OSX_PRESENT=gl` | Presentation through the OpenGL drawable, as stock; rendering then stays on the main thread. |
| `GODOT_OSX_FRAMES_IN_FLIGHT=0` | No limit on frames in flight. |
| `GODOT_PACK_MMAP=0` | The pack is read with file calls instead of a memory mapping. |
| `GODOT_PACKED_LOOKUP_CACHE=0` | No cache of path look-ups. |
| `GODOT_RETAINED_RESOURCE_CLASSES=` | (empty) nothing stays loaded between levels. |

## Notes

- Saves and settings: `~/Library/Application Support/Godot/app_userdata/Cruelty Squad/`
  (same file formats as the Windows version, plus `port_settings.cfg`).
- The game simulates its world 30 times per second (as on Windows). Looking around and
  everything drawn per frame is as smooth as the frame rate; things the simulation moves
  step 30 times per second at any frame rate.
- Ray traced reflections show what a mirror would show, including what is behind the
  camera. Surfaces the game made rough keep their blurry look only up to a point: the
  ray traced image is not blurred, it is faded out as surfaces get rougher.
- The first time a level is shown after installing a new build, macOS compiles the shaders
  it needs and remembers them; from the second visit on a level starts faster.
