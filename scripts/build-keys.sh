#!/bin/sh
# The build key of every release component: "<component> <key>" lines, one per component
# (and one per libretro core of cores/cores.list, as core:<name>). A key is a hash of
# everything that decides the component's output: its recipe (the git tree of its folder,
# or its line of cores.list), the toolchain image recipe, the console sysroot tag and,
# for components built or checked against the compositor package, the compositor's key.
# Same key, same output: release.yml takes such a component from the previous release
# (scripts/reuse-release.sh) instead of building it again.
#
#   scripts/build-keys.sh [<sysroot tag>]      from the repository; needs a git checkout
#
# A tree hash covers committed files only: release builds run on a tag, so that is all
# there is. Bump KEY_SALT to force every component to build again.
set -e
cd "$(dirname "$0")/.."
SYSROOT_TAG="${1:-sysroot-v1}"
KEY_SALT=1
tree() { for p in "$@"; do git rev-parse "HEAD:$p" 2>/dev/null || echo "none:$p"; done; }
key() { printf '%s\n' "$KEY_SALT" "$SYSROOT_TAG" "$@" | sha256sum | cut -c1-16; }
TC=$(tree toolchain .github/actions/toolchain)

COMPOSITOR=$(key $TC $(tree compositor))
echo "compositor $COMPOSITOR"
# RetroArch, SDL, network and Bluetooth use compositor/common.sh and are checked with the
# compositor package overlaid: they follow its key
echo "retroarch $(key $TC $COMPOSITOR $(tree retroarch))"
echo "sdl $(key $TC $COMPOSITOR $(tree sdl))"
echo "net $(key $TC $COMPOSITOR $(tree net))"
echo "bt $(key $TC $COMPOSITOR $(tree bt))"
echo "debug $(key $TC $(tree tools/debug))"
echo "pcsx_rearmed $(key $TC $(tree cores/pcsx_rearmed))"
echo "ppsspp $(key $TC $(tree cores/ppsspp))"
# each core: its cores.list line, the shared recipe and its own patches
grep -v '^#' cores/cores.list | while read -r name rest; do
  [ -n "$name" ] || continue
  echo "core:$name $(key $TC "$name $rest" $(tree cores/build.sh "cores/patches/$name"))"
done
# the kernel modules for the stock kernel, the network modules, psc-otg.ko and the rear-boot
# kernel image: one component (one docker image, one stock kernel input; the image keeps
# its own md5 gate). No toolchain image involved.
echo "kernel $(key $(tree kernel))"
