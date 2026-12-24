#!/bin/sh
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
output="$root/out/mainline"
stock=${1:?Usage: sh kernel/mainline/build-handoff-fit.sh STOCK_BOOTIMG2}
stock=$(realpath "$stock")
mkdir -p "$output/handoff"
(cd "$output/artifacts" && shasum -a 256 -c SHA256SUMS)
builder=psc-mainline-fit:bookworm

docker build -q -f "$here/Dockerfile.fit" -t "$builder" "$here"
docker run --rm \
    --mount "type=bind,src=$root/kernel,dst=/kernel,readonly" \
    --mount "type=bind,src=$output/artifacts,dst=/artifacts,readonly" \
    --mount "type=bind,src=$output/handoff,dst=/handoff" \
    --mount "type=bind,src=$stock,dst=/stock.img,readonly" \
    "$builder" sh -ec '
        cd /tmp
        cp /artifacts/Image /artifacts/diagnostic.cpio .
        cp /artifacts/mt8167-sony-rockman.dtb rockman-with-initrd.dtb
        initrd_size=$(wc -c < diagnostic.cpio)
        fdtput -t x rockman-with-initrd.dtb /chosen linux,initrd-start 0 42400000
        fdtput -t x rockman-with-initrd.dtb /chosen linux,initrd-end 0 "$(printf "%x" "$((0x42400000 + initrd_size))")"
        aarch64-linux-gnu-as /kernel/mainline/rockman-entry64.S -o entry64.o
        aarch64-linux-gnu-ld -Ttext=0 -e _start entry64.o -o entry64.elf
        aarch64-linux-gnu-objcopy -O binary entry64.elf entry64.bin
        arm-linux-gnueabihf-as /kernel/mainline/rockman-handoff.S -o stage.o
        arm-linux-gnueabihf-ld -Ttext=0x40008000 -e _start stage.o -o stage.elf
        arm-linux-gnueabihf-objcopy -O binary stage.elf stage.bin
        test "$(wc -c < stage.bin)" -lt "$((0x41000000 - 0x40008000))"
        python3 -c "import struct; h=open(\"Image\", \"rb\").read(64); offset,size=struct.unpack_from(\"<QQ\",h,8); assert h[56:60]==b\"ARM\\x64\" and offset==0 and 0<size<=0x1000000"
        test "$(wc -c < Image)" -le "$((0x1000000))"
        test "$(wc -c < rockman-with-initrd.dtb)" -le "$((0x200000))"
        test "$initrd_size" -le "$((0x43000000 - 0x42400000))"
        lz4 -l -9 -q stage.bin stage.lz4
        python3 -c "import os,struct; open(\"stage.lz4\", \"ab\").write(struct.pack(\"<I\", os.path.getsize(\"stage.bin\")))"
        python3 /kernel/otg/fit-replace-kernel.py /stock.img stage.lz4 /tmp/rockman-handoff-candidate.itb 0
        install -m 644 stage.elf stage.bin entry64.elf entry64.bin rockman-with-initrd.dtb rockman-handoff-candidate.itb /handoff/
    '
