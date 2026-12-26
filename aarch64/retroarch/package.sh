#!/bin/sh
# Package the patched RetroArch built by aarch64/build.sh, deterministically.
set -eu

HERE="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="${AARCH64_OUT:-$REPO/out/aarch64-userspace}"
IMAGE="${PSC_SIM_IMAGE:-psc-sim}"

[ -x "$OUT/bin/retroarch" ] || { echo "missing $OUT/bin/retroarch" >&2; exit 1; }
[ -f "$OUT/lib/runtime/libudev.so.1" ] || { echo "missing libudev runtime" >&2; exit 1; }
[ -d "$OUT/share/retroarch/autoconfig/udev" ]
docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "missing image $IMAGE" >&2; exit 1; }

docker run --rm --network none -v "$OUT:/out" -v "$REPO/retroarch/patches:/patches:ro" "$IMAGE" sh -ec '
set -eu
ver=$(/out/bin/retroarch --version 2>&1 | tr "\n" ";" )
{
  echo "RetroArch: $ver"
  echo "source: RetroArch 1.22.2 tar.gz pinned by aarch64/build.sh"
  echo "wayland-protocols: 1.45"
  echo "joypad-autoconfig: v1.22.0"
  echo "patches:"
  for p in /patches/*.patch; do [ -f "$p" ] && echo "  $(basename "$p")"; done
} > /out/RETROARCH-BUILD-INFO.txt
tar --sort=name --format=gnu --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -I "gzip -n" -cf /out/psc-retroarch-aarch64.tar.gz \
    -C /out bin/retroarch lib/runtime/libudev.so.1 \
    share/retroarch/autoconfig/udev RETROARCH-BUILD-INFO.txt
sha256sum /out/psc-retroarch-aarch64.tar.gz > /out/psc-retroarch-aarch64.sha256
'

cat "$OUT/psc-retroarch-aarch64.sha256"
ls -lh "$OUT/psc-retroarch-aarch64.tar.gz"
