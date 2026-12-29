#!/bin/sh
# LPSX's kernel for BOOTIMG1: Sony's stock 4.4.22 kernel plus otg/psc_boot_host.c, which makes
# the rear micro-USB port (USB0) a USB host at boot, so the console boots a LPSX stick from a
# powered OTG adapter there (Sony's usb_watch finds a SONY-labelled sda1/sdb1 on any port).
#
#   sh psc-platform/kernel/build-otg-kernel.sh    (after build-modules.sh: same image + source)
#   CHECK_ONLY=1 ... re-runs only the checks
#
# Same pinned source, toolchain and flags as build-modules.sh, Sony's defconfig unchanged: the
# changes add the built-in host switch and guard MUSB system suspend. The
# kernel answers `uname -v` exactly like the stock one ("#1 SMP PREEMPT Sun Sep 9 15:21:14 UTC
# 2018", KBUILD_BUILD_TIMESTAMP/VERSION), so LPSX keeps loading its stock-kernel modules
# (they need the same ABI: same config, same exports, checked below). /proc/version tells it
# apart (built by lumen@psc-platform, a name kept from before the rename to LPSX: it is part
# of the image, whose md5 is the console-checked build), and so does BOOTIMG1's md5.
#
# Packing: Sony's own FIT image (BOOTIMG2, the stock kernel partition) with only the kernel
# data, its sha256 and the timestamp replaced (otg/fit-replace-kernel.py): same device tree,
# same empty signature node as Sony's and Eris' images, padded to the 8 MiB partition.
#
# Checks, against the stock kernel (PSC_STOCK_BOOTIMG, a BOOTIMG2 dump, or LRECOVERY.EPB):
#   - the config is Sony's defconfig, unchanged
#   - the built-in kernel exports nothing the stock one lacks, and every export of the
#     stock-config build (build-modules.sh) is still there
#   - uname -v as above; psc_boot_host is in the Image
#   - the lz4 data decompresses back to the built Image; FIT hashes match the data; the
#     device tree is byte for byte Sony's
#   - the md5 is PATCH_MD5, the build checked on a console (the image is reproducible)
# Output: out/kernel-otg/{BOOTIMG1-lpsx-otg.img,.md5,check.txt,build-kernel.log}
#
# Writing it to the console is a separate step (lpsx's kernel.sh, with a verified backup of
# BOOTIMG1 first). BOOTIMG2 keeps Sony's kernel for recovery.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
WS="${PSC_WORKSPACE:-$(dirname "$REPO")}"
SRC_DIR="$REPO/out/kernel"
OUT="$REPO/out/kernel-otg"
IMAGE=psc-kernel-build:stretch
JOBS="${JOBS:-4}"
UNAME_V_DATE="Sun Sep 9 15:21:14 UTC 2018"
# The image is reproducible: the FIT timestamp is pinned (that of the build checked on a
# console), so the same source gives the same bytes, and LPSX's kernel.sh pins this md5.
# A change to the kernel changes it: rebuild, check on a console, then update both.
FIT_TIMESTAMP="${FIT_TIMESTAMP:-1796414827}"
PATCH_MD5="${PATCH_MD5:-2eaa53c2a77185e32c860fed2dbe0f77}"
TGZ=$(ls "$SRC_DIR"/cache/linux-sony-psclassic-*.tar.gz 2>/dev/null | head -1)
[ -s "$TGZ" ] && [ -f "$SRC_DIR/Module.symvers" ] && docker image inspect "$IMAGE" >/dev/null 2>&1 \
  || { echo "run build-modules.sh first (source, image, stock-config build)"; exit 2; }
if [ -n "$PSC_STOCK_BOOTIMG" ]; then STOCK="$PSC_STOCK_BOOTIMG"; KIND=img
else STOCK="${PSC_STOCK_EPB:-$(ls "$WS"/usb-backup/*/project_eris/backup/LRECOVERY.EPB 2>/dev/null | tail -1)}"; KIND=epb; fi
[ -f "$STOCK" ] || { echo "no stock kernel: set PSC_STOCK_BOOTIMG or PSC_STOCK_EPB"; exit 2; }
mkdir -p "$OUT"

if [ -z "$CHECK_ONLY" ]; then
echo "== build the kernel (make -j$JOBS, a few minutes)"
docker run --rm --network none -v "$TGZ":/src.tgz:ro -v "$OUT":/out -v "$HERE/otg":/otg:ro \
  -e JOBS="$JOBS" -e UNAME_V_DATE="$UNAME_V_DATE" "$IMAGE" sh -ec '
  mkdir -p /b /o && cd /b && tar xzf /src.tgz --strip-components=1
  D=drivers/misc/mediatek/usb20/mt8167
  cp /otg/psc_boot_host.c $D/
  echo "obj-\$(CONFIG_USB_MTK_HDRC) += psc_boot_host.o" >> $D/Makefile
  patch -p1 < /otg/musb-suspend-guarded.patch
  M="make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- HOSTCFLAGS=-fcommon O=/o KCFLAGS=-fno-PIE KAFLAGS=-fno-PIE"
  export KBUILD_BUILD_TIMESTAMP="$UNAME_V_DATE" KBUILD_BUILD_VERSION=1 KBUILD_BUILD_USER=lumen KBUILD_BUILD_HOST=psc-platform
  $M aiv8167_rockman_emmc_defconfig > /out/build-kernel.log 2>&1
  cp /o/.config /out/config.otg
  $M -j"$JOBS" Image >> /out/build-kernel.log 2>&1 || { tail -60 /out/build-kernel.log; exit 1; }
  cp /o/arch/arm/boot/Image /out/Image.otg
  cp /o/Module.symvers /out/Module.symvers.otg 2>/dev/null || $M -j"$JOBS" modules >> /out/build-kernel.log 2>&1
  [ -f /out/Module.symvers.otg ] || cp /o/Module.symvers /out/Module.symvers.otg
'
fi

echo "== pack and check"
docker run --rm --network none -v "$OUT":/out -v "$SRC_DIR":/stockbuild:ro -v "$HERE/otg":/otg:ro \
  -v "$STOCK":/stock-src:ro -e KIND="$KIND" -e UNAME_V_DATE="$UNAME_V_DATE" \
  -e FIT_TIMESTAMP="$FIT_TIMESTAMP" -e PATCH_MD5="$PATCH_MD5" "$IMAGE" sh -c '
set -e; cd /tmp
if [ "$KIND" = epb ]; then
  python3 -c "import zipfile; open(\"boot.img\",\"wb\").write(zipfile.ZipFile(\"/stock-src\").read(\"boot.img\"))"
else cp /stock-src boot.img; fi
[ "$(md5sum < boot.img | cut -d" " -f1)" = 28ce5f6de4981764411393310311b517 ] || { echo "FAIL not the stock Sony kernel"; exit 1; }
fail=0
# compress like the kernel own cmd_lz4 (scripts/Makefile.lib), which is how the Sony and Eris
# images were made: lz4 legacy frame, then size_append, the uncompressed size as 4 bytes
# little-endian. The bootloader reads that trailer: without it the kernel does not start
# (a first build without it left the console dark, recovered through fastboot).
lz4 -l -9 -f /out/Image.otg /out/kernel.lz4 >/dev/null 2>&1
python3 -c "import os,struct,sys; open(sys.argv[2],chr(97)+chr(98)).write(struct.pack(chr(60)+chr(73), os.path.getsize(sys.argv[1])))" /out/Image.otg /out/kernel.lz4
# the timestamp field of the FIT: pinned, see FIT_TIMESTAMP
python3 /otg/fit-replace-kernel.py boot.img /out/kernel.lz4 /out/BOOTIMG1-lpsx-otg.img "$FIT_TIMESTAMP"
# config: Sony defconfig as is
diff /stockbuild/config.stock /out/config.otg >/dev/null && echo "ok   config is Sony defconfig, unchanged" || { echo "FAIL config differs"; fail=1; }
# exports: same set as the stock-config build, none missing in the stock Image
dumpimage -T flat_dt -p 0 -o k.lz4 boot.img >/dev/null 2>&1 || true
{ lz4 -dcf k.lz4 > stock.Image 2>/dev/null || [ -s stock.Image ]; }
strings -n 2 stock.Image > stock.all
awk "\$3 == \"vmlinux\" {print \$2}" /out/Module.symvers.otg | sort -u > otg.exports
awk "\$3 == \"vmlinux\" {print \$2}" /stockbuild/Module.symvers | sort -u > base.exports
n_miss=$(grep -vxFf stock.all otg.exports | wc -l)
n_lost=$(comm -23 base.exports otg.exports | wc -l)
[ "$n_miss" = 0 ] && [ "$n_lost" = 0 ] && echo "ok   exports: $(wc -l < otg.exports), none missing in stock, none lost" \
  || { echo "FAIL exports: $n_miss missing in stock, $n_lost lost"; fail=1; }
# uname -v and the patch
grep -aq "#1 SMP PREEMPT $UNAME_V_DATE" /out/Image.otg && echo "ok   uname -v: #1 SMP PREEMPT $UNAME_V_DATE" || { echo "FAIL uname -v"; fail=1; }
strings /out/Image.otg | grep -m1 "^Linux version" | sed "s/^/     /"
grep -aq "psc_boot_host: USB0 is a host" /out/Image.otg && echo "ok   psc_boot_host built in" || { echo "FAIL psc_boot_host missing"; fail=1; }
# the packed image: kernel data decompresses to the Image, hashes, device tree
dumpimage -T flat_dt -p 0 -o new.lz4 /out/BOOTIMG1-lpsx-otg.img >/dev/null 2>&1 || true
dumpimage -T flat_dt -p 1 -o new.dtb /out/BOOTIMG1-lpsx-otg.img >/dev/null 2>&1 || true
dumpimage -T flat_dt -p 1 -o stock.dtb boot.img >/dev/null 2>&1 || true
{ lz4 -dcf new.lz4 > new.Image 2>/dev/null || [ -s new.Image ]; }
cmp -s new.Image /out/Image.otg && echo "ok   kernel data decompresses to the built Image" || { echo "FAIL kernel data"; fail=1; }
cmp -s new.dtb stock.dtb && [ -s new.dtb ] && echo "ok   device tree is Sony'"'"'s, byte for byte" || { echo "FAIL device tree"; fail=1; }
[ "$(head -c4 new.lz4 | od -An -tx1 | tr -d " ")" = "$(head -c4 k.lz4 | od -An -tx1 | tr -d " ")" ] \
  && echo "ok   lz4 frame like Sony'"'"'s ($(head -c4 new.lz4 | od -An -tx1 | tr -d " "))" || { echo "FAIL lz4 frame"; fail=1; }
# the size trailer: the stock image has one (its Image size), so must this one
st=$(tail -c4 k.lz4 | od -An -tu4 | tr -d " "); nt=$(tail -c4 new.lz4 | od -An -tu4 | tr -d " ")
[ "$st" = "$(stat -c%s stock.Image)" ] && [ "$nt" = "$(stat -c%s /out/Image.otg)" ] \
  && echo "ok   size trailer like Sony'"'"'s: $nt bytes (stock: $st = its Image)" \
  || { echo "FAIL size trailer: new $nt (Image $(stat -c%s /out/Image.otg)), stock $st (Image $(stat -c%s stock.Image))"; fail=1; }
h=$(dumpimage -l /out/BOOTIMG1-lpsx-otg.img 2>/dev/null | awk "/Image 0/{f=1} f&&/Hash value/{print \$3; exit}")
[ "$h" = "$(sha256sum < new.lz4 | cut -d" " -f1)" ] && echo "ok   FIT kernel hash" || { echo "FAIL FIT kernel hash"; fail=1; }
[ "$(stat -c%s /out/BOOTIMG1-lpsx-otg.img)" = 8388608 ] && echo "ok   8 MiB, the BOOTIMG1 partition size" || { echo "FAIL size"; fail=1; }
dumpimage -l /out/BOOTIMG1-lpsx-otg.img 2>/dev/null | grep -vE "^ *(Created|Architecture|OS):" | sed "s/^/     /"
(cd /out && md5sum BOOTIMG1-lpsx-otg.img > BOOTIMG1-lpsx-otg.img.md5 && cat BOOTIMG1-lpsx-otg.img.md5)
# the build checked on a console, byte for byte (what LPSX writes)
[ "$(cut -d" " -f1 /out/BOOTIMG1-lpsx-otg.img.md5)" = "$PATCH_MD5" ] && echo "ok   md5 is the console-checked build ($PATCH_MD5)" \
  || { echo "FAIL md5 is not the console-checked build $PATCH_MD5 (kernel changed or not reproducible)"; fail=1; }
[ $fail = 0 ] && echo "ALL OK" || { echo "SOME CHECKS FAILED"; exit 1; }
' 2>&1 | tee "$OUT/check.txt"
grep -q "^ALL OK" "$OUT/check.txt"
