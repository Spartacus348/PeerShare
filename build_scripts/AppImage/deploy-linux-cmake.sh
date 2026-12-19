#!/bin/bash
# ==============================================================================
# RetroShare Linux AppImage Deployment Packaging Script (CMake / Qt6)
# ==============================================================================
# Packages a CMake Release build (Build-cmake/) into a portable x86_64 AppImage
# using linuxdeploy + linuxdeploy-plugin-qt.
#
# Usage:
#   ./build_scripts/AppImage/deploy-linux-cmake.sh
#   BUILD_DIR=MyBuildDir ./build_scripts/AppImage/deploy-linux-cmake.sh
#
# SPDX-License-Identifier: AGPL-3.0-or-later
# ==============================================================================
set -euo pipefail

cd "$(dirname "$0")/../.."

BUILD_DIR="${BUILD_DIR:-Build-cmake}"
ARCH="${ARCH:-$(uname -m)}"

if [ ! -d "$BUILD_DIR" ]; then
    echo "ERROR: Build directory '$BUILD_DIR' not found. Please compile the project first!"
    exit 1
fi

echo "================================================================================"
echo "          RETROSHARE LINUX APPIMAGE DEPLOYMENT GENERATOR"
echo "================================================================================"

DATE_STR=$(date -u +%Y%m%d)
GIT_DESC=$(git describe --tags --always --dirty 2>/dev/null || echo "0.6.7-unknown")
CLEAN_DESC=${GIT_DESC#v}

VERSION="$CLEAN_DESC"
GIT_SUFFIX=""
if [[ "$CLEAN_DESC" == *-* ]]; then
    VERSION=$(echo "$CLEAN_DESC" | cut -d'-' -f1)
    COMMIT_INFO=$(echo "$CLEAN_DESC" | cut -d'-' -f2-)
    GIT_SUFFIX="-${DATE_STR}-${COMMIT_INFO}"
else
    GIT_SUFFIX="-${DATE_STR}"
fi

QMAKE_BIN="${QMAKE:-}"
if [ -z "$QMAKE_BIN" ]; then
    for candidate in qmake6 /usr/lib/qt6/bin/qmake qmake; do
        if command -v "$candidate" &> /dev/null; then
            QMAKE_BIN="$(command -v "$candidate")"
            break
        elif [ -x "$candidate" ]; then
            QMAKE_BIN="$candidate"
            break
        fi
    done
fi

if [ -z "$QMAKE_BIN" ]; then
    echo "ERROR: Could not locate qmake6 / qmake. Install qt6-base-dev-tools."
    exit 1
fi

QT_VERSION=$("$QMAKE_BIN" -query QT_VERSION 2>/dev/null || echo "UnknownQt")
OUTPUT_NAME="RetroShare-${VERSION}-Linux-${ARCH}${GIT_SUFFIX}-Qt-${QT_VERSION}.AppImage"
APPDIR="${BUILD_DIR}/AppDir"
TOOLS_DIR="${BUILD_DIR}/appimage-tools"

echo "  QMake binary:        ${QMAKE_BIN} (Qt ${QT_VERSION})"
echo "  Target AppImage:     ${BUILD_DIR}/${OUTPUT_NAME}"

echo ">>> Staging installation into ${APPDIR}..."
rm -rf "$APPDIR"
DESTDIR="$(pwd)/${APPDIR}" cmake --install "$BUILD_DIR"

# Include WebUI static assets if present
if [ -d "retroshare-webui/src" ]; then
    mkdir -p "${APPDIR}/usr/share/retroshare/webui"
    cp -r retroshare-webui/src/* "${APPDIR}/usr/share/retroshare/webui/"
fi

# Strip compiled binaries for smaller AppImage size
if command -v strip &> /dev/null; then
    for bin in "${APPDIR}"/usr/bin/retroshare-*; do
        if [ -f "$bin" ]; then
            echo "  Stripping: $(basename "$bin")"
            strip --strip-unneeded "$bin" || true
        fi
    done
fi

DESKTOP_FILE="${APPDIR}/usr/share/applications/retroshare.desktop"
ICON_FILE="${APPDIR}/usr/share/icons/hicolor/128x128/apps/retroshare.png"

if [ ! -f "$DESKTOP_FILE" ]; then
    echo "ERROR: Desktop file not found at ${DESKTOP_FILE}."
    echo "       Ensure CMake was configured with -DRS_SERVICE_DESKTOP=ON and -DCMAKE_INSTALL_PREFIX=/usr."
    exit 1
fi

if [ ! -f "$ICON_FILE" ]; then
    echo "ERROR: Icon file not found at ${ICON_FILE}."
    exit 1
fi

echo ">>> Fetching linuxdeploy and linuxdeploy-plugin-qt..."
mkdir -p "$TOOLS_DIR"
LINUXDEPLOY="${TOOLS_DIR}/linuxdeploy-${ARCH}.AppImage"
LINUXDEPLOY_QT="${TOOLS_DIR}/linuxdeploy-plugin-qt-${ARCH}.AppImage"

if [ ! -x "$LINUXDEPLOY" ]; then
    curl -fSL -o "$LINUXDEPLOY" \
        "https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-${ARCH}.AppImage"
    chmod +x "$LINUXDEPLOY"
fi

if [ ! -x "$LINUXDEPLOY_QT" ]; then
    curl -fSL -o "$LINUXDEPLOY_QT" \
        "https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-${ARCH}.AppImage"
    chmod +x "$LINUXDEPLOY_QT"
fi

echo ">>> Building AppImage..."
export QMAKE="$QMAKE_BIN"
export EXTRA_QT_PLUGINS="svg"
export APPIMAGE_EXTRACT_AND_RUN=1
export NO_STRIP=1
export OUTPUT="$(pwd)/${BUILD_DIR}/${OUTPUT_NAME}"

EXTRA_EXECS=()
for extra in retroshare-service retroshare-friendserver; do
    if [ -x "${APPDIR}/usr/bin/${extra}" ]; then
        EXTRA_EXECS+=(-e "${APPDIR}/usr/bin/${extra}")
    fi
done

PATH="$(pwd)/${TOOLS_DIR}:${PATH}" "$LINUXDEPLOY" \
    --appdir "$APPDIR" \
    -d "$DESKTOP_FILE" \
    -i "$ICON_FILE" \
    "${EXTRA_EXECS[@]}" \
    --plugin qt \
    --output appimage

if [ ! -f "${BUILD_DIR}/${OUTPUT_NAME}" ]; then
    echo "ERROR: Expected AppImage was not created at ${BUILD_DIR}/${OUTPUT_NAME}"
    exit 1
fi

echo "================================================================================"
echo "SUCCESS: Standalone AppImage created at: ${BUILD_DIR}/${OUTPUT_NAME}"
echo "================================================================================"
