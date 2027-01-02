#!/bin/sh
# Run the ten-core ARM64 libretro state/replay matrix in the psc-sim container.
set -eu

HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../.." && pwd)
OUT=${AARCH64_OUT:-$REPO/out/aarch64-userspace}
RELEASE=${AARCH64_RELEASE_DIR:-$OUT/release}
CORES=${AARCH64_LIBRETRO_DIR:-$RELEASE/lib/libretro}
ASSETS=${AARCH64_PPSSPP_ASSETS:-$RELEASE/share/retroarch/ppsspp-assets.tar.gz}
FIXTURES=${AARCH64_FIXTURE_DIR:-$HERE/out/fixtures}
RESULTS=${AARCH64_RESULT_DIR:-$HERE/out/results}
IMAGE=${PSC_SIM_IMAGE:-psc-sim}

for core in fceumm snes9x genesis_plus_gx gambatte gpsp mednafen_pce_fast fbneo pcsx_rearmed mupen64plus_next ppsspp; do
    [ -f "$CORES/${core}_libretro.so" ] || {
        echo "missing AArch64 core $CORES/${core}_libretro.so" >&2
        exit 1
    }
done
[ -f "$ASSETS" ] || { echo "missing PPSSPP assets $ASSETS" >&2; exit 1; }
[ -d "$FIXTURES" ] || {
    echo "missing fixtures $FIXTURES; run $HERE/prepare-fixtures.sh" >&2
    exit 1
}
docker image inspect "$IMAGE" >/dev/null 2>&1 || {
    echo "missing Docker image $IMAGE" >&2
    exit 1
}

python3 "$HERE/generate-fixtures.py" verify "$FIXTURES" >/dev/null
mkdir -p "$RESULTS"

docker run --rm --network none --shm-size=256m \
    -v "$HERE:/work:ro" \
    -v "$CORES:/cores:ro" \
    -v "$ASSETS:/ppsspp-assets.tgz:ro" \
    -v "$FIXTURES:/fixtures:ro" \
    -v "$RESULTS:/out" "$IMAGE" sh -ec '
set -eu

gcc -O2 -Wall -Wextra -Werror -o /tmp/harness /work/harness.c -lEGL -lGLESv2 -ldl
mkdir -p /tmp/system /tmp/save /tmp/assets
tar xzf /ppsspp-assets.tgz -C /tmp/system
[ -f /tmp/system/PPSSPP/lang/en_US.ini ]
sha256sum /cores/*_libretro.so /ppsspp-assets.tgz > /out/artifacts.sha256

export EGL_PLATFORM=surfaceless
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe

run_core() {
    name=$1
    use_gl=$2
    shift 2
    log=/out/$name.txt
    started=$(date +%s)
    set +e
    if [ "$use_gl" = 1 ]; then
        timeout 120 env HARNESS_GL=1 /tmp/harness "$@" >"$log" 2>&1
    else
        timeout 120 env -u HARNESS_GL /tmp/harness "$@" >"$log" 2>&1
    fi
    status=$?
    set -e
    elapsed=$(($(date +%s) - started))
    echo "exit=$status" >>"$log"
    echo "elapsed_s=$elapsed" >>"$log"
    echo "$name: harness exit $status (${elapsed}s)"
}

run_core fceumm 0 /cores/fceumm_libretro.so /fixtures/tiny.nes
run_core snes9x 0 /cores/snes9x_libretro.so /fixtures/tiny.sfc
export HARNESS_REQUIRE_AUDIO=1
run_core genesis_plus_gx 0 /cores/genesis_plus_gx_libretro.so /fixtures/tiny.md
export HARNESS_REQUIRE_SIGNAL=1
run_core genesis_plus_gx_tone 0 /cores/genesis_plus_gx_libretro.so /fixtures/genesis-tone.md genesis_plus_gx_audio_filter=low-pass
unset HARNESS_REQUIRE_AUDIO HARNESS_REQUIRE_SIGNAL
run_core gambatte 0 /cores/gambatte_libretro.so /fixtures/tiny.gb
run_core gpsp 0 /cores/gpsp_libretro.so /fixtures/greenswap.gba
run_core mednafen_pce_fast 0 /cores/mednafen_pce_fast_libretro.so /fixtures/tiny.pce
run_core fbneo 0 /cores/fbneo_libretro.so /fixtures/gridlee.zip
run_core pcsx_rearmed 0 /cores/pcsx_rearmed_libretro.so /fixtures/psx-gpu-fill.exe
run_core mupen64plus_next 1 /cores/mupen64plus_next_libretro.so /fixtures/smoke2.n64
run_core ppsspp 1 /cores/ppsspp_libretro.so /fixtures/EBOOT.PBP
'

python3 "$HERE/check-results.py" "$RESULTS"
