# macOS development

The macOS target builds the PsyCross static library and a standalone smoke test.
The game executable still depends on Windows. No disc is needed for this test.

From a logged-in macOS desktop with Xcode Command Line Tools and Homebrew, run

```sh
brew install cmake sdl2 openal-soft
cmake -S . -B build-arm64 -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_PREFIX_PATH="$(brew --prefix openal-soft)"
cmake --build build-arm64 --parallel
ctest --test-dir build-arm64 --output-on-failure
```

The test checks a GPU packet pointer round trip, the PsyCross timer, an SDL
OpenGL 4.1 core context with pixel readback, and an OpenAL Soft context using
the null driver. It does not run the full renderer, play sound, or load a level.
Some library functions still emit pointer conversion warnings on 64-bit hosts.
The static archive also references Windows host callbacks that a future
application target must provide.
