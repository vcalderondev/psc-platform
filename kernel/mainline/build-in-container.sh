#!/bin/sh
set -eu

version=$1
tar -C /tmp -xf "/cache/linux-$version.tar.xz"
cd "/tmp/linux-$version"
python3 /recipe/instrument-boot.py
export ARCH=arm64
make -s KCONFIG_ALLCONFIG=/recipe/config.fragment allnoconfig
while IFS= read -r option; do
    grep -qxF "$option" .config || {
        printf 'Kernel configuration did not retain %s\n' "$option" >&2
        exit 1
    }
done < /recipe/config.fragment

board=mt8167-sony-rockman
cp "/recipe/$board.dts" arch/arm64/boot/dts/mediatek/
make -s -j "$JOBS" Image "mediatek/$board.dtb"
test "$(make -s kernelrelease)" = "$version"
mkdir -p /tmp/initramfs/bin /tmp/initramfs/dev /tmp/initramfs/proc /tmp/initramfs/sys
install -m 755 /bin/busybox /tmp/initramfs/bin/busybox
install -m 755 /recipe/init /tmp/initramfs/init
mknod /tmp/initramfs/dev/console c 5 1
(cd /tmp/initramfs && find . | LC_ALL=C sort | cpio -o -H newc --quiet) > /tmp/diagnostic.cpio
install -m 644 arch/arm64/boot/Image "arch/arm64/boot/dts/mediatek/$board.dtb" \
    .config /tmp/diagnostic.cpio /artifacts/
