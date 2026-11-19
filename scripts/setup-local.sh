#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
mkdir -p .local/include/nlohmann .local/temp
export TMPDIR="$PWD/.local/temp"

for tool in g++ make curl dpkg-deb sha256sum python3; do
    command -v "$tool" >/dev/null || { echo "Required tool is missing: $tool" >&2; exit 1; }
done
if ! command -v cmake >/dev/null && [[ ! -x .local/cmake/cmake/data/bin/cmake ]]; then
    echo 'Provide CMake 3.16+ in PATH or .local/cmake.' >&2
    exit 1
fi
if [[ ! -f /usr/include/sqlite3.h && ! -f .local/sqlite3/usr/include/sqlite3.h ]]; then
    echo 'Provide the SQLite development files (Ubuntu libsqlite3-dev).' >&2
    exit 1
fi

header=.local/include/nlohmann/json.hpp
digest=9bea4c8066ef4a1c206b2be5a36302f8926f7fdc6087af5d20b417d0cf103ea6
if ! printf '%s  %s\n' "$digest" "$header" | sha256sum --check --status 2>/dev/null; then
    curl --fail --silent --show-error --location --retry 3 --connect-timeout 10 --max-time 80 \
        --output "$header.part" https://raw.githubusercontent.com/nlohmann/json/v3.11.3/single_include/nlohmann/json.hpp
    printf '%s  %s\n' "$digest" "$header.part" | sha256sum --check --status
    mv -- "$header.part" "$header"
fi

bash scripts/rpc-setup.sh
bash scripts/build-local.sh
