#!/bin/bash
# Build RoboticsServiceProcess and the arm64 .deb inside an Ubuntu 22.04 container
# (docker/Dockerfile.aarch64), so the result runs on Jetson Orin (JetPack 6) as well
# as newer Jetsons such as Thor (JetPack 7), whatever OS the build host runs.
#
# Usage: ./docker_build_aarch64.sh [--clean] [overseas] [BUILD_NUM] [--no-package]
#   --clean, overseas and BUILD_NUM are passed to qt-gcc_aarch64.sh.
#   --clean also discards the incremental package tree.
#   --no-package builds without running Package/debPackAArch64/setup.sh.
# Output: bin/ and Package/output/XRoboToolkit-PC-Service-headless_<version>_arm64.deb
set -euo pipefail

DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$DIR/.." && pwd)
IMAGE=${IMAGE:-xrobotoolkit-pc-service-build:jammy-qt6.7.3}

if [ "$(uname -m)" != "aarch64" ]; then
    echo "This script builds natively for aarch64; run it on an arm64 host (e.g. Orin or Thor)." >&2
    exit 1
fi

BUILD_ARGS=()
PACKAGE=true
CLEAN=false
for arg in "$@"; do
    case "$arg" in
        --no-package) PACKAGE=false ;;
        --clean) CLEAN=true; BUILD_ARGS+=("$arg") ;;
        *) BUILD_ARGS+=("$arg") ;;
    esac
done

docker build -t "$IMAGE" -f "$DIR/docker/Dockerfile.aarch64" "$DIR/docker"

if [ "$CLEAN" = true ]; then
    rm -rf "$DIR/Package/debPackAArch64/package_arm64"
fi

# The repo is mounted at the same path as on the host, so CMakeCache.txt paths stay valid.
docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e HOME=/tmp \
    -e CMAKE_BUILD_PARALLEL_LEVEL="$(nproc)" \
    -e PACKAGE="$PACKAGE" \
    -v "$REPO:$REPO" \
    -w "$DIR" \
    "$IMAGE" \
    bash -c 'set -e
             bash ./qt-gcc_aarch64.sh "$@"
             if [ "$PACKAGE" = true ]; then bash Package/debPackAArch64/setup.sh; fi' \
    _ "${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}"
