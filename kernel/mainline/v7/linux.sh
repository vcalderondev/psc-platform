#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
cd "$root"
out="$root/out/mainline/v7"
mkdir -p "$out" out/mainline/cache
archive="$root/out/mainline/cache/linux-7.4.tar.xz"
if [ ! -f "$archive" ]; then
    curl -fsSL --retry 2 https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz -o "$archive.part"
    mv "$archive.part" "$archive"
fi
archive=${ARCHIVE:-$archive}
echo "59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6  $archive" | shasum -a 256 -c -
docker build -q -t psc-mainline-build:bookworm kernel/mainline
docker run --rm --platform linux/arm64 -v "$root/kernel/mainline:/recipe:ro" -v "$archive:/src.tar.xz:ro" -v "$out:/work" -e JOBS="${JOBS:-6}" psc-mainline-build:bookworm sh -ec '
    tar -C /tmp -xf /src.tar.xz
    cd /tmp/linux-7.4
    export ARCH=arm64 KBUILD_BUILD_TIMESTAMP="2026-12-20 00:00:00 UTC" KBUILD_BUILD_USER=lpsx KBUILD_BUILD_HOST=rockman
    make -s KCONFIG_ALLCONFIG=/recipe/config.fragment allnoconfig
    make -s -j "$JOBS" Image
    test "$(make -s kernelrelease)" = 7.4 || test "$(make -s kernelrelease)" = 7.4.0
    cp arch/arm64/boot/Image System.map .config /work/
    nm -n -S vmlinux > /work/nm.txt
    cp arch/arm64/kernel/head.S arch/arm64/kernel/pi/map_kernel.c /work/
    cd /work
    sha256sum Image System.map .config > linux.sha256
'
