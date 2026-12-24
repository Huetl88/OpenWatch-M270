#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
BUILD="${BUILD_DIR:-$REPO/../openwatch-openwrt-build}"
JOBS="${JOBS:-$(nproc)}"

if [ "$(id -u)" -eq 0 ]; then
    echo "Please run this script as a normal user."
    exit 1
fi

if [ -e "$BUILD" ]; then
    echo "Build directory already exists: $BUILD"
    exit 1
fi

echo "=== OpenWatch-M270 v0.15 ==="

git clone --no-checkout https://github.com/openwrt/openwrt.git "$BUILD"

cd "$BUILD"
git checkout --detach "$(cat "$REPO/openwrt/upstream.commit")"

cp "$REPO/openwrt/feeds.conf" feeds.conf
./scripts/feeds update -a
./scripts/feeds install -a

cp -a "$REPO/openwrt/patches/6.12/"*.patch target/linux/x86/patches-6.12/
cp -a "$REPO/openwrt/package/wg-m270" package/kernel/

mkdir -p files
cp -a "$REPO/openwrt/files/." files/

cp "$REPO/openwrt/config.seed" .config

make defconfig
make -j"$JOBS" V=s

IMAGE="bin/targets/x86/64/openwrt-x86-64-generic-ext4-combined-efi.img.gz"

test -s "$IMAGE"

echo "=== Build completed successfully ==="
echo "Image: $(pwd)/$IMAGE"
sha256sum "$IMAGE"
