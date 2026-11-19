#!/usr/bin/env bash
# Source this from WSL before building or launching the gRPC services.
rpc_project="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
rpc_prefix="$rpc_project/.local/grpc/usr"
export LD_LIBRARY_PATH="$rpc_prefix/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PYTHONPATH="$rpc_project/build/rpc-python:$rpc_project/.local/grpc-wheel:$rpc_prefix/lib/python3/dist-packages${PYTHONPATH:+:$PYTHONPATH}"
unset rpc_project rpc_prefix
