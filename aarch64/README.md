# Linux 7.4 AArch64 userspace bootstrap

`build.sh` builds native AArch64 userspace programs for the Linux 7.4
Rockman prototype without changing the armhf release artifacts. It uses the
ARM64 `psc-sim` container as a Debian bookworm native compiler and writes
ignored outputs under `out/aarch64-userspace/`.

The current bootstrap covers:

- the LPSX dashboard and `lpsx-play`;
- the NES, SNES, GBA, Mega Drive, N64 and PlayStation native cores;
- RetroArch 1.22.2 with the PSC patches, Wayland, EGL/GLES 3.2, KMS and ALSA;
- libretro FCEUmm, Snes9x, Genesis Plus GX, Gambatte, gpSP, Beetle PCE Fast,
  PCSX-ReARMed, Mupen64Plus-Next, FinalBurn Neo and PPSSPP.
- Genesis Plus GX saves its audio resampler state across normal libretro save and restore.

The output layout is `bin/`, `lib/lpsx/engines/`, `lib/libretro/` and a
`lib/runtime/libudev.so.1` needed by RetroArch. The existing AArch64 libraries
in `v25/dashboard22.tgz` satisfy the remaining dynamic dependencies. NES, SNES,
GBA and N64 build from pinned commits with their validated AArch64 PGO
profiles. NES, SNES and GBA builds fail if GCC cannot load an expected
profile. The PlayStation proxy and interpreted runtime build from a pinned
commit with its runtime exported from the pinned recompiler source.
PPSSPP assets are packaged under `share/retroarch/ppsspp-assets.tar.gz`.
Set `AARCH64_NET_TGZ` to the companion network package to stage it at
`share/aarch64/psc-net-aarch64.tar.gz` for USB layer assembly.

Run from a workspace checkout with Docker and the `psc-sim` image available:

```sh
sh psc-platform/aarch64/build.sh
```

Set `PSC_WORKSPACE` when the repository is in a separate worktree and
`AARCH64_OUT` to choose another ignored output directory. The script caches
pinned upstream source archives under `out/aarch64-userspace/sources/`.
The GBA core builds without profile-guided optimization by default. Set
`GBA_AARCH64_PGO=1` to use the GCC profiles paired with the pinned GBA source.
The profiling build rejects missing profile data and reports the selected
mode and source commit.

It writes the clean USB-ready subset to
`out/aarch64-userspace/release/`; pass that directory as
`AARCH64_USERS_STAGE` to the USB layer builder. Do not pass the output root
because it also contains source caches.

This is a userspace bootstrap, not a release image. The full platform library
set and PowerVR acceleration still have dedicated workstreams.

The companion [network and Bluetooth package](net/README.md) builds the
AArch64 tools needed for Wi-Fi association, DHCP, BlueZ controllers and
Bluetooth audio.

The [RetroArch package recipe](retroarch/package.sh) creates a deterministic
`psc-retroarch-aarch64.tar.gz` from the build output. `retroarch/smoke.sh`
loads the FCEUmm core headlessly, checks the core geometry and executes five
frames using the AArch64 runtime. Neither the binary package nor the smoke
test establishes physical PowerVR acceleration on the console.

The [libretro validation suite](retroarch/test/README.md) recreates legal
content fixtures with pinned SHA-256 hashes and runs all ten ARM64 cores
through serialization, 40-frame replay and state-restore checks in `psc-sim`.
Mupen64Plus-Next and PPSSPP use surfaceless Mesa GLES 3 on llvmpipe. These
checks cover core execution and state replay on the host; physical PowerVR
rendering, input and console performance remain console validation work.
