#!/bin/bash
# Run from the repo root after building the launcher and the engine.
set -eu
bundle="${1:?pass the path to Frogger.app}"
test -x "$bundle/Contents/MacOS/Frogger"
mkdir -p "$bundle/Contents/Resources"
install -m 755 build-native/engine "$bundle/Contents/MacOS/Frogger3D"
install -m 644 src/mac_engine/engine.ini "$bundle/Contents/Resources/engine.ini"
codesign --force --deep --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
