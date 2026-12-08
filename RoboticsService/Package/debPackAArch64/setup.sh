#!/bin/bash
echo "开始为ARM64架构构建增量包..."
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
echo $DIR

# Usage: setup.sh [--headless]
#   default     full package: the desktop icon opens the Unity 3D demo (run3D.sh), an
#               x86_64 build run through the bundled box64; the Qt 2D demo (run2D.sh) is
#               included too. Needs QT_GCC_ARM64 (Qt install path) and BOX64_DIR (a
#               directory with box64 and its LICENSE; docker/Dockerfile.aarch64 builds it).
#   --headless  background service only (plus ConsoleDemo), with no desktop icon and
#               no GUI demos; start it with /opt/apps/roboticsservice/runService.sh.
VARIANT=full
for arg in "$@"; do
    if [ "$arg" = "--headless" ]; then
        VARIANT=headless
    fi
done
echo "包类型 (variant): $VARIANT"

# Each variant has its own incremental tree, so files from one never end up in the other.
if [ "$VARIANT" = "headless" ]; then
    PKG=$DIR/package_arm64_headless
else
    PKG=$DIR/package_arm64
    QT_GCC_ARM64=${QT_GCC_ARM64:-/home/orin_pico/Qt/6.7.3/gcc_arm64}
    if [ ! -f "$QT_GCC_ARM64/lib/libQt6Core.so.6" ]; then
        echo "错误：未找到 Qt ($QT_GCC_ARM64)。请设置 QT_GCC_ARM64，或使用 --headless。" >&2
        exit 1
    fi
    if [ ! -x "$BOX64_DIR/box64" ]; then
        echo "错误：未找到 box64 (BOX64_DIR=$BOX64_DIR)。请设置 BOX64_DIR，或使用 --headless。" >&2
        exit 1
    fi
fi

# 只在必要时创建目录结构
if [ ! -d "$PKG" ]; then
    echo "创建目录结构..."
    mkdir -p $PKG/opt/apps/roboticsservice
    mkdir -p $PKG/usr/share/applications
    mkdir -p $PKG/usr/share/icons
    mkdir -p $PKG/DEBIAN
    echo "目录结构已创建。"
else
    echo "使用现有目录结构。"
fi

# 检查控制文件是否已复制
if [ ! -f "$PKG/DEBIAN/control" ]; then
    echo "复制控制文件..."
    cp $DIR/control $PKG/DEBIAN/control
    cp $DIR/postinst $PKG/DEBIAN/
    cp $DIR/postrm $PKG/DEBIAN/
    cp $DIR/prerm $PKG/DEBIAN/
    # 确保脚本有执行权限
    chmod +x $PKG/DEBIAN/postinst
    chmod +x $PKG/DEBIAN/postrm
    chmod +x $PKG/DEBIAN/prerm
    echo "控制文件已复制。"
else
    echo "控制文件已存在，检查更新..."
    # 检查控制文件是否有更新
    if [ "$DIR/control" -nt "$PKG/DEBIAN/control" ]; then
        echo "更新控制文件..."
        cp $DIR/control $PKG/DEBIAN/control
    fi
    if [ "$DIR/postinst" -nt "$PKG/DEBIAN/postinst" ]; then
        echo "更新postinst脚本..."
        cp $DIR/postinst $PKG/DEBIAN/
        chmod +x $PKG/DEBIAN/postinst
    fi
    if [ "$DIR/postrm" -nt "$PKG/DEBIAN/postrm" ]; then
        echo "更新postrm脚本..."
        cp $DIR/postrm $PKG/DEBIAN/
        chmod +x $PKG/DEBIAN/postrm
    fi
    if [ "$DIR/prerm" -nt "$PKG/DEBIAN/prerm" ]; then
        echo "更新prerm脚本..."
        cp $DIR/prerm $PKG/DEBIAN/
        chmod +x $PKG/DEBIAN/prerm
    fi
fi

if [ "$VARIANT" = "full" ]; then
    # System libraries the bundled Qt GUI runtime loads (X11/xcb, EGL/GL, fonts, Wayland,
    # PulseAudio, GStreamer). The package names are the same on Ubuntu 22.04 and 24.04.
    GUI_DEPENDS="libx11-6, libx11-xcb1, libsm6, libice6, \
libxcb1, libxcb-glx0, libxcb-icccm4, libxcb-image0, libxcb-keysyms1, libxcb-randr0, \
libxcb-render0, libxcb-render-util0, libxcb-shape0, libxcb-shm0, libxcb-sync1, \
libxcb-xfixes0, libxcb-xkb1, libxkbcommon0, libxkbcommon-x11-0, libegl1, libgl1, libopengl0, \
libfontconfig1, libfreetype6, libwayland-client0, libwayland-cursor0, libwayland-egl1, \
libpulse0, libgstreamer1.0-0, libgstreamer-plugins-base1.0-0, libgstreamer-gl1.0-0, \
libgstreamer-plugins-good1.0-0"
    # The Unity 3D demo under box64: x86_64 libgcc_s/libstdc++, and the native libraries
    # box64 loads for it (X11 extensions, D-Bus).
    UNITY_DEPENDS="libgcc-s1-amd64-cross, libstdc++6-amd64-cross, libxext6, libxrandr2, \
libxcursor1, libxinerama1, libxi6, libxrender1, libxss1, libxxf86vm1, libdbus-1-3"
    GUI_DEPENDS="$GUI_DEPENDS, $UNITY_DEPENDS"
    sed -i "s/^Depends:.*/Depends: $GUI_DEPENDS/" $PKG/DEBIAN/control
    # The demo's labels are Chinese; without a CJK font they render as boxes.
    sed -i '/^Recommends:/d' $PKG/DEBIAN/control
    sed -i '/^Depends:/a Recommends: fonts-noto-cjk' $PKG/DEBIAN/control
fi

if [ "$VARIANT" = "headless" ]; then
    # The headless package has no window, so it installs no launcher icon (desktop entry
    # or icon images); start the service with runService.sh. postinst only refreshes
    # icon and menu caches, so it is left out too.
    echo "headless：不安装桌面图标。"
    rm -rf $PKG/usr
    rm -f $PKG/DEBIAN/postinst
else
    # 检查桌面文件是否已复制或有更新
    if [ ! -f "$PKG/usr/share/applications/roboticsservice.desktop" ] || [ "$DIR/roboticsservice.desktop" -nt "$PKG/usr/share/applications/roboticsservice.desktop" ]; then
        echo "复制/更新桌面文件..."
        cp $DIR/roboticsservice.desktop $PKG/usr/share/applications/
        echo "桌面文件已复制/更新。"
    fi
    # The full package's icon opens the Unity 3D demo (it also starts the service), as on
    # Windows and Linux x86_64. Applied on every run, since the tree is incremental.
    sed -i 's#^Exec=.*#Exec=/opt/apps/roboticsservice/run3D.sh#' $PKG/usr/share/applications/roboticsservice.desktop

    # 检查图标是否已复制
    if [ ! -d "$PKG/usr/share/icons/hicolor" ] || [ "$DIR/hicolor" -nt "$PKG/usr/share/icons/hicolor" ]; then
        echo "复制/更新图标..."
        cp -rf $DIR/hicolor $PKG/usr/share/icons/
        echo "图标已复制/更新。"
    fi
fi

# 检查脚本文件是否已复制或有更新
# The headless package has no Qt GUI runtime, so it ships only the service launcher.
SCRIPTS="runService.sh"
if [ "$VARIANT" = "full" ]; then
    SCRIPTS="$SCRIPTS run2D.sh runRobotDataRecorder.sh run3D.sh"
fi
for script in $SCRIPTS; do
    if [ ! -f "$PKG/opt/apps/roboticsservice/$script" ] || [ "$DIR/$script" -nt "$PKG/opt/apps/roboticsservice/$script" ]; then
        echo "复制/更新 $script..."
        cp $DIR/$script $PKG/opt/apps/roboticsservice/
        # 确保脚本有执行权限
        chmod +x $PKG/opt/apps/roboticsservice/$script
        echo "$script 已复制/更新。"
    fi
done

# 检查二进制文件是否需要更新
BIN_DIR="$DIR/../../bin"
TARGET_DIR="$PKG/opt/apps/roboticsservice"

# 始终复制二进制文件，确保包含最新的可执行文件
echo "复制二进制文件..."
# 确保目标目录存在
mkdir -p $TARGET_DIR
# 复制所有二进制文件和依赖项
cp -rf $BIN_DIR/* $TARGET_DIR/
# 确保主可执行文件存在并有执行权限
if [ -f "$BIN_DIR/RoboticsServiceProcess" ]; then
    cp -f $BIN_DIR/RoboticsServiceProcess $TARGET_DIR/
    chmod +x $TARGET_DIR/RoboticsServiceProcess
    echo "主可执行文件 RoboticsServiceProcess 已复制并设置为可执行。"
else
    echo "警告：在 $BIN_DIR 中未找到主可执行文件 RoboticsServiceProcess！"
fi
# The demo binaries are stored without the executable bit in the repository.
for demo in ConsoleDemo RobotDemoQt RobotDataRecorder; do
    if [ -f "$TARGET_DIR/$demo" ]; then
        chmod +x $TARGET_DIR/$demo
    fi
done
if [ "$VARIANT" = "headless" ]; then
    # The Qt GUI demos need Qt Gui/Qml, which only the full package bundles. Removing
    # their launchers here also cleans trees built before this change.
    rm -f $TARGET_DIR/RobotDemoQt $TARGET_DIR/RobotDataRecorder \
          $TARGET_DIR/run2D.sh $TARGET_DIR/runRobotDataRecorder.sh
fi
echo "二进制文件已复制。"

if [ "$VARIANT" = "full" ]; then
    echo "打包 Qt 图形界面运行库..."
    SRC_DIR=$(cd "$DIR/../.." && pwd)
    bash $DIR/deploy_qt_gui.sh "$QT_GCC_ARM64" "$TARGET_DIR" "$SRC_DIR/Redistributable/linux_aarch64" \
        "$SRC_DIR/SDKDemo/CppSrc/RobotDemoQt" "$SRC_DIR/SDKDemo/CppSrc/RobotDataRecorder" || exit 1

    # After the Qt deployment, which would otherwise scan these x86_64 files.
    echo "打包 Unity 3D 演示程序和 box64..."
    mkdir -p $TARGET_DIR/box64
    cp -f "$BOX64_DIR/box64" "$BOX64_DIR/LICENSE" $TARGET_DIR/box64/
    chmod +x $TARGET_DIR/box64/box64
    rm -rf $TARGET_DIR/SDKDemo/RobotUnityDemo
    mkdir -p $TARGET_DIR/SDKDemo
    cp -a "$SRC_DIR/SDKDemo/UnityBin/RobotLinuxDemo" $TARGET_DIR/SDKDemo/RobotUnityDemo
    chmod +x $TARGET_DIR/SDKDemo/RobotUnityDemo/RobotLinuxDemo.x86_64
fi

# 构建 Debian 包
echo "构建 Debian 包..."
VERSION=$(grep "Version:" $DIR/control | cut -d " " -f 2)
if [ "$VARIANT" = "headless" ]; then
    PACKAGE_NAME="XRoboToolkit-PC-Service-headless_${VERSION}_arm64.deb"
else
    PACKAGE_NAME="XRoboToolkit-PC-Service_${VERSION}_arm64.deb"
fi

cd $DIR
dpkg-deb -b "$PKG"/ ./$PACKAGE_NAME
echo "Debian 包已构建: $PACKAGE_NAME"

# 确保输出目录存在
mkdir -p $DIR/../output

# 复制 Debian 包到输出目录
echo "复制包到输出目录..."
cp ./$PACKAGE_NAME $DIR/../output/
echo "包已复制到输出目录。"

# 清理临时文件
rm ./$PACKAGE_NAME
echo "临时文件已清理。"

echo "ARM64架构的增量包构建已成功完成。"
