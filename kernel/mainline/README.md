# Rockman ARM64 bring-up

The [v7 identity map probe](#v7-linux-74-identity-map-probe) targets **Linux 7.4**. The standalone diagnostic build and v6 entry
probe remain pinned to 7.3.9 for reproducibility. See the [porting notes](rockman-usb-boot.md#linux-74-target).

Run `sh kernel/mainline/build.sh` from the repository checkout. The build
requires Docker with Linux ARM64 support, curl, and shasum. Set `JOBS` to
adjust compilation parallelism. The script checks the upstream archive
against a pinned SHA-256 before configuring or compiling the kernel.

The artifacts in `out/mainline/artifacts/` are an ARM64 `Image`, its
`.config`, the `mt8167-sony-rockman.dtb` board description, and a
separate `diagnostic.cpio` initramfs. PID 1 starts an
interactive BusyBox shell with procfs, sysfs and devtmpfs. It does not
mount storage or start network services. A background worker checks for
/dev/ttyGS0 every second and restarts the diagnostic shell after logout.

Boot the diagnostic environment on QEMU's ARM64 virtual board:

```sh
qemu-system-aarch64 -machine virt -cpu cortex-a53 -m 512 -nographic -nic none \
    -kernel out/mainline/artifacts/Image \
    -initrd out/mainline/artifacts/diagnostic.cpio \
    -append 'console=ttyAMA0 rdinit=/init'
```

The kernel enables upstream USB Wi-Fi drivers from the Realtek rtw88
and rtl8xxxu families, MediaTek MT7601U and mt76, and Atheros ath9k_htc.
The USB Bluetooth driver includes Broadcom, MediaTek and Realtek
support. The initramfs provides a diagnostic shell and BusyBox utilities.
On Rockman it also starts a shell on the rear USB CDC ACM device if
the MediaTek gadget controller enumerates. Adapter firmware and connectivity testing require a hardware
image. The PlayStation Classic needs a board-specific device tree and a
RAM boot handoff compatible with its stock boot chain.

Use the [Rockman board description in the Sony GPL snapshot][rockman]
as the board wiring reference. This initial device tree uses 1 GiB of
RAM starting at `0x40000000`, the four reservations exposed by the
running stock device tree, PSCI over SMC, and the board UART0 at
`0x11005000` with 921600 baud. The rear USB port uses peripheral mode for diagnostics.
USB host, HDMI, and eMMC remain outside the board bring-up scope.

The Rockman DTB targets physical hardware. Use QEMU's generated DTB
for the virtual machine. A hardware RAM boot requires an AArch64
loader that supplies the Rockman DTB and sets the initramfs bounds
in its chosen node. Capture early boot on the board UART. The USB
serial console provided by the stock kernel is available only while
that kernel is running. On the tested console both kexec system calls
resolve to the unimplemented syscall handler.

After UART, validate USB host enumeration, adapter firmware loading,
and concurrent Wi-Fi traffic and Bluetooth input. Record results by
USB vendor and product ID across chipset families before packaging a
release.

[rockman]: https://github.com/lscorcia/linux-sony-psclassic/blob/d716d7e29e0bf25569e20093d5260c13f618aaf1/arch/arm64/boot/dts/mediatek/aiv8167_rockman_emmc.dts

## Diagnostic FIT

Run `sh kernel/mainline/build-fit.sh` after building the kernel. It
produces `out/mainline/fit/rockman-7.3.9-diagnostic.itb`. The build
checks the extracted payloads, hashes, LZ4 trailer, AArch64 entry
alignment and memory ranges. This unsigned diagnostic FIT requires
an AArch64-capable firmware handoff. The stock Rockman firmware
sets up the kernel entry in AArch32. See the
[USB and firmware investigation](rockman-usb-boot.md).

A separate stock-layout candidate uses the AArch32 entry convention
and then calls the MediaTek firmware's AArch64 kernel boot service.
Build it with `sh kernel/mainline/build-handoff-fit.sh STOCK_BOOTIMG2`.
The candidate is written under `out/mainline/handoff/`. The firmware
enters a small AArch64 routine embedded in the ARM32 stage. This routine
copies the kernel, device tree and initramfs to their final addresses,
then enters Linux with the DTB address in x0. An orange LED indicates
the firmware request. Green indicates the branch to Linux. A repeating
green heartbeat comes from the initramfs. Use the rear USB serial port
to check `uname -rm`. This diagnostic environment has no HDMI dashboard.
The build only reads the supplied stock backup and writes local files.

## V6 entry and ARM32 readback

Run `sh kernel/mainline/v6/build.sh` with the verified rear-USB ARM32
backup in `out/mainline/recovery/BOOTIMG1.img`, the exact instrumented
v5 Image in `out/mainline/artifacts/Image`, and the FIT builder installed.
The script produces `out/mainline/v6/probe.itb` locally. It does not
write any device. The pinned hashes protect the binary offsets.
From the output directory run
`python3 ../../../kernel/mainline/v6/verify.py` with Unicorn installed.

This probe includes the real Linux 7.3.9 header, primary entry code,
MMU state check, boot argument preservation and cache maintenance.
It branches back immediately after preserve_boot_args, before setting
up the stack and identity map. It cannot boot the full ARM64 system.
The ARM32 reader copies a volatile RAM record into the in-memory
Linux 4.4.22 banner before the kernel reuses that memory.
Read it with `dmesg | grep 'V6.* version'` after boot.

* `V6OK!` indicates that the ARM32 reader received a successful result.
* `A2CH0DB` means AArch64 EL2, verified copies, return from the kernel
  entry fragment, MMU flag zero, expected DTB and matching saved arguments.
* `V6ERR` indicates a check failed. An X after the EL indicates a copy error.
* `V6RET` indicates a direct return from the first firmware request.

A hang before the ARM32 reader runs prevents readback. The record is
not designed to survive power loss. Keep BOOTIMG2 and MISC unchanged.

## V7 Linux 7.4 identity map probe

From the repository root, use the same ARM32 recovery image and Docker
FIT builder as v6. The scripts write only local build outputs.

```sh
sh kernel/mainline/v7/linux.sh
sh kernel/mainline/v7/build.sh
cd out/mainline/v7
python3 ../../../kernel/mainline/v7/verify.py
python3 ../../../kernel/mainline/v7/qemu.py
```

The checks require Python with Unicorn and a local Docker image named
`psc-mainline-qemu` containing qemu-system-aarch64. The builder derives
the code ranges and table locations from the Linux 7.4 System.map.
It packages a bounded fragment of Image alongside the ARM32 recovery
kernel in `probe.itb`. It returns immediately after
`__pi_create_init_idmap`, before installing the tables or enabling the
MMU. The probe checks identity translations and code/data permissions
at 4 KiB intervals, then copies its RAM record into the ARM32 banner.
The live kernel remains Linux 4.4.22.

Read `dmesg | grep 'V7.* version'` over serial. In a successful
`V7OK!` record, A2 means AArch64 EL2, C marks verified copies, H marks
return from table creation, S confirms the expected stack, 0 means
the MMU was off, B confirms the saved arguments, the next digit counts
table pages, and I confirms the identity and permission checks.
`V7ERR` signals a failed check. `V7RET` means the firmware returned
directly to ARM32. A hang before return prevents volatile readback.
