/* SPDX-License-Identifier: GPL-2.0-only */
.syntax unified
.arch armv7-a
.arch_extension sec
.arm
.section .text
.global _start

/* Entered by LK/BL31 using the stock AArch32 Linux entry contract. */
_start:
	mrc	p15, 0, r0, c1, c0, 0
	tst	r0, #1
	bne	stop			/* Physical MMIO requires the MMU off. */
	ldr	r6, =0x1000b000
	/* MT8167 packs five 3-bit mux fields per register. */
	ldr	r8, [r6, #0x300]
	bic	r8, r8, #7
	str	r8, [r6, #0x300]	/* GPIO0, mode 0. */
	ldr	r8, [r6, #0x320]
	bic	r8, r8, #0x1c0
	str	r8, [r6, #0x320]	/* GPIO12, mode 0. */
	mov	r7, #1
	str	r7, [r6, #0x104]	/* Red: entered AArch32 stage. */
	ldr	r7, =0x1001
	str	r7, [r6, #4]		/* Both LEDs are GPIO outputs. */
	mov	r7, #0x1000
	str	r7, [r6, #0x108]	/* Green off after red is asserted. */
	dsb	sy
	tst	r0, #4
	bne	stop

	mov	r0, #0
	mcr	p15, 0, r0, c7, c5, 0	/* Invalidate the instruction cache. */
	dsb	sy
	isb
	ldr	r0, =0x82000200		/* MediaTek kernel boot service (SMC32). */
	adr	r1, entry_payload		/* ARM64 diagnostic entry. */
	ldr	r2, =0x42000000		/* Becomes x0 at the ARM64 entry. */
	mov	r3, #0			/* Becomes x1. */
	mov	r4, #1			/* Select AArch64. */
.global request_handoff
request_handoff:
	mov	r7, #0x1000
	str	r7, [r6, #0x104]	/* Orange: requesting AArch64. */
	dsb	sy
	smc	#0

	/* A returning SMC did not perform the handoff. */
	mov	r7, #0x1000
	str	r7, [r6, #0x108]	/* Red: call returned. */
stop:
	wfe
	b	stop

.ltorg
/* Three 12-byte rows immediately precede the inline ARM64 entry.
 * Each source offset is relative to the beginning of its own row. */
.balign 8
.word 0
payload_table:
	.word kernel_payload - ., 0x41000000, kernel_end - kernel_payload
	.word dtb_payload - ., 0x42000000, dtb_end - dtb_payload
	.word initrd_payload - ., 0x42400000, initrd_end - initrd_payload

entry_payload:
	.incbin "entry64.bin"
.balign 8
kernel_payload:
	.incbin "Image"
.balign 4
kernel_end:
dtb_payload:
	.incbin "rockman-with-initrd.dtb"
.balign 4
dtb_end:
initrd_payload:
	.incbin "diagnostic.cpio"
.balign 4
initrd_end:
