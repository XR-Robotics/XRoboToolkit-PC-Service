#!/bin/bash
# Bundle the Qt GUI runtime used by the QML demos (RobotDemoQt, RobotDataRecorder)
# into the package tree, for the non-headless arm64 package.
#
# Usage: deploy_qt_gui.sh <qt_dir> <app_dir> <extra_lib_dir> <qml_source_dir>...
#   qt_dir          Qt installation, e.g. /opt/Qt/6.7.3/gcc_arm64
#   app_dir         the package tree's opt/apps/roboticsservice
#   extra_lib_dir   other libraries that may be bundled (Redistributable/linux_aarch64)
#   qml_source_dir  directories whose .qml files are scanned for imports
#
# The layout follows Qt's relocatable prefix (lib/, plugins/, qml/): Qt finds its
# plugins and QML modules relative to lib/libQt6Core.so.6, so no qt.conf is needed.
set -euo pipefail

QT_DIR=$1
APP_DIR=$2
EXTRA_LIB_DIR=$3
shift 3

# Plugins a desktop QML app may load: windowing (X11 and Wayland), OpenGL
# integration, theming, input methods, image formats and multimedia.
# Multimedia uses the GStreamer backend: GStreamer 1.0 is ABI-stable across Ubuntu
# 22.04 and 24.04, while Qt's arm64 FFmpeg plugin needs FFmpeg 4 (22.04 only).
PLUGIN_DIRS="platforms xcbglintegrations egldeviceintegrations platformthemes
             platforminputcontexts imageformats iconengines
             wayland-decoration-client wayland-graphics-integration-client wayland-shell-integration"
MULTIMEDIA_PLUGINS="libgstreamermediaplugin.so"

is_elf() { [ "$(head -c 4 "$1" 2>/dev/null | tail -c 3)" = "ELF" ]; }

echo "Bundling QML modules..."
ROOT_ARGS=()
for src in "$@"; do ROOT_ARGS+=(-rootPath "$src"); done
MODULES=$("$QT_DIR/libexec/qmlimportscanner" "${ROOT_ARGS[@]}" -importPath "$QT_DIR/qml" |
    python3 -c '
import json, sys
qml_root = sys.argv[1].rstrip("/") + "/"
for entry in json.load(sys.stdin):
    path = entry.get("path", "")
    if entry.get("type") == "module" and path.startswith(qml_root):
        print(path[len(qml_root):])
' "$QT_DIR/qml" | sort -u)

for module in $MODULES; do
    echo "  qml/$module"
    src="$QT_DIR/qml/$module"
    # Copy the module's files, but not nested directories that are modules of their
    # own: those are bundled only if the scanner lists them.
    (cd "$src" && find . -mindepth 1 \( -type d -exec test -f '{}/qmldir' \; -prune \) -o -type f -print) |
    while read -r f; do
        mkdir -p "$APP_DIR/qml/$module/$(dirname "$f")"
        cp -a "$src/$f" "$APP_DIR/qml/$module/$f"
    done
done

echo "Bundling Qt plugins..."
for d in $PLUGIN_DIRS; do
    if [ -d "$QT_DIR/plugins/$d" ]; then
        mkdir -p "$APP_DIR/plugins/$d"
        cp -a "$QT_DIR/plugins/$d/." "$APP_DIR/plugins/$d/"
    fi
done
mkdir -p "$APP_DIR/plugins/multimedia"
for p in $MULTIMEDIA_PLUGINS; do
    cp -a "$QT_DIR/plugins/multimedia/$p" "$APP_DIR/plugins/multimedia/"
done

echo "Bundling the libraries they need..."
SEARCH_PATH="$APP_DIR/lib:$APP_DIR:$APP_DIR/SDK/arm64:$QT_DIR/lib:$EXTRA_LIB_DIR"
DEPS=$(find "$APP_DIR" -type f | while read -r f; do
    if is_elf "$f"; then LD_LIBRARY_PATH="$SEARCH_PATH" ldd "$f" 2>/dev/null || true; fi
done)

echo "$DEPS" | awk '$2 == "=>" && $3 ~ /^\// {print $3}' | sort -u | while read -r lib; do
    case "$lib" in
        "$QT_DIR/lib/"*|"$EXTRA_LIB_DIR/"*)
            name=$(basename "$lib")
            if [ ! -e "$APP_DIR/lib/$name" ]; then
                cp -L "$lib" "$APP_DIR/lib/$name"
                echo "  lib/$name"
            fi
            ;;
    esac
done

MISSING=$(echo "$DEPS" | awk '$3 == "not" {print $1}' | sort -u | tr '\n' ' ')
echo "Not bundled (from the target system, or used only by optional plugins): ${MISSING:-none}"
