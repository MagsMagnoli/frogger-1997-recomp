# macOS development

The experimental Cocoa app adapts 33 single-player maps from nine worlds for a top-down arcade campaign. Choose the folder containing frogger.exe and frogpsx.mwd at first
launch. The app reads the files as data and remembers the directory. It expects
the 746-entry PC resource index and does not need a disc image.

Click a stage or select it with the arrow keys and Return. L opens the level
picker and Esc toggles it. Use arrows or WASD to hop, Space to pause, M to
mute and R to restart. Rescue five frogs and press Return to continue.
The app remembers completed levels and the last selected stage in macOS
preferences. All stages are available from the start.

The five Retro stages use the map traffic, checkpoint positions and timers.
The other 28 stages use a scrolling overhead view. H highlights a path
to the nearest remaining goal. The route ignores moving hazards. Avoid
red tiles and red patrols. Green pads cross gaps. These maps flatten
multiple elevations into a grid, add pads where scripted traversal would
be needed, and use simplified patrols along straight map segments.
Original entity scripts and special movement mechanics are absent.

The app rasterizes the PC model meshes into sprites at startup. It reads
textures from VLO archives and plays the original hop, impact, drowning,
rescue, timeout and level completion samples from the GENERIC bank.
The player uses the multiplayer frog mesh. Camera, lighting, animation,
terrain placement, collision widths and turtle routes are approximate.
Diving and multiplayer are not implemented.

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
The app still reads level data from the Game Files directory. Media playback
uses AVFoundation and AVKit and needs no external player.

Space, Return or Esc skips the current movie. In the picker, V plays the
intro, B plays the logos, O plays the ending followed by credits, and C
plays credits. T toggles music separately from the M master mute.
The ending also plays when advancing from the final stage.
To include the native media test after importing, configure CMake with
-DFROGGER_TEST_MEDIA=ON.

## Building

The upstream game engine still requires Windows. The separate PsyCross target
is for ongoing engine portability work. The Cocoa app uses only system
frameworks at runtime.

From a logged-in macOS desktop with Xcode Command Line Tools and Homebrew, run

```sh
brew install cmake sdl2 openal-soft
cmake -S . -B build-arm64 -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_BUILD_TYPE=Release -DFROGGER_GAME_FILES="/path/to/Game Files" \
  -DCMAKE_PREFIX_PATH="$(brew --prefix openal-soft)"
cmake --build build-arm64 --parallel
ctest --test-dir build-arm64 --output-on-failure
open build-arm64/Frogger.app
```

The optional campaign_playthrough test searches for routes to all 165 goals.
The campaign_render test loads and draws every stage. Omit FROGGER_GAME_FILES
to skip these tests.

The psycross_smoke test checks a GPU packet pointer round trip, the PsyCross timer, an SDL
OpenGL 4.1 core context with pixel readback, and an OpenAL Soft context using
the null driver. It does not run the full renderer, play sound, or load a level.
Some library functions still emit pointer conversion warnings on 64-bit hosts.
The static archive also references Windows host callbacks that a future
application target must provide.
