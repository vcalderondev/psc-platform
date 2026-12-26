#!/bin/sh
# Run the patched AArch64 RetroArch headlessly and execute frames in FCEUmm.
set -eu

HERE="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="${AARCH64_OUT:-$REPO/out/aarch64-userspace}"
IMAGE="${PSC_SIM_IMAGE:-psc-sim}"
RUNTIME=${ROCKMAN_RUNTIME_TGZ:?set ROCKMAN_RUNTIME_TGZ to v25/dashboard22.tgz}

[ -x "$OUT/bin/retroarch" ]
[ -f "$OUT/lib/libretro/fceumm_libretro.so" ]
[ -f "$OUT/lib/runtime/libudev.so.1" ]
[ -f "$RUNTIME" ]

docker run --rm --network none \
    -v "$OUT:/stage:ro" -v "$RUNTIME:/runtime.tgz:ro" "$IMAGE" sh -ec '
set -eu
mkdir -p /tmp/runtime /tmp/smoke
tar xzf /runtime.tgz -C /tmp/runtime
export LD_LIBRARY_PATH=/stage/lib/runtime:/tmp/runtime/lib
/stage/bin/retroarch --version | grep -q "1.22.2"
python3 - <<"PY"
p=bytearray(b"NES\x1a"+bytes([1,0,0,0])+bytes(8192))
p[0x10:0x10+8192]=b"\xea"*8192
p[16+8186:16+8188]=(0x8000).to_bytes(2,"little")
p[16+8188:16+8190]=(0x8000).to_bytes(2,"little")
p[16+8190:16+8192]=(0x8000).to_bytes(2,"little")
open("/tmp/smoke/tiny.nes","wb").write(p)
PY
cat > /tmp/smoke/headless.cfg <<"CFG"
video_driver = "null"
audio_driver = "null"
input_driver = "null"
menu_driver = "null"
CFG
HOME=/tmp/smoke XDG_CONFIG_HOME=/tmp/smoke/cfg XDG_DATA_HOME=/tmp/smoke/data \
  XDG_CACHE_HOME=/tmp/smoke/cache /stage/bin/retroarch \
  -L /stage/lib/libretro/fceumm_libretro.so --verbose \
  --config /tmp/smoke/headless.cfg --max-frames=5 /tmp/smoke/tiny.nes \
  > /tmp/smoke/retroarch.log 2>&1
grep -q "Loading dynamic libretro core" /tmp/smoke/retroarch.log
grep -q "Geometry: 256x224" /tmp/smoke/retroarch.log
! grep -q "Fatal error" /tmp/smoke/retroarch.log
echo "retroarch-aarch64 smoke: 1.22.2 loaded FCEUmm and ran 5 frames"
'
