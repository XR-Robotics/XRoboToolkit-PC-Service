#!/bin/bash
# Build RoboticsServiceProcess and the arm64 .deb inside an Ubuntu 22.04 container
# (docker/Dockerfile.aarch64), so the result runs on Jetson Orin (JetPack 6) as well
# as newer Jetsons such as Thor (JetPack 7), whatever OS the build host runs.
#
# Usage: ./docker_build_aarch64.sh [--headless] [--demos] [--clean] [overseas] [BUILD_NUM] [--no-package]
#   (default)     full package: service plus the demos; the desktop icon opens the
#                 Unity 3D demo (x86_64, run through the bundled box64).
#                 -> Package/output/XRoboToolkit-PC-Service_<version>_arm64.deb
#   --headless    background service only (plus ConsoleDemo): no desktop icon, no GUI demos.
#                 -> Package/output/XRoboToolkit-PC-Service-headless_<version>_arm64.deb
#   --demos       first rebuild the Qt GUI demos (RobotDemoQt, RobotDataRecorder) from
#                 SDKDemo/CppSrc; this updates the prebuilt copies in
#                 Redistributable/linux_aarch64, which are tracked in git.
#   --clean, overseas and BUILD_NUM are passed to qt-gcc_aarch64.sh.
#   --clean also discards the incremental package trees.
#   --no-package  builds bin/ without running Package/debPackAArch64/setup.sh.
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
PACKAGE_ARGS=""
DEMOS=false
for arg in "$@"; do
    case "$arg" in
        --no-package) PACKAGE=false ;;
        --headless) PACKAGE_ARGS="--headless" ;;
        --demos) DEMOS=true ;;
        --clean) CLEAN=true; BUILD_ARGS+=("$arg") ;;
        *) BUILD_ARGS+=("$arg") ;;
    esac
done

docker build -t "$IMAGE" -f "$DIR/docker/Dockerfile.aarch64" "$DIR/docker"

if [ "$CLEAN" = true ]; then
    rm -rf "$DIR/Package/debPackAArch64/package_arm64" "$DIR/Package/debPackAArch64/package_arm64_headless"
fi

# The repo is mounted at the same path as on the host, so CMakeCache.txt paths stay valid.
docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e HOME=/tmp \
    -e CMAKE_BUILD_PARALLEL_LEVEL="$(nproc)" \
    -e PACKAGE="$PACKAGE" \
    -e PACKAGE_ARGS="$PACKAGE_ARGS" \
    -e DEMOS="$DEMOS" \
    -v "$REPO:$REPO" \
    -w "$DIR" \
    "$IMAGE" \
    bash -c 'set -e
             DEMO_BINS="Redistributable/linux_aarch64/RobotDemoQt Redistributable/linux_aarch64/RobotDataRecorder"
             if [ "$DEMOS" = true ]; then
                 bash SDKDemo/CppSrc/RobotDemoQt/build_aarch64.sh --clean
                 bash SDKDemo/CppSrc/RobotDataRecorder/build_aarch64.sh --clean
                 # The build dirs sit inside SDKDemo/CppSrc, which the main build copies
                 # into bin/ (and so into the package); drop them once the binaries exist.
                 rm -rf SDKDemo/CppSrc/RobotDemoQt/build SDKDemo/CppSrc/RobotDataRecorder/build \
                        bin/SDKDemo/CppSrc/RobotDemoQt/build bin/SDKDemo/CppSrc/RobotDataRecorder/build
             fi
             bash ./qt-gcc_aarch64.sh "$@"
             # bin/ only receives the demos when RoboticsServiceProcess relinks.
             if [ "$DEMOS" = true ]; then cp -f $DEMO_BINS bin/; fi
             if [ "$PACKAGE" = true ]; then bash Package/debPackAArch64/setup.sh $PACKAGE_ARGS; fi' \
    _ "${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}"
