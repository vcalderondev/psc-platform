# AArch64 Wi-Fi and Bluetooth userspace

`build.sh` produces `out/aarch64-net/psc-net-aarch64.tar.gz`, a self-contained
rootfs overlay for the Linux 7.4 AArch64 initramfs. It includes:

- `wpa_supplicant`, `wpa_cli` and `wpa_passphrase`
- `iw`, `rfkill` and a static BusyBox for `udhcpc` and diagnostics
- BlueZ `bluetoothd`, `bluetoothctl` and `btmgmt`
- bluez-alsa `bluealsa` exposed under the LPSX name `bluealsad`
- a private D-Bus daemon plus the BlueZ and bluez-alsa policies
- ALSA plugins/configuration and the non-glibc runtime library closure

The package targets Debian bookworm ARM64 and pins the distribution package
versions in `VERSIONS`. `wpa_passphrase` is built from pinned upstream 2.12
source because Debian omits that utility. Package copyright files are retained
under `usr/share/doc/aarch64-net/`.

Extract the tar at the root of an initramfs that already provides the AArch64
glibc/runtime from `dashboard22.tgz`. Clients that invoke the tools directly
should use `LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu`. A system D-Bus must be
started with `/usr/share/dbus-1/system.conf` before `bluetoothd`; both
`bluetoothd` and `bluealsa` inherit that bus address. Pairing storage defaults
to `/var/lib/bluetooth`, which must be writable or restored before pairing.

This package supplies userspace only. Firmware, kernel drivers and the MUSB
fix are validated by the separate v26 kernel recipes.
