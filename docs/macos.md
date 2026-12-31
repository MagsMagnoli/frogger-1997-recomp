# macOS development

The experimental Cocoa app plays Retro 01 using the original PC map and terrain
textures. Choose the folder containing frogger.exe and frogpsx.mwd at first
launch. The app reads the files as data and remembers the directory. It expects
the 746-entry PC resource index and does not need a disc image.

Use arrows or WASD to hop, Space to pause, M to mute and R to restart.
Reach each gold frog before the timer runs out. Logs and turtles carry you
sideways. The app rasterizes the PC model meshes into sprites at startup. It reads
textures from VLO archives and plays the original hop, impact, drowning,
rescue, timeout and level completion samples from the GENERIC bank.
The player uses the multiplayer frog mesh. Camera, lighting, animation,
terrain placement, collision widths and turtle routes are approximate.
Continuous CD audio, RPL videos, other levels, diving and multiplayer are
not implemented.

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

The optional retro_playthrough test searches for a route to all five goals.
Omit FROGGER_GAME_FILES to skip this test.

The psycross_smoke test checks a GPU packet pointer round trip, the PsyCross timer, an SDL
OpenGL 4.1 core context with pixel readback, and an OpenAL Soft context using
the null driver. It does not run the full renderer, play sound, or load a level.
Some library functions still emit pointer conversion warnings on 64-bit hosts.
The static archive also references Windows host callbacks that a future
application target must provide.
