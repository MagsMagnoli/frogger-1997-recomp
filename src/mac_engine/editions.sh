#!/bin/bash
# Package one launcher and one engine as three independent macOS bundles.
set -eu
build="${1:?pass the CMake build directory}"
launcher="$build/Frogger.app/Contents/MacOS/Frogger"
test -x "$launcher"
test -x build-native/engine
out="$build/editions"
mkdir -p "$out"
for edition in "Classic 3D" Simple Enhanced; do
  case "$edition" in
    "Classic 3D") name=Frogger; id=retro ;;
    Simple) name="Frogger Simple"; id=simple ;;
    Enhanced) name="Frogger Enhanced"; id=enhanced ;;
  esac
  app="$out/$name.app"
  contents="$app/Contents"
  mkdir -p "$contents/MacOS" "$contents/Resources"
  install -m 755 "$launcher" "$contents/MacOS/Frogger"
  plist="$contents/Info.plist"
  cp "$build/Frogger.app/Contents/Info.plist" "$plist"
  plutil -replace CFBundleIdentifier -string "com.magsmagnoli.frogger.$id" "$plist"
  plutil -replace CFBundleName -string "$name" "$plist"
  plutil -replace FroggerEdition -string "$edition" "$plist"
  if [[ "$edition" == Simple ]]; then
    test ! -e "$contents/MacOS/Frogger3D"
  else
    install -m 755 build-native/engine "$contents/MacOS/Frogger3D"
    if [[ "$edition" == Enhanced ]]; then
      bash src/mac_engine/enhanced.sh >"$contents/Resources/engine.ini"
    else
      cp src/mac_engine/engine.ini "$contents/Resources/engine.ini"
    fi
  fi
  codesign --force --deep --sign - "$app"
  codesign --verify --deep --strict "$app"
done
cmp "$out/Frogger.app/Contents/MacOS/Frogger3D" "$out/Frogger Enhanced.app/Contents/MacOS/Frogger3D"
