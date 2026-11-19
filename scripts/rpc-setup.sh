#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root="$PWD"
prefix="$root/.local/grpc"
archives="$root/.local/downloads/grpc"
mkdir -p "$prefix" "$archives" "$root/.local/temp" "$root/build/rpc-python"
export TMPDIR="$root/.local/temp"

if [[ "$(dpkg --print-architecture)" != amd64 ]]; then
    echo "The WSL gRPC bootstrap requires an amd64 Ubuntu image." >&2
    exit 1
fi
. /etc/os-release
if [[ "${ID:-}" != ubuntu || "${VERSION_CODENAME:-}" != jammy ]]; then
    echo "The WSL gRPC bootstrap requires Ubuntu 22.04 (jammy)." >&2
    exit 1
fi

packages=(
    libgrpc++-dev libgrpc++1 libgrpc-dev libgrpc10
    libprotobuf-dev libprotobuf23 libprotobuf-lite23 libprotoc23
    protobuf-compiler protobuf-compiler-grpc
    libabsl20210324 libc-ares2 libre2-9
    python3-protobuf python3-six python3-pkg-resources
)
mirror="${RPC_UBUNTU_MIRROR:-https://mirrors.tuna.tsinghua.edu.cn/ubuntu}"

fetch_package() {
    local package="$1" metadata filename checksum archive
    metadata="$(apt-cache --no-all-versions show "$package")"
    filename="$(awk '/^Filename:/ { print $2; exit }' <<< "$metadata")"
    checksum="$(awk '/^SHA256:/ { print $2; exit }' <<< "$metadata")"
    if [[ ! "$filename" =~ ^pool/ || ! "$checksum" =~ ^[0-9a-f]{64}$ ]]; then
        echo "Ubuntu package metadata unavailable for $package" >&2
        return 1
    fi
    filename="${filename//+/%2B}"
    archive="$archives/$package.deb"
    if [[ ! -f "$archive" ]] || ! printf '%s  %s\n' "$checksum" "$archive" | sha256sum --check --status; then
        curl --fail --silent --show-error --location --retry 2 --connect-timeout 10 \
            --max-time 90 --output "$archive.part" "$mirror/$filename"
        printf '%s  %s\n' "$checksum" "$archive.part" | sha256sum --check --status
        mv -- "$archive.part" "$archive"
    fi
}

pids=()
for package in "${packages[@]}"; do
    fetch_package "$package" &
    pids+=("$!")
done
failed=0
for pid in "${pids[@]}"; do
    if ! wait "$pid"; then failed=1; fi
done
if (( failed )); then exit 1; fi

for package in "${packages[@]}"; do
    dpkg-deb -x "$archives/$package.deb" "$prefix"
done

# Jammy's system-built Python gRPC can hang during server initialization on WSL.
# The manylinux wheel uses its own gRPC core and interoperates with the C++ client.
export PIP_CACHE_DIR="$root/.local/grpc-wheel-cache"
python3 -B -m pip --isolated install --disable-pip-version-check --no-compile \
    --only-binary=:all: --require-hashes --upgrade --cache-dir "$PIP_CACHE_DIR" --target "$root/.local/grpc-wheel" \
    --index-url "${RPC_PYPI_INDEX:-https://pypi.tuna.tsinghua.edu.cn/simple}" \
    -r "$root/agent/requirements-rpc.txt"

source "$root/scripts/rpc-env.sh"
"$prefix/usr/bin/protoc" -I "$root/proto" \
    --python_out="$root/build/rpc-python" \
    --grpc_python_out="$root/build/rpc-python" \
    --plugin="protoc-gen-grpc_python=$prefix/usr/bin/grpc_python_plugin" \
    "$root/proto/agent.proto"
python3 -B -c 'import grpc, agent_pb2, agent_pb2_grpc; print("Python gRPC " + grpc.__version__)'
"$prefix/usr/bin/protoc" --version
