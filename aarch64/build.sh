#!/bin/sh
# Build native Linux AArch64 userspace for the Rockman Linux 7.4 prototype.
set -eu

HERE="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
WS="${PSC_WORKSPACE:-$(cd "$REPO/../../.." && pwd)}"
OUT="${AARCH64_OUT:-$REPO/out/aarch64-userspace}"
CACHE="$OUT/sources"
IMAGE="${PSC_SIM_IMAGE:-psc-sim}"
GBA_AARCH64_PGO="${GBA_AARCH64_PGO:-0}"
case "$GBA_AARCH64_PGO" in
    0|1) ;;
    *) echo "GBA_AARCH64_PGO must be 0 or 1" >&2; exit 2 ;;
esac

[ -d "$WS/repos/core/lpsx" ] || {
    echo "set PSC_WORKSPACE to the lpsx-workspace checkout" >&2
    exit 2
}
docker image inspect "$IMAGE" >/dev/null 2>&1 || {
    echo "missing ARM64 compiler image: $IMAGE" >&2
    exit 2
}
mkdir -p "$OUT/bin" "$OUT/lib/lpsx/engines" "$OUT/lib/libretro" "$OUT/lib/runtime" "$CACHE"

fetch() { # URL FILE
    [ -s "$2" ] || curl -LfsS --retry 2 --max-time 180 -o "$2.part" "$1"
    [ ! -s "$2.part" ] || mv -f "$2.part" "$2"
    [ -s "$2" ]
}

fetch_core() { # NAME REPO COMMIT
    fetch "https://github.com/$2/archive/$3.tar.gz" "$CACHE/$1.tar.gz"
}

fetch_core fceumm libretro/libretro-fceumm fb919fb6fa881aaa6279b765d480220579e5c606
fetch_core snes9x libretro/snes9x 204ea1c0b851f960cbf223075eb1c25641cb483c
fetch_core genesis_plus_gx libretro/Genesis-Plus-GX 51348f65738b0c75f4b8b4488fbc67645e3769af
fetch_core gambatte libretro/gambatte-libretro 138bcbbf311300a271896bf93a76370c72cab339
fetch_core gpsp libretro/gpsp 5819380c2ffb0900219d700a382ee68c464ebb99
fetch_core mednafen_pce_fast libretro/beetle-pce-fast-libretro 2e08e70fdb558ad865b738d48ffab5b03c4716e7
fetch_core pcsx_rearmed libretro/pcsx_rearmed 830e0d7cc37e0437efca0298a1de2664ce007586
fetch_core mupen64plus_next libretro/mupen64plus-libretro-nx 8623e490a8773fcb6c10f424cebbdb0ac44e88ea
fetch_core fbneo libretro/FBNeo 85c89235d5358aa3282d78d837e7682f77dee82f

PPSSPP_SRC="$CACHE/ppsspp-src"
if [ ! -d "$PPSSPP_SRC/.git" ]; then
    git clone -q --depth 1 --branch v1.20.4 https://github.com/hrydgard/ppsspp.git "$PPSSPP_SRC"
fi
[ "$(git -C "$PPSSPP_SRC" rev-parse HEAD)" = fa50bb1976065c4f8b1b47af227d367fe9771555 ]
git -C "$PPSSPP_SRC" submodule update -q --init --recursive --depth 1 --recommend-shallow -- \
    ffmpeg libretro/libretro-common ext/armips ext/glslang ext/SPIRV-Cross \
    ext/rapidjson ext/miniupnp ext/zstd ext/cpu_features ext/rcheevos ext/naett \
    ext/libchdr ext/lua ext/freetype ext/nanosvg ext/aemu_postoffice ext/OpenXR-SDK

RA_CACHE="$REPO/out/retroarch/cache"
for pair in \
    "retroarch-1.22.2.tar.gz|https://github.com/libretro/RetroArch/archive/refs/tags/v1.22.2.tar.gz" \
    "wayland-protocols-1.45.tar.xz|https://gitlab.freedesktop.org/wayland/wayland-protocols/-/releases/1.45/downloads/wayland-protocols-1.45.tar.xz" \
    "joypad-autoconfig-v1.22.0.tar.gz|https://github.com/libretro/retroarch-joypad-autoconfig/archive/refs/tags/v1.22.0.tar.gz"; do
    file=${pair%%|*}; url=${pair#*|}
    if [ ! -s "$CACHE/$file" ] && [ -s "$RA_CACHE/$file" ]; then cp "$RA_CACHE/$file" "$CACHE/$file"; fi
    fetch "$url" "$CACHE/$file"
done

stage_engine_archive() { # NAME COMMIT
    name=$1
    commit=$2
    archive="$CACHE/lpsx-$name-$commit.tar"
    if [ ! -s "$archive" ]; then
        git -C "$WS/repos/emulation/lpsx-$name" archive --format=tar "$commit" > "$archive.part"
        mv -f "$archive.part" "$archive"
    fi
}

# These profiles are tied to their exact GCC output basenames and commits.
stage_engine_archive nes d13c2b65130358c9a0a7c02d99cbdb75646f0cc1
stage_engine_archive snes 92a1c12c038ab89093a88056e834328b9004e69b
stage_engine_archive gba 8558cc6e21a130a685a520052fddcb9872af6060
stage_engine_archive n64 53b88bac27493289c62e2c48c1a26d3141c3458d

stage_psx_archive() { # COMMIT
    commit=$1
    archive="$CACHE/lpsx-psx-$commit.tar"
    if [ ! -s "$archive" ]; then
        work=$(mktemp -d "$CACHE/lpsx-psx.XXXXXX")
        git -C "$WS/repos/emulation/lpsx-psx" archive --format=tar "$commit" | tar -x -C "$work"
        runtime_commit=$(git -C "$WS/repos/emulation/lpsx-psx" show "$commit:runtime.lock")
        runtime="$work/build/runtime-$(printf '%.12s' "$runtime_commit")"
        mkdir -p "$runtime" "$work/build/game/build/cache/src"
        git -C "$WS/repos/tooling/psx-recompiler" archive "$runtime_commit" runtime |
            tar -x -C "$runtime" --strip-components=1
        touch "$runtime/.exported"
        cp "$work"/generic/* "$work"/shared/* "$work/build/game/build/cache/src/"
        touch "$work/build/game/build/cache/src/.stamp"
        (cd "$work" && tar --no-xattrs -cf - .) > "$archive.part"
        mv -f "$archive.part" "$archive"
        rm -rf "$work"
    fi
}
stage_psx_archive 888b162ca98173f5f5a2e1bf8c12b566d5e709e3

docker run --rm --network none -i \
    -e GBA_AARCH64_PGO="$GBA_AARCH64_PGO" \
    -v "$WS:/work:ro" -v "$HERE:/recipe:ro" -v "$REPO/retroarch/patches:/patches:ro" -v "$OUT:/out" \
    "$IMAGE" sh -s <<'INSIDE'
set -eu
mkdir -p /tmp/build

# Dashboard
cd /work/repos/core/lpsx
gcc -O2 -std=gnu11 -w -Ithird_party/include -Ithird_party -Isrc $(pkg-config --cflags sdl2) -D_REENTRANT \
    src/main.c src/i18n.c src/settings.c src/panel.c src/profiles.c src/launch.c src/attract.c \
    src/music.c src/status.c src/stats.c src/welcome.c src/collections.c src/gamemenu.c src/details.c \
    src/theme.c src/render.c src/playdialog.c src/crt.c src/filepicker.c src/transfer.c src/audit.c \
    src/net.c src/conn.c src/kern.c src/image.c src/ui.c src/update.c src/padwait.c src/module.c src/mod_net.c \
    -o /out/bin/lpsx -lSDL2 -lSDL2_image -lSDL2_ttf -lGLESv2 -lz -lm -lpthread

# Native runner and engines, copied outside their checkouts before building.
copy_tree() { mkdir -p "$2"; tar -C "$1" --exclude=.git --exclude=out -cf - . | tar -C "$2" -xf -; }
copy_tree /work/repos/core/lpsx-play /tmp/build/lpsx-play
(cd /tmp/build/lpsx-play && make -B out/lpsx-play) >/tmp/lpsx-play.log 2>&1
cp /tmp/build/lpsx-play/out/lpsx-play /out/bin/lpsx-play

mkdir -p /tmp/build/lpsx-nes /tmp/build/lpsx-snes /tmp/build/lpsx-gba /tmp/build/lpsx-n64
tar -xf /out/sources/lpsx-nes-d13c2b65130358c9a0a7c02d99cbdb75646f0cc1.tar -C /tmp/build/lpsx-nes
tar -xf /out/sources/lpsx-snes-92a1c12c038ab89093a88056e834328b9004e69b.tar -C /tmp/build/lpsx-snes
tar -xf /out/sources/lpsx-gba-8558cc6e21a130a685a520052fddcb9872af6060.tar -C /tmp/build/lpsx-gba
tar -xf /out/sources/lpsx-n64-53b88bac27493289c62e2c48c1a26d3141c3458d.tar -C /tmp/build/lpsx-n64

(cd /tmp/build/lpsx-nes && mkdir -p out/aarch64 && \
    gcc -O2 -flto -g -fPIC -fvisibility=hidden -std=gnu99 -I/work/repos/core/lpsx-play/include \
        src/cpu.c src/cpu_watch.c src/ppu.c src/apu.c src/mapper.c src/audio_ext.c \
        src/nes.c src/vs.c src/fds.c src/epsm.c src/boards_*.c -shared \
        -fprofile-use="$PWD/pgo/aarch64" -fprofile-prefix-path="$PWD" \
        -fprofile-correction -Werror=missing-profile -Wno-error=coverage-mismatch \
        -o out/aarch64/lpsx-nes.so -lm) >/tmp/lpsx-nes.log 2>&1
aarch64-linux-gnu-strip -o /out/lib/lpsx/engines/lpsx-nes.so /tmp/build/lpsx-nes/out/aarch64/lpsx-nes.so

(cd /tmp/build/lpsx-snes && mkdir -p out/aarch64 && \
    gcc -O2 -flto -g -fPIC -fvisibility=hidden -std=gnu99 -I/work/repos/core/lpsx-play/include \
        src/cpu.c src/bus.c src/ppu.c src/spc.c src/dsp.c src/sa1.c src/chips.c \
        src/sdd1.c src/spc7110.c src/gsu.c src/necdsp.c src/cx4.c src/st018.c \
        src/bsx.c src/gb.c src/sgb.c src/input.c src/snes.c -shared \
        -fprofile-use="$PWD/pgo/aarch64" -fprofile-prefix-path="$PWD" \
        -fprofile-correction -Werror=missing-profile -Wno-error=coverage-mismatch \
        -o out/aarch64/lpsx-snes.so -lm) >/tmp/lpsx-snes.log 2>&1
aarch64-linux-gnu-strip -o /out/lib/lpsx/engines/lpsx-snes.so /tmp/build/lpsx-snes/out/aarch64/lpsx-snes.so

# The Cortex-A35 result selects this independently of host-side training.
(
    cd /tmp/build/lpsx-gba
    mkdir -p out/aarch64
    set --
    if [ "$GBA_AARCH64_PGO" = 1 ]; then
        set -- -fprofile-use="$PWD/pgo/aarch64" -fprofile-prefix-path="$PWD" \
            -fprofile-correction -Werror=missing-profile -Wno-error=coverage-mismatch
    fi
    printf 'GBA_AARCH64_PGO=%s SOURCE=8558cc6e21a130a685a520052fddcb9872af6060\n' "$GBA_AARCH64_PGO"
    gcc -O2 -flto -g -fno-tree-slp-vectorize -fPIC -fvisibility=hidden -std=gnu99 \
        -I/work/repos/core/lpsx-play/include src/cpu.c src/bus.c src/ppu.c src/apu.c \
        src/bios.c src/bios_sound.c src/bios_mplay.c src/gba.c -shared "$@" \
        -o out/aarch64/lpsx-gba.so -lm
) >/tmp/lpsx-gba.log 2>&1 || { cat /tmp/lpsx-gba.log >&2; exit 1; }
sed -n '/^GBA_AARCH64_PGO=/p' /tmp/lpsx-gba.log
aarch64-linux-gnu-strip -o /out/lib/lpsx/engines/lpsx-gba.so /tmp/build/lpsx-gba/out/aarch64/lpsx-gba.so

(cd /tmp/build/lpsx-n64 && LPSX_N64_NO_DOCKER=1 PGO=use \
    LPSX_PLAY=/work/repos/core/lpsx-play sh build-aarch64.sh) >/tmp/lpsx-n64.log 2>&1
aarch64-linux-gnu-strip -o /out/lib/lpsx/engines/lpsx-n64.so /tmp/build/lpsx-n64/out/aarch64/lpsx-n64.so

mkdir -p /tmp/build/lpsx-psx
tar -xf /out/sources/lpsx-psx-888b162ca98173f5f5a2e1bf8c12b566d5e709e3.tar -C /tmp/build/lpsx-psx
(cd /tmp/build/lpsx-psx && \
    make JOBS=4 OUT=out/aarch64-linux TAG=aarch64-linux CC=gcc OPT="-O2 -g" \
        LPSX_PLAY=/work/repos/core/lpsx-play \
        out/aarch64-linux/lpsx-psx.so out/aarch64-linux/psx-emulator.so) >/tmp/lpsx-psx.log 2>&1
for file in lpsx-psx.so psx-emulator.so; do
    readelf -h "/tmp/build/lpsx-psx/out/aarch64-linux/$file" | grep -q "Machine:.*AArch64"
    nm -D --defined-only "/tmp/build/lpsx-psx/out/aarch64-linux/$file" | grep -q lpx_core_get
    aarch64-linux-gnu-strip -o "/out/lib/lpsx/engines/$file" "/tmp/build/lpsx-psx/out/aarch64-linux/$file"
done

for id in md; do
    copy_tree "/work/repos/emulation/lpsx-$id" "/tmp/build/lpsx-$id"
    (cd "/tmp/build/lpsx-$id" && LPSX_PLAY=/work/repos/core/lpsx-play make -B "out/lpsx-$id.so") >"/tmp/lpsx-$id.log" 2>&1
    aarch64-linux-gnu-strip -o "/out/lib/lpsx/engines/lpsx-$id.so" "/tmp/build/lpsx-$id/out/lpsx-$id.so"
done

# Native AArch64 RetroArch with the PSC patches.
mkdir -p /tmp/wp /tmp/ra /tmp/pkg
tar xf /out/sources/wayland-protocols-1.45.tar.xz -C /tmp/wp --strip-components=1
cat >/tmp/pkg/wayland-protocols.pc <<'PC'
datadir=/tmp/wp
pkgdatadir=/tmp/wp
Name: wayland-protocols
Description: Wayland protocols
Version: 1.45
PC
tar xzf /out/sources/retroarch-1.22.2.tar.gz -C /tmp/ra --strip-components=1
for p in /patches/*.patch; do [ -f "$p" ] && patch -d /tmp/ra -p1 < "$p" >/dev/null; done
(cd /tmp/ra && export PKG_CONFIG_PATH=/tmp/pkg CFLAGS="-O2 -g -DPSC_ALSA_S16" CXXFLAGS="-O2 -g -DPSC_ALSA_S16" && \
    ./configure --prefix=/usr --enable-wayland --enable-egl --enable-kms \
      --enable-opengles --enable-opengles3 --enable-opengles3_1 --enable-opengles3_2 \
      --enable-alsa --enable-udev --enable-threads --enable-zlib \
      --disable-sdl --disable-sdl2 --disable-x11 --disable-vulkan --disable-pulse --disable-qt \
      --disable-ffmpeg --disable-discord --disable-v4l2 --disable-libdecor --disable-systemd \
      --disable-dbus --disable-tinyalsa --disable-opengl1 --disable-crtswitchres --disable-jack \
      --disable-oss --disable-pipewire --disable-libusb --disable-builtinmbedtls --disable-ssl \
      --disable-cheevos --disable-update_cores --disable-update_assets >/tmp/ra-configure.log 2>&1 && \
    make -j"${JOBS:-4}" >/tmp/ra-build.log 2>&1)
aarch64-linux-gnu-strip -o /out/bin/retroarch /tmp/ra/retroarch
cp -L /lib/aarch64-linux-gnu/libudev.so.1 /out/lib/runtime/libudev.so.1
mkdir -p /tmp/joypad
tar xzf /out/sources/joypad-autoconfig-v1.22.0.tar.gz -C /tmp/joypad --strip-components=1
mkdir -p /out/share/retroarch/autoconfig
cp -R /tmp/joypad/udev /out/share/retroarch/autoconfig/

# Pinned libretro cores. Generic Unix targets use AArch64 code generation.
core() { # NAME SUBDIR MAKEFILE ARGS...
    name=$1 sub=$2 mk=$3; shift 3
    rm -rf "/tmp/$name"; mkdir -p "/tmp/$name"
    tar xzf "/out/sources/$name.tar.gz" -C "/tmp/$name" --strip-components=1
    for p in "/patches/$name"/*.patch; do [ -f "$p" ] && patch -d "/tmp/$name" -p1 < "$p" >/dev/null; done
    (cd "/tmp/$name/$sub" && env -u CFLAGS -u CXXFLAGS -u LDFLAGS make -f "$mk" "$@" -j"${JOBS:-4}") >"/tmp/$name.log" 2>&1 || { tail -40 "/tmp/$name.log"; exit 1; }
    so=$(find "/tmp/$name" -name '*_libretro.so' | head -1)
    [ -n "$so" ]
    aarch64-linux-gnu-strip -o "/out/lib/libretro/${name}_libretro.so" "$so"
}
core fceumm . Makefile.libretro platform=unix
core snes9x libretro Makefile platform=unix
core genesis_plus_gx . Makefile.libretro platform=unix
core gambatte . Makefile.libretro platform=unix
core gpsp . Makefile platform=unix
core mednafen_pce_fast . Makefile platform=unix
core pcsx_rearmed . Makefile.libretro platform=unix USE_LIBRETRO_VFS=1 HAVE_PHYSICAL_CDROM=0
core mupen64plus_next . Makefile platform=unix ARCH=aarch64 FORCE_GLES3=1 HAVE_DYNAREC=1
core fbneo src/burner/libretro Makefile platform=unix LIBS=-lpthread
INSIDE

# PPSSPP needs CMake and Ninja additions to the native bookworm image.
docker run --rm --network bridge -v "$OUT:/out" "$IMAGE" sh -ec '
set -eu
apt-get update -qq >/tmp/apt.log 2>&1
apt-get install -y -qq --no-install-recommends cmake ninja-build >>/tmp/apt.log 2>&1
cmake /out/sources/ppsspp-src -G Ninja -B /tmp/ppsspp-build -DCMAKE_BUILD_TYPE=Release \
  -DLIBRETRO=ON -DUSING_GLES2=ON -DUSING_EGL=ON -DARM_NO_VULKAN=ON -DUSING_X11_VULKAN=OFF \
  -DUSE_FFMPEG=ON -DUSE_SYSTEM_FFMPEG=OFF -DUSE_DISCORD=OFF -DUSE_MINIUPNPC=OFF \
  -DUSE_SYSTEM_LIBPNG=OFF -DUSE_SYSTEM_ZSTD=OFF -DUSE_SYSTEM_FREETYPE=OFF -DUSE_SYSTEM_LIBCHDR=OFF \
  -DUSE_CCACHE=OFF -DHEADLESS=OFF -DUNITTEST=OFF -DATLAS_TOOL=OFF >/tmp/ppsspp-cmake.log 2>&1
ninja -C /tmp/ppsspp-build -j"${JOBS:-4}" ppsspp_libretro >/tmp/ppsspp-build.log 2>&1
aarch64-linux-gnu-strip -o /out/lib/libretro/ppsspp_libretro.so /tmp/ppsspp-build/lib/ppsspp_libretro.so
rm -rf /tmp/ppsspp-assets
mkdir -p /tmp/ppsspp-assets/PPSSPP /out/share/retroarch
cp -a /out/sources/ppsspp-src/assets/. /tmp/ppsspp-assets/PPSSPP/
rm -rf /tmp/ppsspp-assets/PPSSPP/debugger
tar --sort=name --mtime="@0" --owner=0 --group=0 --numeric-owner \
    -C /tmp/ppsspp-assets -cf - PPSSPP | gzip -n -9 > /out/share/retroarch/ppsspp-assets.tar.gz
'

find "$OUT/bin" "$OUT/lib" -type f -exec file {} \; > "$OUT/ARCHITECTURE.txt"
if grep -v 'ARM aarch64' "$OUT/ARCHITECTURE.txt" >/dev/null; then
    echo "non-AArch64 output found" >&2
    exit 1
fi
if [ -n "${AARCH64_NET_TGZ:-}" ]; then
    [ -s "$AARCH64_NET_TGZ" ] || { echo "missing network package: $AARCH64_NET_TGZ" >&2; exit 2; }
    mkdir -p "$OUT/share/aarch64"
    cp "$AARCH64_NET_TGZ" "$OUT/share/aarch64/psc-net-aarch64.tar.gz"
fi
RELEASE="$OUT/release"
rm -rf "$RELEASE"
mkdir -p "$RELEASE"
cp -R "$OUT/bin" "$OUT/lib" "$OUT/share" "$RELEASE/"
cp "$OUT/ARCHITECTURE.txt" "$RELEASE/"
echo "USB release layer staged in $RELEASE"
echo "AArch64 userspace built in $OUT"
