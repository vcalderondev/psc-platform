#!/bin/sh
# psc-otg.ko: the rear micro-USB port (USB0) as a USB host on the STOCK Sony kernel, loaded
# from RAM like the other modules (otg/psc-otg.c says how).
#
#   sh psc-platform/kernel/build-otg-module.sh    (after build-modules.sh: same image + source)
#   CHECK_ONLY=1 ... re-runs only the checks
#
# Same pinned source, toolchain and flags as build-modules.sh; Sony's defconfig unchanged
# (the module is built with M= against it, nothing in the built-in kernel changes).
# Checks, against the stock kernel (PSC_STOCK_BOOTIMG, a BOOTIMG2 dump, or LRECOVERY.EPB):
#   - vermagic "4.4.22 SMP preempt ARMv7 p2v8", no GOT references
#   - every undefined symbol is exported by the stock kernel
#   - the functions found at run time with kallsyms_lookup_name are named in the stock Image
# Output: out/kernel-otg/{psc-otg.ko,SHA256SUMS,check-module.txt,build.log}
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
WS="${PSC_WORKSPACE:-$(dirname "$REPO")}"
SRC_DIR="$REPO/out/kernel"
OUT="$REPO/out/kernel-otg"
IMAGE=psc-kernel-build:stretch
TGZ=$(ls "$SRC_DIR"/cache/linux-sony-psclassic-*.tar.gz 2>/dev/null | head -1)
[ -s "$TGZ" ] && docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "run build-modules.sh first (source + image)"; exit 2; }
mkdir -p "$OUT"

if [ -z "$CHECK_ONLY" ]; then
echo "== build psc-otg.ko"
docker run --rm --network none -v "$TGZ":/src.tgz:ro -v "$OUT":/out -v "$HERE/otg":/otg:ro "$IMAGE" sh -ec '
  mkdir -p /b /o /m && cd /b && tar xzf /src.tgz --strip-components=1
  cp /otg/Kbuild /otg/psc-otg.c /m/
  M="make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- HOSTCFLAGS=-fcommon O=/o KCFLAGS=-fno-PIE KAFLAGS=-fno-PIE"
  $M aiv8167_rockman_emmc_defconfig > /out/build.log 2>&1
  $M modules_prepare >> /out/build.log 2>&1
  # no Module.symvers of the whole kernel here: modpost only warns about undefined symbols,
  # the check below holds each one against the stock kernel instead
  $M M=/m modules >> /out/build.log 2>&1 || { tail -60 /out/build.log; exit 1; }
  cp /m/psc-otg.ko /out/
  arm-linux-gnueabihf-strip --strip-debug /out/psc-otg.ko
  arm-linux-gnueabihf-nm -u /out/psc-otg.ko | awk "{print \$2}" | sort -u > /out/psc-otg.undef
'
fi

echo "== check against the console's stock kernel"
if [ -n "$PSC_STOCK_BOOTIMG" ]; then STOCK="$PSC_STOCK_BOOTIMG"; KIND=img
else STOCK="${PSC_STOCK_EPB:-$(ls "$WS"/usb-backup/*/project_eris/backup/LRECOVERY.EPB 2>/dev/null | tail -1)}"; KIND=epb; fi
[ -f "$STOCK" ] || { echo "no stock kernel: set PSC_STOCK_BOOTIMG or PSC_STOCK_EPB"; exit 2; }
docker run --rm --network none -v "$OUT":/out -v "$STOCK":/stock-src:ro -e KIND="$KIND" "$IMAGE" sh -c '
set -e; cd /tmp
if [ "$KIND" = epb ]; then
  python3 -c "import zipfile; open(\"boot.img\",\"wb\").write(zipfile.ZipFile(\"/stock-src\").read(\"boot.img\"))"
else cp /stock-src boot.img; fi
[ "$(md5sum < boot.img | cut -d" " -f1)" = 28ce5f6de4981764411393310311b517 ] || { echo "FAIL not the stock Sony kernel"; exit 1; }
dumpimage -T flat_dt -p 0 -o k.lz4 boot.img >/dev/null 2>&1 || true
{ lz4 -dcf k.lz4 > stock.Image 2>/dev/null || [ -s stock.Image ]; }
strings -n 2 stock.Image > stock.all
fail=0; k=/out/psc-otg.ko
vm=$(modinfo -F vermagic $k | sed "s/ *$//")
[ "$vm" = "4.4.22 SMP preempt ARMv7 p2v8" ] && echo "ok   vermagic $vm" || { echo "FAIL vermagic \"$vm\""; fail=1; }
arm-linux-gnueabihf-nm -u $k | grep -q _GLOBAL_OFFSET_TABLE_ && { echo "FAIL GOT references"; fail=1; } || echo "ok   no GOT references"
for s in $(cat /out/psc-otg.undef); do
  grep -qx "$s" stock.all || { echo "FAIL needs $s: the stock kernel does not export it"; fail=1; }
done
echo "ok   $(wc -l < /out/psc-otg.undef) undefined symbols checked"
# kallsyms keeps names compressed, so this only shows the names exist somewhere in the image
# (the driver prints most of them); the module refuses to load when a lookup fails
for f in musb_start musb_generic_disable ep_config_from_table_for_host; do
  grep -q "$f" stock.all && echo "ok   $f named in the stock Image" || echo "note $f not found as a plain string (kallsyms is compressed)"
done
(cd /out && sha256sum psc-otg.ko > SHA256SUMS)
[ $fail = 0 ] && echo "ALL OK" || { echo "SOME CHECKS FAILED"; exit 1; }
' 2>&1 | tee "$OUT/check-module.txt"
grep -q "^ALL OK" "$OUT/check-module.txt"
ls -la "$OUT/psc-otg.ko"
