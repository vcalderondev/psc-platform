#!/bin/sh
# Take from the previous release every component whose build key did not change, instead
# of building it again (release.yml). Keys: scripts/build-keys.sh; each release publishes
# its own as build-keys.txt.
#
#   scripts/reuse-release.sh <this tag> [<sysroot tag>]      from the repository, with gh
#
# Writes out/build-keys.txt (this build's keys) and out/reuse.txt ("<component> <tag>" for
# each one taken), puts the taken outputs where the build steps would have written them
# (out/<component>/, the same names, the same check reports), and prints for $GITHUB_ENV:
#   REUSE_<COMPONENT>=1        one per component taken (COMPOSITOR, RETROARCH, ...)
#   CORES_TO_BUILD=<names>     the cores of cores/cores.list still to build
# Every file taken is checked against the previous release's SHA256SUMS. With no previous
# release, or one without build-keys.txt, nothing is taken and everything is built.
# REUSE=0 in the environment: take nothing.
set -e
TAG=$1; SYSROOT_TAG="${2:-sysroot-v1}"
[ -n "$TAG" ] || { echo "usage: $0 <this tag> [<sysroot tag>]" >&2; exit 2; }
cd "$(dirname "$0")/.."
O=out; mkdir -p "$O"
sh scripts/build-keys.sh "$SYSROOT_TAG" > "$O/build-keys.txt"
: > "$O/reuse.txt"
CORES=$(sed -n 's/^core:\([^ ]*\) .*/\1/p' "$O/build-keys.txt" | tr '\n' ' ')
finish() { echo "CORES_TO_BUILD=$(echo $CORES)"; exit 0; }
log() { echo "$*" >&2; }

[ "${REUSE:-1}" = 1 ] || { log "reuse: off (REUSE=0)"; finish; }
PREV=$(gh release list --exclude-drafts --limit 30 --json tagName --jq '.[].tagName' | grep -vx "$TAG" | head -1)
[ -n "$PREV" ] || { log "reuse: no previous release"; finish; }
P="$(mktemp -d)"
gh release download "$PREV" -p build-keys.txt -p SHA256SUMS -D "$P" 2>/dev/null || true
[ -s "$P/build-keys.txt" ] && [ -s "$P/SHA256SUMS" ] || { log "reuse: $PREV has no build-keys.txt, building everything"; rm -rf "$P"; finish; }

same() { a=$(awk -v c="$1" '$1 == c {print $2}' "$O/build-keys.txt"); b=$(awk -v c="$1" '$1 == c {print $2}' "$P/build-keys.txt"); [ -n "$a" ] && [ "$a" = "$b" ]; }
# get <asset>...: download from PREV into $P and check each against its SHA256SUMS line
get() {
  for a in "$@"; do
    grep -q "  $a\$" "$P/SHA256SUMS" || { log "reuse: $a not in $PREV"; return 1; }
    [ -f "$P/$a" ] || gh release download "$PREV" -p "$a" -D "$P" >/dev/null || return 1
    (cd "$P" && grep "  $a\$" SHA256SUMS | sha256sum -c --quiet -) || { log "reuse: $a does not match SHA256SUMS"; return 1; }
  done
}
# put <asset> <out path>: copy a checked asset to where the build writes it
put() { mkdir -p "$(dirname "$O/$2")"; cp "$P/$1" "$O/$2"; }
took() { echo "$1 $PREV" >> "$O/reuse.txt"; log "reuse: $1 from $PREV"; }

# the compositor's reports: out/compositor/psc-check*.txt, published as compositor-psc-check*.txt
CREP=$(sed -n 's/^[0-9a-f]*  \(compositor-psc-check.*\.txt\)$/\1/p' "$P/SHA256SUMS")
if same compositor && [ -n "$CREP" ] && get psc-weston-16.tar.gz $CREP; then
  put psc-weston-16.tar.gz compositor/psc-weston-16.tar.gz
  for r in $CREP; do put "$r" "compositor/${r#compositor-}"; done
  took compositor; echo REUSE_COMPOSITOR=1
fi
if same retroarch && get psc-retroarch.tar.gz retroarch.debug retroarch-psc-check.txt retroarch-get-status.txt; then
  put psc-retroarch.tar.gz retroarch/psc-retroarch.tar.gz; put retroarch.debug retroarch/retroarch.debug
  put retroarch-psc-check.txt retroarch/psc-check.txt; put retroarch-get-status.txt retroarch/get-status.txt
  took retroarch; echo REUSE_RETROARCH=1
fi
if same debug && get psc-crash.so; then put psc-crash.so debug/psc-crash.so; took debug; echo REUSE_DEBUG=1; fi
if same sdl && get psc-sdl3.tar.gz sdl-psc-check.txt; then
  put psc-sdl3.tar.gz sdl/psc-sdl3.tar.gz; put sdl-psc-check.txt sdl/psc-check.txt
  took sdl; echo REUSE_SDL=1
fi
if same net && get psc-net.tar.gz net-psc-check.txt net-psc-check-libz-users.txt; then
  put psc-net.tar.gz net/psc-net.tar.gz; put net-psc-check.txt net/psc-check.txt
  put net-psc-check-libz-users.txt net/psc-check-libz-users.txt
  took net; echo REUSE_NET=1
fi
if same bt && get psc-bt.tar.gz bt-psc-check.txt; then
  put psc-bt.tar.gz bt/psc-bt.tar.gz; put bt-psc-check.txt bt/psc-check.txt
  took bt; echo REUSE_BT=1
fi
if same kernel && get psc-kernel-modules.tar.gz psc-netmod-stock.tar.gz kernel-net-modules-check.txt \
     psc-otg.ko BOOTIMG1-lumen-otg.img kernel-otg-check.txt kernel-otg-module-check.txt; then
  mkdir -p "$O/kernel"; tar xzf "$P/psc-kernel-modules.tar.gz" -C "$O/kernel"   # modules/, config.diff
  put psc-netmod-stock.tar.gz kernel-net/psc-netmod-stock.tar.gz; put kernel-net-modules-check.txt kernel-net/check.txt
  put psc-otg.ko kernel-otg/psc-otg.ko; put BOOTIMG1-lumen-otg.img kernel-otg/BOOTIMG1-lumen-otg.img
  put kernel-otg-check.txt kernel-otg/check.txt; put kernel-otg-module-check.txt kernel-otg/check-module.txt
  took kernel; echo REUSE_KERNEL=1
fi
# cores: the .so is an asset of its own, the reports and build-info are in psc-cores-reports.tar.gz
R="$P/reports"
if get psc-cores-reports.tar.gz; then mkdir -p "$R" && tar xzf "$P/psc-cores-reports.tar.gz" -C "$R"; fi
if same pcsx_rearmed && [ -f "$R/psc-check.txt" ] && get pcsx_rearmed_libretro.so; then
  put pcsx_rearmed_libretro.so cores/pcsx_rearmed_libretro.so
  mkdir -p "$O/cores"; cp "$R/psc-check.txt" "$O/cores/"; [ -f "$R/build-info.txt" ] && cp "$R/build-info.txt" "$O/cores/"
  took pcsx_rearmed; echo REUSE_PCSX_REARMED=1
fi
if same ppsspp && [ -f "$R/ppsspp.psc-check.txt" ] && get ppsspp_libretro.so ppsspp-assets.tar.gz; then
  put ppsspp_libretro.so cores/ppsspp_libretro.so; put ppsspp-assets.tar.gz cores/ppsspp-assets.tar.gz
  cp "$R"/ppsspp.*.txt "$O/cores/"
  took ppsspp; echo REUSE_PPSSPP=1
fi
left=""
for c in $CORES; do
  if same "core:$c" && [ -f "$R/$c.psc-check.txt" ] && get "${c}_libretro.so"; then
    put "${c}_libretro.so" "cores/${c}_libretro.so"; cp "$R/$c".*.txt "$O/cores/"
    took "core:$c"
  else left="$left $c"; fi
done
CORES=$left
rm -rf "$P"
finish
