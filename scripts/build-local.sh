#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root="$PWD"
mkdir -p .local/temp
export TMPDIR="$root/.local/temp"
export PYTHONDONTWRITEBYTECODE=1
cmake=cmake
ctest=ctest
if [[ -x .local/cmake/cmake/data/bin/cmake ]]; then
    cmake="$root/.local/cmake/cmake/data/bin/cmake"
    ctest="$root/.local/cmake/cmake/data/bin/ctest"
fi
sqlite_options=()
if [[ -f .local/sqlite3/usr/include/sqlite3.h ]]; then
    sqlite_options=(
        "-DSQLite3_INCLUDE_DIR=$root/.local/sqlite3/usr/include"
        "-DSQLite3_LIBRARY=/usr/lib/x86_64-linux-gnu/libsqlite3.so.0"
    )
fi
"$cmake" -S server -B build/server -DCMAKE_BUILD_TYPE=Debug "${sqlite_options[@]}"
"$cmake" --build build/server --parallel 2
"$ctest" --test-dir build/server --output-on-failure
