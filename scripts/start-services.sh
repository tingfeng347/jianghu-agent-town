#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source scripts/rpc-env.sh
exec python3 -B scripts/run-services.py "$@"
