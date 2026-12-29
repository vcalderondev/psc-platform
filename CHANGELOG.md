# Changelog

Every release lists the upstream version of each component in `versions.txt`.
Format: [Keep a Changelog](https://keepachangelog.com/); versions: [SemVer](https://semver.org/).

## [Unreleased]

## [2.12.2] - 2026-12-29

### Fixed
- The rear-boot image suspends an active USB host during system sleep so
  a connected OTG device can stay attached without waking the console
  immediately. Runtime autosuspend keeps its existing behavior.
- To get this fix, install the updated rear-boot kernel through LPSX
  Settings → System → Kernel patches. Updating the USB files alone leaves
  the installed kernel unchanged.

## [2.12.1] - 2026-12-24

### Fixed
- Preserve the configured RetroArch save slot when automatic indexing is off.
  LPSX can use its resume slot without overwriting a manual save in slot zero.

## [2.12.0] - 2026-12-24

### Added

- Build and ship Beetle PCE Fast for PC Engine / TurboGrafx-16 HuCards as
  `mednafen_pce_fast_libretro.so` using upstream's PlayStation Classic target.

## [2.11.2] - 2026-12-16

### Fixed
- Store BlueALSA per-device volume state under `/run/lpsx-bt/lib/bluealsa` so
  it can be written on the console's read-only root filesystem.

## [2.11.1] - 2026-12-08

The platform follows the product's rename to LPSX.

### Changed
- Everything says LPSX: the boot payload starts `/media/lpsx/boot.sh` and reads
  `<stick>/lpsx/` (settings, splash pictures, `disable-boot`, `no-modules`, logs), its splash
  program is `lpsx-splash`, RetroArch's Ozone colour theme is `LPSX` (patch
  `0005-ozone-lpsx-theme.patch`, art in `ozone/png/lpsx/`), the cover comes from
  `LPSX_RA_COVER`, and the rear-boot kernel image is `BOOTIMG1-lpsx-otg.img`.

### Added
- The payload moves the stick's old home folder (`lumen/`) to `lpsx/` before anything
  else, once: a folder rename, or, when an `lpsx/` is already there, whatever it lacks moves
  in (settings, profiles, saves, backups) and its own files win; the old folder goes only
  when every move worked. The installed release's `MANIFEST` is rewritten to the new paths.
  Scenarios `legacy-rename` and `legacy-merge` in `boot/test/run-start-tests.sh`.

### Notes
- 2.11.0 was tagged but never released: renaming the kernel's build user changed the
  rear-boot image, which then failed the check against the console-tested md5. The build
  user stays `lumen` (`/proc/version`: `lumen@psc-platform`), so the image is the same.

## [2.10.0] - 2026-12-06

RetroArch's in-game menu in the LPSX look, and games at 1080p on the KMS context.

### Added
- RetroArch: Ozone's **LPSX** colour theme (`retroarch/patches/0005`,
  `ozone_menu_color_theme = "14"`), the in-game menu in the LPSX design: flat
  navy-black, a white focus ring around a quiet white fill, no gradients, lines or pulsing
  cursor, LPSX's switch for on / off values, and sized by the output's height (x1.5 at
  1080p) instead of RetroArch's DPI guess, which the EDID-less HDMI defeats. Its quick
  menu shows the running game's cover from `LPSX_RA_COVER` (set by the frontend). The frontend
  ships its art and fonts (`assets_directory`); see README "Menu: Ozone's LPSX
  theme". In every theme, an icon missing from the assets is no longer drawn as an empty
  box. The build fails if the theme is not in the binary.

### Fixed
- RetroArch with the KMS context (Sony's Weston stopped, when the PSC compositor does not
  run) offers 1920x1080@60 (CEA VIC 16) beside 1280x720@60 in the EDID-less HDMI fallback
  (`retroarch/patches/0002`): `video_fullscreen_x/y = 1920 x 1080` picks it, so a 1080p
  frontend no longer switches the TV to 720p for a game. 0 x 0 still takes 720p.

### Changed
- Releases build only what changed: a component (compositor, RetroArch, SDL, network,
  Bluetooth, debug helpers, kernel modules and images, each libretro core) whose build key
  matches the previous release's is taken from it with its check reports, verified against
  its `SHA256SUMS` (`scripts/build-keys.sh`, `scripts/reuse-release.sh`). New release
  assets: `build-keys.txt`, `psc-cores-reports.tar.gz`. `rebuild_all` on a manual run
  builds everything. The first release with this change still builds everything.

## [2.9.0] - 2026-12-04

The rear micro-USB port as a USB host, and the DualSense's battery.

### Added
- `hid-dualsense.ko`: the DualSense's battery, as a `power_supply` with scope Device
  (`/sys/class/power_supply/ps-controller-battery-<address>/capacity` and `status`), as
  `hid-playstation` gives it on current kernels. Over USB it is read from the full report
  the pad already sends; over Bluetooth the driver turns the pad's full report (0x31) on
  and repacks each one into the simple report (0x01) the HID descriptor describes before
  the HID core parses it, so buttons, sticks and the PS button reach RetroArch, SDL and
  lpsx-buttons exactly as before. LPSX shows the charge beside each controller.
- The rear micro-USB port as a USB host (`kernel/otg/`): `psc-otg.ko`, loaded from RAM on
  the stock kernel (Bluetooth adapters and hubs on a powered OTG adapter there, checked on a
  console), and the rear-boot kernel image for BOOTIMG1 (`build-otg-kernel.sh`: Sony's
  kernel plus the built-in `psc_boot_host`), with which a console boots a LPSX stick from
  the rear port (checked on a console). LPSX installs it from Settings. The image is
  reproducible (pinned FIT timestamp) and the release build fails unless it is byte for
  byte the build checked on a console. Release assets: `BOOTIMG1-lpsx-otg.img`,
  `psc-otg.ko`, `kernel-otg-check.txt`, `kernel-otg-module-check.txt`.

## [2.8.0] - 2026-11-27

FinalBurn Neo for the arcade system, and every core at its current upstream commit.

### Added
- FinalBurn Neo (`fbneo_libretro.so`, arcade) in `cores/cores.list`, with upstream's PSC
  target `classic_armv8_a35` (NEON, Cyclone 68000). LPSX's Arcade system already
  launches it; until now the core had to be copied to the USB drive by hand. FinalBurn
  Neo has its own non-commercial license.

### Changed
- Cores moved to the current upstream commits (2026-11-27): `fceumm` (21 commits),
  `pcsx_rearmed` (20), `genesis_plus_gx` (4), `snes9x`, `gambatte` and `mupen64plus_next`
  (1 each). `gpsp` was already current, as are RetroArch 1.22.2, the joypad profiles
  v1.22.0 and PPSSPP v1.20.4 (the latest upstream releases).

## [2.7.0] - 2026-11-26

The stock-kernel modules no longer freeze the console, and a DualSense gets the standard
gamepad layout. On the console: the RTL8821CU's Wi-Fi driver loads and scans, the USB
Ethernet drivers load, and a DualSense on Bluetooth plays with RetroArch's stock profile.

### Added
- `hid-dualsense.ko` in `psc-netmod-stock.tar.gz` (`kernel/backport/hid/`): Linux 4.4 has
  no DualSense driver, so `hid-generic` numbered the pad in the order of its HID report
  (Square first, the right stick on `ABS_Z` / `ABS_RZ`) and no controller profile fitted.
  The driver maps the pad's simple report to the codes `hid-playstation` uses, on Bluetooth
  and on a cable, for the DualSense and the DualSense Edge, and takes a pad that is already
  connected. No rumble, lights, touchpad or motion.
- `build-net-modules.sh` fails when an option it switched on is read by a header shared
  with the stock kernel (`config.abi`): such an option changes the layout of a structure
  the stock kernel was built without.

### Fixed
- Every network module of 2.6.0 could freeze the console the moment its device registered
  (seen with `8821cu`): the staging `r8188eu` driver selected `CONFIG_WIRELESS_EXT`, which
  adds fields to `struct net_device` and moved `netdev_ops` by 8 bytes against the stock
  kernel. `r8188eu` is no longer built.

### Removed
- `r8188eu.ko` (RTL8188EUS adapters): see Fixed.

## [2.6.0] - 2026-11-20

Bluetooth audio and many more USB Wi-Fi / Bluetooth adapters for LPSX on Sony's stock
kernel, still entirely from RAM. Built and gated here (psc-check, the stock-kernel module
checks); on the console so far: a Realtek RTL8821C's Bluetooth pairs controllers with the
new btrtl and its firmware.

### Added
- Many more USB Wi-Fi and Bluetooth adapters in `psc-netmod-stock.tar.gz` (Sony's stock
  4.4.22 kernel), all checked against it like the rest (vermagic, every symbol exported by
  the stock kernel or by a module of the set):
  - Realtek Bluetooth: Linux 5.10's `btrtl` (`kernel/backport/`), which tells chips apart by
    `lmp_subver` + `hci_rev` and loads each one's config: RTL8723D, RTL8821C, RTL8822B/C,
    RTL8761B (4.4 gave an RTL8821C the RTL8821A's firmware: no controller), with their
    firmware in `psc-net.tar.gz` (linux-firmware 20261019).
  - Realtek Wi-Fi, out of tree (`kernel/ext-drivers.txt`, pinned by commit and sha256):
    8821CU/8811CU, 88x2BU (8812BU/8822BU), 8812AU, 8821AU.
  - The kernel's own: r8188eu (RTL8188EUS), rt2500usb, rt73usb, carl9170, ar5523 and ath3k,
    rtl8xxxu's untested IDs, rt2800usb's unknown ones; their firmware in `psc-net.tar.gz`.
- `psc-netmod-stock.tar.gz` also carries `aliases.txt` (`<module> <usb modalias glob>`) and
  `depends.txt`: a frontend loads only the driver of the adapter that is plugged in.

### Fixed
- `net/build.sh`: libnl's download URL (the tag is `libnl3_12_0`).
- Bluetooth audio in `psc-bt.tar.gz`: BlueZ is built with A2DP and AVRCP (and
  `libbluetooth`), plus SBC 2.2 and bluez-alsa 5.0.0: `bin/bluealsad` (A2DP source for
  headphones and speakers, D-Bus policy `share/dbus-1/system.d/org.bluealsa.conf`) and the ALSA
  plugins in `lib/alsa-lib/`. The console's alsa-lib 1.1.2 only loads plugins from its
  read-only `/usr/lib/alsa-lib`, so the package carries `lib/psc-bt/asound-bluealsa.conf`
  (`pcm_type` / `ctl_type bluealsa` with `@LIB@` for the unpacked `lib/`, and the `bluealsa`
  device) for `ALSA_CONFIG_PATH`; the plugins find the package's own libraries through an
  `$ORIGIN/..` rpath, everything else is the console's (checked by the build). Usage in the header of `bt/build.sh`.

## [2.5.0] - 2026-11-17

Wi-Fi, Bluetooth controllers, USB Ethernet and SDL3 for LPSX, all from RAM: new
packages a frontend unpacks to /tmp or overlays on /usr; nothing on the eMMC changes.
Verified on the console: SDL3 runs LPSX on Weston 16; on Sony's stock kernel the USB
Ethernet modules load. Not yet tried with real Wi-Fi / Bluetooth / Ethernet adapters.

### Added
- `psc-sdl3.tar.gz` (`sdl/build.sh`): SDL3 3.4.20 and sdl2-compat 2.32.74 (the SDL2 API
  on SDL3) for /usr: Wayland with xdg-shell, GLES, ALSA, udev and HIDAPI over hidraw
  (DualShock 4, DualSense, Switch Pro, Xbox pads). Every system library is loaded at run
  time; psc-check covers the console's own SDL2_image/ttf/mixer and LPSX against it.
- `psc-net.tar.gz` (`net/build.sh`): OpenSSL 4.1.0, wpa_supplicant 2.12 (+ wpa_cli,
  wpa_passphrase), iw 6.17, libnl 3.12.0 (genl), curl 8.23.0, zlib 1.4, BusyBox 1.38.0
  ntpd, Mozilla's CA bundle (2026-11-05) and the linux-firmware 20261019 files the stock
  kernel's Wi-Fi and Bluetooth drivers ask for. Smoke-tested on the console's ROOTFS1
  under ARMv7 emulation: HTTPS with the bundled CAs, NTP.
- `psc-bt.tar.gz` (`bt/build.sh`): BlueZ 5.88 (`bluetoothd` with input and HID over GATT,
  `bluetoothctl` with readline 8.3 linked in) on GLib 2.90.1, libffi 3.8.1, PCRE2 10.49;
  the console's libdbus 1.10 and system bus.
- `psc-netmod-stock.tar.gz` (`kernel/build-net-modules.sh`): 33 modules for Sony's stock
  4.4.22 kernel: mac80211 with mt7601u, rt2800usb and rtl8xxxu; Bluetooth with btusb and
  hidp; usbnet with r8152, ax88179_178a, asix, cdc_ether/ncm and smsc95xx. Checked
  offline against the stock image (vermagic, every symbol exported, no built-in change).
  ath9k and backports are not possible from RAM (relay; a built-in cfg80211).

### Notes
- This release was assembled on a workstation while the CI was unavailable: the
  components that did not change are the 2.4.1 release's files (checked against its
  SHA256SUMS); the four new packages were built with the recipes at this tag.

## [2.4.1] - 2026-11-15

### Fixed
- RetroArch crashed a few seconds into every game (`retroarch exit=139`, any core) with
  LPSX 0.12.0: a segfault at address 0 in `command_get_status`, on the first `GET_STATUS`
  network command after the content was up. LPSX's `retroarch.cfg` sets
  `libretro_directory`, RetroArch makes a core info entry for every core library in that
  folder, and without a matching `.info` file (LPSX ships none) the entry's `system_id` is
  NULL; `GET_STATUS` printed it unchecked. `lpsx-buttons`' watchdog asks `GET_STATUS`
  every 2 s. `retroarch/patches/0004`: the system id falls back to the core's own name
  (`GET_STATUS PLAYING PCSX-ReARMed,<content>,crc32=...`), as it already did without a
  core info entry, and no field of the answer can be NULL. No `.info` files are added: the
  answer must not depend on them, since a core dropped into `cores/` has none either.
  Verified on the console: games start, play and exit again.

### Added
- `retroarch/test/get-status.sh`, run by `retroarch/build.sh` on the binary it just built
  (`out/retroarch/get-status.txt`, also in the release): it starts a game with the console
  binary under ARM emulation (the console's own loader and libraries, null video / audio
  drivers, a 60-line test core, `libretro_directory` as LPSX sets it) and asks
  `GET_STATUS`, without and with an `.info` file. The 2.4.0 binary fails it (exit 139 on
  the question); a failure stops the build. Without ARM emulation on the build machine it
  reports SKIPPED; the release workflow installs qemu-user for it.

## [2.4.0] - 2026-11-15

### Added
- Boot payload: the splash shows "Loading" with three animated dots at the bottom right,
  in the language LPSX is set to (`<stick>/lpsx/settings.ini`, English as fallback; the
  text is a picture per language from LPSX's `assets/boot/`, also packed in the payload).
  It starts the moment Sony's boot animation ends, before the rest of the teardown, and
  `/tmp/lpsx-splash.sh` lets LPSX's `boot.sh` show it again on the new compositor
  (`payload/splash.sh`, `lpsx-splash --text`). Verified on the console (1080p, Weston 16):
  the splash is up 0.3 s after Sony's animation ends.

## [2.3.1] - 2026-11-15

### Fixed
- Mupen64Plus-Next (N64) froze RetroArch for good with a ROM that never programs the VI
  (seen on the console with a truncated dump, 128 KB of an 8 MB game: IPL3's checksum
  fails and the game spins). The core only returns from `retro_run` on a vertical
  interrupt, and the VI event is only scheduled after the game's first `VI_V_SYNC` write,
  so RetroArch's loop never ran again: no menu, no quit, no network commands, with any CPU
  core (dynarec or interpreters). `cores/patches/mupen64plus_next/0001`: a fallback VI
  event from power on that only hands control back, about a frame apart, until the game
  sets its own VI timing. Reproduced and checked under ARMv7 emulation (the console's
  binary, RetroArch 1.14, llvmpipe): the truncated ROM now leaves a black screen with
  RetroArch responsive, and three homebrew test ROMs run as before. Verified on the
  console with the patched core: Super Mario 64 starts, plays and exits cleanly.

### Added
- `cores/build.sh`: `KEEP_SYMBOLS=1` also keeps `<name>_libretro.unstripped.so`, to
  resolve the addresses of a crash report or a debugger session.

## [2.3.0] - 2026-11-14

### Added
- Hardware-rendered cores: they draw with GLES 3 on the PowerVR GE8300 through RetroArch's
  `gl` driver (libretro hardware context), linking the console's own libEGL / libGLESv2.
  - Mupen64Plus-Next (N64) in `cores/cores.list`: GLideN64, HLE RSP, the 32-bit ARM
    dynarec, Cortex-A35 / NEON in ARM mode (`TUNE=psc-arm`, new in `cores/build.sh`).
    Chosen over Flycast (Dreamcast) for this CPU: see README, "Hardware-rendered cores".
  - PPSSPP (PSP), its own recipe `cores/ppsspp/build.sh`: v1.20.4 from a shallow git
    checkout with the submodules it needs (cached as one tarball), CMake `LIBRETRO=ON`,
    GLES, ARMv7 JIT, no Vulkan, bundled FFmpeg. Release asset `ppsspp-assets.tar.gz`
    holds `PPSSPP/` for RetroArch's system folder (the core reads its fonts and data there).
    Links no libatomic (`patches/0001`; the console has none) and carries a hidden
    `fcntl64` shim (`psc-compat.c`) for upstream's prebuilt FFmpeg, built on glibc 2.28.
  - Both pass the `psc-check` gate (mupen64plus_next 4.3 MB, ppsspp 18 MB + 11 MB of
    assets); not yet verified on the console.
- `versions.txt`: `mupen64plus_next`, `ppsspp`.

## [2.2.1] - 2026-11-14

### Fixed
- `boot/`: the payload lets Sony's boot animation (`showLogo`) play to the end instead of
  cutting it. Sony's UI stays frozen, so its menu never follows. A finished `showLogo`
  stays a zombie under the frozen `sonyapp`, which busybox `pidof` still lists, so only
  live ones are waited for (15 s cap). Verified on the console.

## [2.2.0] - 2026-11-14

### Added
- `boot/`: LPSX's own USB boot payload, replacing Project Eris' loader.
  - It mounts the stick rw, stops Sony's UI, shows the splash (`lpsx-splash`, the
    console's SDL 2.0.4) and runs `/media/lpsx/boot.sh`.
  - It never writes the eMMC. With no LPSX on the stick, or `lpsx/disable-boot`, it
    hands the console back to Sony's menu.
  - Release asset `psc-boot-payload.tar.gz` is **unsigned**. Consumers sign it with
    `.github/actions/boot-payload`, from a private input, and verify it with the
    console's own gpg 1.4.7 / busybox / bash (`verify-payload.sh`, ARMv7 emulation, plus
    a tamper test).
  - Verified on the console: exFAT and FAT32 sticks, hot-plug, the `disable-boot`
    hand-back, a stick made from scratch from a release zip.
- `kernel/`: `overlay.ko` + `xpad.ko` for Sony's stock kernel, so a never-modded console
  gets overlayfs for the PSC compositor without a kernel flash. The payload loads them
  from RAM only on the exact stock build, and only when the feature is missing.
  - Built from Sony's GPL source (pinned) with Sony's defconfig and GCC 6.3.
  - `check-modules.sh` checks them against the stock image: vermagic, no GOT
    references, symbol coverage, and provenance (every export of the built kernel is in
    the stock image).
  - Release asset `psc-kernel-modules.tar.gz`.
- `boot/release-layout.sh`: turns a frontend release zip into the ready-to-use stick
  layout (`d8781dae-…/`, `lpsx/`, `games/`), with no Eris.
- `versions.txt`: `kernel` (the Sony source the modules are built from).

## [2.1.0] - 2026-11-14

### Added
- Cores for more systems, from pinned upstream commits with a generic recipe
  (`cores/build.sh` + `cores/cores.list`: each core's PSC make target, static libstdc++,
  psc-check gate): FCEUmm (NES), Snes9x (SNES), Genesis Plus GX (Mega Drive / Genesis),
  Gambatte (Game Boy / Color), gpSP with the ARM dynarec (GBA). NES and SNES verified on
  the console.

## [2.0.0] - 2026-11-14

### Removed
- Weston 6.0.1 (`psc-weston-6.tar.gz`) and its patches. Weston 16 is the only PSC
  compositor: on the console it runs LPSX at ~59 fps at 1080p and RetroArch 1.22 starts
  and exits back to the frontend cleanly. Without it a frontend falls back to Sony's
  Weston 1.11 and RetroArch's KMS context.

### Changed
- `compositor/build.sh` builds Weston 16.0.2 (was `build-16.sh`), patches in
  `compositor/patches/` (was `patches-16/`); its gate report is `psc-check.txt`.
- `versions.txt`: `weston`, `libdrm`, `libseat`, `libdisplay-info` (no `weston6`/`weston16`).

## [1.0.1] - 2026-11-14

### Fixed
- RetroArch: segfault right after EGL initialisation under Weston on the console. With
  GLES 3 enabled the build defines no `HAVE_OPENGLES2`, so the Wayland context had no
  attribute list for the GLES 2 context the `gl` driver asks for (patch 0003). Verified
  on the console: PCSX-ReARMed at 1920x1080, GLES 3.2 on the PowerVR GE8300, clean exit.
- CI: the native `wayland-scanner` is found on GitHub's x86-64 runners.

### Added
- `tools/debug`: `psc-crash.so`, an LD_PRELOAD crash reporter (registers, stack scan,
  library map, fsync'ed for the exFAT stick); RetroArch builds keep an unstripped
  `retroarch.debug` for symbolication, published with each release.

## [1.0.0] - 2026-11-14

First public release: the PlayStation Classic system layer, built from upstream sources.

### Added
- PSC cross toolchain: GCC 12.3 against a glibc 2.24 sysroot, linking the console's own
  libraries; `psc-check` gate that every binary loads on the console.
- Wayland 1.26.0 + wayland-protocols 1.45 + Weston 6.0.1 with PSC patches (skip the
  writeback connector, legacy fullscreen scanout, no AddFB2WithModifiers), run from RAM
  over `/usr` (nothing written to the eMMC). 1080p dashboard: 24 fps (Sony's Weston 1.11)
  to 58 fps with scanout.
- Weston 16.0.2 (libdrm 2.4.124, libseat 0.9.1, gbm compat shim; atomic KMS on the
  MediaTek driver, wl_shell restored). Experimental: the console crashed once when a
  game exited under atomic KMS; Weston 6 stays the default.
- RetroArch 1.22.2: Wayland xdg-shell + EGL/GLES 3.2, KMS/GBM context for running
  without a compositor, ALSA S16, udev input, HDMI without EDID; joypad profiles v1.22.0.
- PCSX-ReARMed libretro core from upstream (pinned commit), target `classic_armv8_a35`.
- CI release workflow: builds every component, gates it against the console, publishes
  the packages with this changelog and `versions.txt`.
