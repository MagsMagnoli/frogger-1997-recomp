# Frogger 3D on Apple silicon

## Editions

| Application | Gameplay | Graphics |
| --- | --- | --- |
| Frogger Simple.app | Standalone overhead adaptation with simplified patrols and platforms | Sprites and overhead maps |
| Frogger.app (Classic 3D) | Original single-player engine | Source PC textures, 1152 × 720 default |
| Frogger Enhanced.app | Same engine binary and timing | 2× texture dimensions, 1440 × 900 default, 4× MSAA and perspective correction |

Simple uses the Game Files folder containing frogger.exe and frogpsx.mwd, plus optional imported music and
movies. Use arrows or WASD to hop, Space to start or pause and L for levels.
It has its own progress. Classic keeps the previous bundle ID and preferences.

The 3D editions share Engine/disc.bin (a raw image or symlink), engine save and completion log.
The picker imports the log on return from gameplay. Settings are separate
(local.ini for Classic and enhanced.ini for Enhanced) and seeded only once.
Both simulate gameplay at 30 Hz by default. Enhanced resamples decoded PC RGBA textures at upload
using alpha-aware Catmull-Rom interpolation with local bounds to limit halos.
It does not change on-disc data, geometry or create new source artwork.
If the upscaler cannot allocate a buffer it uses the original texture.

## Frame rate and cheats

In either 3D edition, use **Frame Rate** in the macOS menu bar to choose
30 (default), 60 or 120 FPS. The higher rates interpolate gameplay between
simulation ticks. Menus and movies have their own timing. The display refresh
rate and GPU workload can limit how many frames you see.

Use **Cheats** on the level stack or in single-player gameplay to unlock
zones or levels, toggle infinite lives, freeze the timer or disable collisions.
Any cheat suspends campaign saves and completion logging for the rest of
the engine session, even if toggled off. Press L while unpaused to restart
the engine at the selector with your saved progress. Cheats are unavailable
in 1981 Arcade. The original PC pause phrases also work, including
`NO MORE ROAD SPLATS` for infinite lives.

Run `python3 src/mac_engine/check_menu.py` after linking with a local
build-native/disc.bin to test menu actions and measure both 3D profiles.

## 1981 Arcade

In Classic 3D or Enhanced, press **1** for Solo or **2** for Take turns
at the rotating level selector. F10 opens Quick Launch with clickable Arcade buttons.
Both players use the same arrows. A lost life hands the keyboard to the
other player while they have lives left. Watch for the 1 UP or 2 UP banner.
The game tracks scores, lives, stages and rescued frogs separately for
each player. Press **L** to leave the run. Arcade wins do not count toward
the 33 single-player campaign stages.

## 3D controls

The 3D apps open the engine’s rotating level selector after the intro.
They read from the raw disc without loading the prototype’s PC installation.
Use Up and Down, Return to preview, then Return to play. F10 opens the
optional Quick Launch grid with direct access to all 33 stages. For the 3D
engine, choose your original raw PC disc image (tested with a 2352-byte
sector FROGGER.mdf). Keep the disc available if you use a symlink. No game data
is distributed with the port.

| Key | During a stage |
| --- | --- |
| Arrows | Hop |
| Return | Superhop or confirm |
| Right Control | Tongue (left Control also works on compact keyboards) |
| Right Shift | Croak |
| Apostrophe / semicolon | Rotate clockwise / counterclockwise where allowed |
| Escape | Pause or go back |
| L | Leave the current run for the rotating level selector while unpaused |
| F10 | Leave the current run for Quick Launch |

The PC defaults follow FROGGER.REG keyboard 0 and FRInput_default_key_map1
in src/game/PROJECT.C. Existing prototype key sets are migrated on launch.
The game uses depth testing on projected polygons only, leaving flat
overlays in draw order. Animated PC map textures use the current frame’s
limits so texture coordinates cannot wrap into the neighboring page.

The engine runs the upstream game code, including its camera, collision,
entity scripts and platform movement. The default is 30 Hz with seven
lives. The launcher stores a link to the image, local.ini, completed.txt
and engine saves under
`~/Library/Application Support/com.magsmagnoli.frogger.retro/Engine`.
It imports completions when you return, preserving existing picker checkmarks.
For a direct launch, use `open -n Frogger.app --args --stage 2` with a
one-based stage number in picker order.

The original code relies on 32-bit pointers. WASI Clang emits an intermediate
32-bit module. WABT converts it to C, then Apple Clang compiles it ahead
of time for arm64. The helper uses native SDL, OpenGL 4.1, OpenAL Soft and
AVFoundation. No Wine or browser is required. Keep Homebrew SDL and OpenAL
installed. The target is offline single-player. Network play, mod overlays,
HD texture replacement, SPU effects and in-engine movie decoding are unavailable.
The launcher handles videos separately.

## Optional PC disc music and videos

To import the 32-track Mode 2 PC release, keep FROGGER.mdf next to
FROGGER.mds. Run the following command with FFmpeg on PATH or supply
its executable with --ffmpeg.

```sh
python3 tools/import_mac_media.py "/path/to/FROGGER.mds"
```

The importer converts four Escape 130 movies to H.264/AAC and writes 31
stereo PCM tracks into ~/Library/Application Support/com.magsmagnoli.frogger.retro/Media.
Allow about 500 MiB of free space. Reimporting replaces these generated files.
The engine streams levels from the raw disc image. Media playback
uses AVFoundation and AVKit and needs no external player.

Space, Return or Esc skips the current movie. In the picker, V plays the
intro, B plays the logos, O plays the ending followed by credits, and C
plays credits. T toggles music separately from the M master mute.
The ending also plays when returning after the first recorded Jungle completion.
To include the native media test after importing, configure CMake with
-DFROGGER_TEST_MEDIA=ON.

## Build the 3D app

Use a logged-in Apple silicon desktop with Xcode Command Line Tools,
Python 3.10+ and Homebrew under /opt/homebrew. Extract the arm64 macOS
WASI SDK 35.0 archive under build-native so that
`build-native/wasi-sdk-35.0-arm64-macos/bin/clang` exists.
Run from the repository root.

```sh
brew install cmake sdl2 openal-soft wabt
cmake -S . -B build-arm64 -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_BUILD_TYPE=Release -DFROGGER_GAME_FILES="/path/to/Game Files" \
  -DCMAKE_PREFIX_PATH="$(brew --prefix openal-soft)"
cmake --build build-arm64 --parallel
bash src/mac_engine/aot.sh
bash src/mac_engine/link.sh
bash src/mac_engine/editions.sh build-arm64
open "build-arm64/editions/Frogger Enhanced.app"
```

CMake alone builds the older overhead prototype. The editions script builds
three signed bundles in the editions subdirectory and compares the two
3D binaries byte for byte. Repeat it after rebuilding.
Remove build-native/obj and build-native/inc for a fresh header rebuild.

## Verification

After setting up both paths in the launcher, run the following from the root.

```sh
ctest --test-dir build-arm64 --output-on-failure
build-arm64/editions/Frogger.app/Contents/MacOS/Frogger --test3d
"build-arm64/editions/Frogger Enhanced.app/Contents/MacOS/Frogger" --test3d
cp src/mac_engine/engine.ini build-native/local.ini
ln -s "/path/to/FROGGER.mdf" build-native/disc.bin
python3 src/mac_engine/check.py
python3 src/mac_engine/check.py --enhanced
python3 src/mac_engine/check.py --checkpoints
python3 src/mac_engine/check_arcade.py
python3 src/mac_engine/check_selector.py
```

Skip the link command if the image is already linked. CTest covers the
prototype, PsyCross smoke test and optional imported media. The packaged
test checks launcher handoff, 180 rendered frames and return to the picker.
The selector test checks preview, level start with seven lives, Return, Escape
and the Volcano 1 gear texture in both render profiles. The Python tests use hidden windows and isolated saves. The first sends
Up through the keyboard mapper, checks movement and heap health, then
tests a turtle ride and traffic death with respawn in Retro 1.
The enhanced run checks that the same tests pass with texture upscaling enabled.
The checkpoint run uses the upstream five_frog_complete script. It moves directly
to checkpoint coordinates, forces a death after the second rescue and
checks all five bits and the results page or Jungle endgame mode. This cannot verify route
difficulty, timing or end-to-end playability. Append map codes such as
ORG1 or CAV1 to restrict either run.
