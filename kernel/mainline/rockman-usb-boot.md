# Rockman rear USB boot investigation

## Linux 7.4 target

Target Linux 7.4 for the next ARM64 probes and full kernel bring-up.
The [upstream archive](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz)
has [SHA-256](https://www.kernel.org/pub/linux/kernel/v7.x/sha256sums.asc)
`59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`.
Keep the 7.3.9 v6 artifacts as the hardware baseline. Recompute the entry
offsets and verify the ARM32 readback on 7.4 before extending the probe
to identity mapping.

## Initial investigation

The rear micro-USB presents the stock kernel's serial gadget. The
tested console reports Linux 4.4.22 on armv7l and both kexec system
calls resolve to sys_ni_syscall. The Mac saw no fastboot device in
this mode.

Static inspection used a read-only copy of the first 384 KiB of the
eMMC boot area, SHA-256
92cc6095830561ed4a34427be01914865e8153f1f43155752af58785c2e786b9.
Offsets are relative to that read.

- The fastboot initialization block at 0x18cb8–0x18d54 registers
  getvar, download, flash, erase, reboot, reboot-bootloader,
  oem reboot-recovery and oem continue. It registers no boot handler.
- The oem continue handler at 0x18910 acknowledges the command and
  sets the state that exits the fastboot loop at 0x17ff8. It does
  not consume a downloaded kernel.
- The download:boot string is referenced on the flash path. It
  does not implement the standard fastboot boot operation.

The normal firmware path selects an eMMC boot image and enters the
stock kernel in AArch32. No fastboot command was sent and no partition
was changed. The test console remained on ARM32. A fallback from a
failed ARM64 handoff was not exercised.

- [Stock boot UART log](https://gist.github.com/nvsofts/09a0bd09336c49bce0f7efe8d4fa9f56)
- [AArch64 kernel entry requirements](https://docs.kernel.org/arch/arm64/booting.html)
- [PlayStation Classic fastboot research](https://cybercx.co.nz/blog/playstation-classic-hacking/)

## FIT and stock firmware handoff

The diagnostic FIT uses an ARM64 Image, the Rockman DTB and the
diagnostic initramfs. Host-side inspection confirms that all three
payloads match their build artifacts and that their load ranges are
disjoint and below the ATF reservation. This confirms the container
layout. Firmware acceptance is a separate requirement.

Read-only inspection of the first 128 KiB of TEE1 on the test device
(SHA-256 86c050db919975036bb2493fe7f37c7dc7c76f7dc97cca835569fe119a4c5299)
identified the stock non-secure kernel entry setup. Its routine at
file offset 0xc770 logs the AArch32 selection and unconditionally
returns SPSR 0x1d3. The caller stores this value in the entry
descriptor at 0xc86c. This is the same SPSR seen in the stock UART log.
Marking the FIT architecture as arm64 does not change the processor
state selected by this firmware. The diagnostic FIT was kept off
the console.

## Public Rockman mainline work

Luca Scorcia published a Rockman ARM64 device tree and reported running
upstream Linux on the PlayStation Classic Mini with storage, display and
audio. The board source enables rear USB peripheral mode. The diagnostic
build now includes the MediaTek USB controller and PHY, a CDC ACM gadget
and a shell on ttyGS0. This provides a way to observe an AArch64 boot
from the Mac once a loader can perform the handoff. The cited public
board work does not describe the firmware used for that handoff.

The MT8516 platform in Scorcia's Trusted Firmware-A fork is a related
reference. Building BL31 from commit 0f9713368366 exposed an outdated
UART source path. After correcting the path in a scratch checkout, the
build also hit warnings with GCC 12 and unresolved references to
sec_hacc_derive and plat_get_spsr_for_bl33_entry. It did not produce a
Rockman firmware image.

- [Public Rockman boot report](https://gist.github.com/lscorcia/58c575a5d11657e17abca21950749c59?permalink_comment_id=6436479)
- [Rockman board source](https://github.com/lscorcia/linux/blob/2fb2bc1fd01cec9dce5431e88c7a78cc5dc335f5/arch/arm64/boot/dts/mediatek/mt8167-sony-psc-mini.dts)
- [MT8516 firmware source](https://github.com/lscorcia/trusted-firmware-a/tree/0f9713368366ac420d54455b06f2548b64f9cd70/plat/mediatek/mt8516)

## AArch64 handoff through the stock boot service

The fixed AArch32 cold entry is distinct from a second kernel entry
service. Static inspection of the console's own TEE image found the
MediaTek kernel boot SMC dispatcher at file offset 0xdd44. It accepts
the documented SMC32 kernel boot selector. The nonzero architecture
argument takes the AArch64 branch at 0xca14, which places the FDT
pointer in x0. Both TEE partitions on the target have the same SHA-256.

The vendor dispatcher and descriptor setup were executed offline
from the console dump. The emulator intercepted console logging and
stopped at secure context initialization. With architecture selector
one, the descriptor contained the requested entry PC, SPSR 0x3c9
(AArch64 EL2h), and x0–x3 containing the FDT address followed by zeroes.
The ARM32 branch produced its expected AArch32 descriptor.

The candidate FIT retains the stock container layout and boots an
AArch32 first stage. The stage copies Linux, the Rockman DTB and the
initramfs to disjoint addresses and invokes that SMC. An offline ARM32
run of the actual stage reached the call with the expected registers
and all three payloads intact. The generated FIT's compressed kernel
payload decompresses byte for byte to the tested stage. These tests
stop before real EL3 execution and have not exercised the physical
console or the rear diagnostic port.

- [MediaTek kernel boot service in Trusted Firmware](https://android.googlesource.com/device/linaro/bootloader/arm-trusted-firmware/+/cf906b2%5E!/)

## Second hardware candidate

The first candidate was flashed through the existing Settings patch
script. Both partition hashes verified before reboot, but no USB
diagnostic port appeared. The previous BOOTIMG1 was then restored via
fastboot 28.0.2. Both boot partition hashes and Linux 4.4.22 ARM32
were confirmed again. The first candidate supplied neither a physical
progress indicator nor a way to distinguish the handoff from USB
initialization failures.

The second candidate adds LED checkpoints to the ARM32 and ARM64 entry
code and an initramfs heartbeat. The LED GPIOs are taken from the stock
Rockman DTS and match the public mainline board description.
AArch32 entry is red, completed payload copy is orange, successful
AArch64 entry is green, and the initramfs flashes green. A returned
SMC changes the orange LED back to red. The candidate limits startup
to one CPU, keeps unused clocks enabled during diagnosis, adds the
MT8167 pinctrl and GPIO LED drivers and removes the duplicate ATF
reservation inherited from the upstream SoC DTS.

The second hardware test also failed to expose USB serial after reboot.
Before reboot, BOOTIMG1 read back as
`5f42ae1086e3f6060400a723dcb44e4068e652e87d44b228c02cb72ba8af2aed`
and BOOTIMG2 retained its original SHA-256. USB absence alone cannot
identify the last successful boot stage. Do not retry this image.

After recovery with fastboot 28.0.2, serial returned Linux 4.4.22
armv7l. Both partition hashes matched the pre-test backups. No persistent
crash log was available. The second candidate only checked ttyGS0 once
at init startup. A late gadget registration could therefore leave a USB
device without a shell, but cannot explain a missing USB device by itself.
The updated worker retries once a second. A simulated delayed character
device test confirmed both late detection and retry after getty exits.

The operator reported a dark LED after the second attempt. This does
not identify the last executed instruction. The stage stops before MMIO
if SCTLR.M is set, and v2 assumed both pins were already in GPIO mode.
The restored system reports mode 0 and output direction for GPIO0 and
GPIO12 in mt_gpio. This observation only applies after Linux pin setup.
The revised stage explicitly selects mode 0 for those pins and asserts
red before clearing green. An offline test initialized both mux words
to all ones and verified preservation of the other fields, payload
copies and SMC arguments. This change has not been tested on hardware.

## Isolated ARM32 entry test

BOOTIMG1 SHA-256 was `d069e88471dd2d8d8933c308f0d3c4a9ddbcf66b681890ebcb0a382b2df4b02f`.
The probe redirects the initial BL to an appended ARM32 routine, drives
three red/green cycles, writes "ARM32" over "Linux" in the RAM banner,
then branches to the original BL target with the original return address.
Serial confirmed "ARM32 version 4.4.22" in dmesg, armv7l, running LPSX
and Weston, and the unchanged BOOTIMG2 digest. USB was initially absent
despite a successful boot. This establishes execution of the probe and
return to Linux, but does not test the ARM64 payload copy or SMC.

## Isolated AArch64 round trip

The diagnostic FIT read back from BOOTIMG1 as
`a5560d9e091088059fcc1f6996b0ccbb65f6f2a2b48f383a86059b9d91da89a2`.
BOOTIMG2 retained its original SHA-256. The ARM32 probe restores the
original first instruction in RAM and requests entry at 0x40aca0d8.
The AArch64 code writes A64OK to the RAM banner, pulses green five
times and requests ARM32 entry at 0x40008000 with the saved machine
ID and DTB. RET32 indicates a direct return from the first SMC.
A steady green LED alone is inconclusive. The image contains no
Linux 7.3.9 payload.

Hardware result: after a manual button press the operator saw LPSX.
Serial confirmed `A64OK version 4.4.22` in dmesg, `4.4.22 armv7l`
from uname, a running LPSX process, the expected round-trip BOOTIMG1
digest and unchanged BOOTIMG2. Only the AArch64 code writes A64OK.
This verifies both transitions on Rockman with stock firmware. It does
not establish Linux ARM64 kernel entry or USB initialization on 7.3.9.

## Inline AArch64 Linux test

BOOTIMG1 read back as
`6cd118b8604e13264c2a01a34092f07171f1f5d31009d14ae1438a8a762794ee`.
BOOTIMG2 retained its original digest. The Settings updater backed up
the previous round-trip image as BOOTIMG1-b4920dab7b35cc3e521938992426f84f.img.
The firmware request targets an inline AArch64 stub at 0x400080c8.
It copies the three payloads after the transition, then jumps to
0x41000000. The extracted FIT, copy results and entry arguments passed
offline checks. The Image and initramfs reached 7.3.9 aarch64 in QEMU
on virt with Cortex-A35 and the virtual machine's own device tree.

On Rockman the operator twice observed steady green. No USB device
enumerated during the observation window and no heartbeat was reported.
This does not prove kernel entry. HDMI is unconfigured. For the next
trial use a distinct signal inside Linux before driver probing or
capture UART0 to separate kernel entry from peripheral failures.

## Kernel LED checkpoints (v4 and v5)

`instrument-boot.py` adds LED checkpoints to Linux 7.3.9 when the
device tree arrives at 0x42000000: red at the first `primary_entry`
instruction, orange before the MMU switch, green bursts for eight
checkpoints from `setup_arch` to `/init`, a repeating red code from a
timer, and alternating red and green from `panic_blink`. QEMU runs at
EL2 with the Rockman entry addresses reached all eight checkpoints and
the shell. v5 also verifies each payload copy, invalidates the
destinations to the point of coherency and disables the EL2
instruction cache before branching to Linux.

After a warm reboot from Linux 4.4.22, both v4 and v5 left a steady
green LED for more than a minute. The red checkpoint never appeared.
From the stock kernel, `mt_gpio` reports GPIO0 and GPIO12 in mode 0 as
outputs, and the red LED responds to its data output, so the signal
path works. A v5 attempt flashed with fastboot and powered from cold
showed no LED at all. Cold boots cannot be compared with warm reboots.

## Round trips through 0x41000000

The K64 probe extends the A64OK round trip. Its AArch64 code copies a
small routine to 0x41000000 with the v5 cache handling, runs it, and
returns to Linux 4.4.22. The serial console showed
`K64OK version 4.4.22 (30c50830-40aca0d82)`: the routine at the Linux
entry address ran, SCTLR_EL2 was 0x30c50830 with the MMU and caches
off, the AArch64 entry was 0x40aca0d8 and CurrentEL was EL2.

A second probe padded the stage with zeros to 12720876 bytes, the v5
stage size, and reported the first and last nonzero padding words.
It also returned to LPSX after a Power press and reported
`00000000-00000000`. The firmware decompresses and starts a stage of
that size, and nothing overwrites the padding before the handoff.
The firmware's LZ4 routine is the Linux legacy decoder and processes
8 MiB chunks without a separate output limit.

Steady green therefore remains ambiguous: it is both the state left by
the boot loader and the last state written by the v5 AArch64 entry.
The next diagnostic must give serial evidence that the v5 stage and its
Image copy reached the branch, or capture the kernel entry directly.

## V6 pre-MMU probe

The ARM32 stock image and full v5 diagnostic cannot fit together in
one 8 MiB partition. This probe instead includes the original Image
header and code ranges 0x21f80..0x21fdf and 0x866000..0x87803f.
The only changed instruction in these ranges is the branch to x27
at 0x8660c4, immediately after preserve_boot_args. The RAM log starts
at 0x40aca0e0, outside the running ARM32 image. The return SMC requests
the ARM32 reader at 0x40aca070 with the saved machine ID and DTB.
It copies the log to the Linux banner and restores the entry registers.

The preflight FIT SHA-256 is
`49ae8e92c52963f567af42cfef676568637b5fbdda977af2b56f9bc166086b2b`.
Unicorn exercised the ARM32 hook, the AArch64 payload and the ARM32
reader with simulated SMC boundaries. QEMU virt with Cortex-A35 and
virtualization enabled executed the ARM64 portion starting at
0x40aca120 with the final SMC replaced by a self-branch in the emulator
only. The RAM record was V6OK!A2CH0DB and the return arguments matched.
Neither emulator verifies the physical firmware transition.

## V6 hardware result

The rear port enumerated after restoring the USB role-switch code in
the stick's net.sh. Both slots initially held the verified LPSX ARM32
image. The Settings patcher wrote only BOOTIMG1. Its readback matched
the v6 digest above. Before flashing, after flashing and after reboot,
BOOTIMG2 was `cdd95ade4c1f829d6972df1e7912799195d897c3d8972c858957606d12893bf9`
and MISC was `2eb5195d89b53f2cdcad9ebb8f182a0792ae60826a6183ddb29ce83787d6e827`.

Serial dmesg returned `V6OK! version 4.4.22 (A2CH0DB---------rm)`.
The ARM32 reader recovered the EL2 result from RAM. Linux 7.3.9's
entry fragment reached the branch after preserve_boot_args with the
expected DTB and saved arguments, and LPSX was running on 4.4.22 armv7l.
The full v5 path is still unverified. The next bounded test should cover
early stack setup and __pi_create_init_idmap before enabling the MMU.

## V7 Linux 7.4 initial identity map

Linux 7.4.0 Image SHA-256 was
`54e0a61581cbae39ecfe0fb2c1351c679c71100b8bc779acdee6305716093511`.
The entry is at 0x41869088. The return branch at 0x418690a8 follows
the call to 0x41875ef0. The table arena spans 0x418c0000 through
0x418c7fff. The ARM64 verifier walks addresses in [0x41010000,
0x41ad0000) before requesting the ARM32 reader.

Unicorn returned V7OK!A1CHS0B6I, and QEMU Cortex-A35 reached the
return SMC at EL2 with V7OK!A2CHS0B6I. Clearing the first table
descriptor in the emulator caused V7ERR and preserved ARM32 return.
The updater backed up v6 on the stick and wrote only BOOTIMG1.
BOOTIMG1 read back as
`b5d4894ca3ec129e40e8d83699408b96fe28a9fcd6d12d5f6ad1aac5f2f7ac42`.
BOOTIMG2 and MISC retained their v6 digests immediately after writing.

On physical Rockman the serial banner was
`V7OK! version 4.4.22 (A2CHS0B6I-------rm)`. The EL2 probe observed
six table pages, validated all identity translations and permission
checks, and returned before MMU activation. Linux 4.4.22 armv7l and
LPSX resumed. The operator confirmed the dashboard. All three partition
digests matched their post-write values after reboot.
