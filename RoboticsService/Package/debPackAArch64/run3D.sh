#!/bin/bash
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:$DIR:$DIR/lib:$DIR/SDK/arm64
export QT_PLUGIN_PATH=$DIR/plugins/:$QT_PLUGIN_PATH
export QT_QML_PATH=$DIR/qml/:$QT_QML_PATH
echo $LD_LIBRARY_PATH
echo $QT_PLUGIN_PATH
echo $QT_QML_PATH
cd $DIR
./RoboticsServiceProcess &

# The Unity 3D demo is an x86_64 build; the bundled box64 runs it on arm64.
# box64 loads native arm64 system libraries itself, so it must not see the
# service's library path. x86_64 libgcc_s/libstdc++ come from the
# libgcc-s1-amd64-cross and libstdc++6-amd64-cross packages.
UNITY_DIR=$DIR/SDKDemo/RobotUnityDemo
cd $UNITY_DIR
exec env -u LD_LIBRARY_PATH -u QT_PLUGIN_PATH -u QT_QML_PATH \
    BOX64_LD_LIBRARY_PATH=/usr/x86_64-linux-gnu/lib:$UNITY_DIR:$UNITY_DIR/RobotLinuxDemo_Data/Plugins \
    BOX64_LOG=0 \
    $DIR/box64/box64 ./RobotLinuxDemo.x86_64
