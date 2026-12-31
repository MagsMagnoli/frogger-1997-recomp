#!/bin/bash
set -e
python3 src/mac_engine/build.py
cd build-native
wasm2c --num-outputs=12 -n core core.wasm -o core.c
printf '%s\n' core_*.c | xargs -n1 -P 8 clang -I/opt/homebrew/include -O1 -gline-tables-only -c
