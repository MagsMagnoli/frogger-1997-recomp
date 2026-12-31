#!/bin/bash
set -e
python3 src/mac_engine/wrappers.py
cd build-native
clang -I. -I/opt/homebrew/include -fobjc-arc -O1 -c ../src/mac_engine/music.m -o music.o
clang -O1 -g -I. -I/opt/homebrew/include -I/opt/homebrew/include/SDL2 -I/opt/homebrew/opt/openal-soft/include -I/opt/homebrew/opt/wabt/share/wabt/wasm2c ../src/mac_engine/host.c core_*.o music.o -framework Cocoa -framework AVFoundation -o engine -L/opt/homebrew/lib -L/opt/homebrew/opt/openal-soft/lib -lSDL2 -lopenal -lwasm-rt-impl -framework OpenGL -Wl,-stack_size,0x2000000
