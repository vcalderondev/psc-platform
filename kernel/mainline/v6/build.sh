#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
cd "$root"
mkdir -p out/mainline/v6
docker run --rm -v "$root/kernel:/kernel:ro" -v "$root/out/mainline/recovery/BOOTIMG1.img:/stock:ro" -v "$root/out/mainline/artifacts/Image:/Image:ro" -v "$root/out/mainline/v6:/work" -w /work psc-mainline-fit:bookworm sh -ec '
    echo "cdd95ade4c1f829d6972df1e7912799195d897c3d8972c858957606d12893bf9  /stock" | sha256sum -c -
    dumpimage -T flat_dt -p 0 -o /tmp/raw /stock >/dev/null
    head -c -4 /tmp/raw > /tmp/raw.lz4
    lz4 -dqf /tmp/raw.lz4 original
    python3 /kernel/mainline/v6/prepare.py
    aarch64-linux-gnu-as /kernel/mainline/v6/entry.S -o entry.o
    aarch64-linux-gnu-ld -Ttext=0 entry.o -o entry.elf
    aarch64-linux-gnu-objcopy -O binary entry.elf entry.bin
    arm-linux-gnueabihf-as /kernel/mainline/v6/probe.S -o probe.o
    arm-linux-gnueabihf-ld -Ttext=0x40aca000 --defsym original_target=0x40019a40 probe.o -o probe.elf
    arm-linux-gnueabihf-nm probe.elf > symbols
    arm-linux-gnueabihf-objcopy -O binary probe.elf probe.bin
    python3 /kernel/mainline/v6/prepare.py pack
    lz4 -fq -l -9 stage stage.lz4
    python3 -c "import struct,os;open(\"stage.lz4\",\"ab\").write(struct.pack(\"<I\",os.stat(\"stage\").st_size))"
    python3 /kernel/otg/fit-replace-kernel.py /stock stage.lz4 probe.itb 0
    dumpimage -T flat_dt -p 0 -o /tmp/check probe.itb >/dev/null
    cmp /tmp/check stage.lz4
    head -c -4 /tmp/check > /tmp/check.lz4
    lz4 -dq /tmp/check.lz4 /tmp/out
    cmp stage /tmp/out
    sha256sum probe.itb
    md5sum probe.itb
'
