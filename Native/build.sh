#!/bin/zsh
# Builds the Windows parts of Winery (winerypointer.dll and winerylaunch.exe, 64- and 32-bit)
# into the folder given as $1 (default: .build/native). Needs mingw-w64: brew install mingw-w64
set -euo pipefail
cd "$(dirname "$0")"
OUT=${1:-../.build/native}
FLAGS=(-O2 -Wall -Wextra -s -static-libgcc -Wl,--no-insert-timestamp)

for arch in x64 x32; do
  [[ $arch == x64 ]] && CC=x86_64-w64-mingw32-gcc || CC=i686-w64-mingw32-gcc
  if ! command -v $CC >/dev/null; then
    echo "$CC not found (brew install mingw-w64)" >&2
    exit 1
  fi
  mkdir -p "$OUT/$arch"
  $CC $FLAGS -shared -o "$OUT/$arch/winerypointer.dll" winerypointer.c -lpsapi
  $CC $FLAGS -municode -mwindows -o "$OUT/$arch/winerylaunch.exe" winerylaunch.c -lpsapi
  if [[ ${WINERY_NATIVE_TESTS:-0} == 1 ]]; then
    $CC $FLAGS -o "$OUT/$arch/pointertest.exe" test/pointertest.c
  fi
done
