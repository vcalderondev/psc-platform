/* SPDX-License-Identifier: GPL-2.0-only */
.text
.global _start

/* Run in place, just like the validated ARM32 -> ARM64 -> ARM32 probe.
 * Do not use a stack or touch the stock DTB until the SMC has succeeded.
 * The MMU is off, so the copies bypass the caches. Each destination is
 * verified, then invalidated to the point of coherency so that stale
 * lines left by the boot loader cannot shadow the new code or data. */
_start:
	mov	x9, #0xb000
	movk	x9, #0x1000, lsl #16
	mov	w10, #0x1000
	str	w10, [x9, #0x108]	/* Red during AArch64 copy. */
	dsb	sy
	mrs	x22, ctr_el0
	ubfx	x22, x22, #16, #4
	mov	x23, #4
	lsl	x23, x23, x22		/* Smallest data cache line in bytes. */
	sub	x24, x23, #1
	adr	x11, _start
	sub	x11, x11, #36
	mov	w12, #3
next_payload:
	ldp	w13, w14, [x11]
	ldr	w15, [x11, #8]
	add	x13, x13, x11
	mov	x17, x13
	mov	x18, x14
	mov	w19, w15
copy_word:
	ldr	w16, [x13], #4
	str	w16, [x14], #4
	subs	w15, w15, #4
	b.ne	copy_word
	dsb	sy
verify_word:
	ldr	w16, [x17], #4
	ldr	w20, [x18], #4
	cmp	w16, w20
	b.ne	copy_failed
	subs	w19, w19, #4
	b.ne	verify_word
	ldr	w14, [x11, #4]
	ldr	w15, [x11, #8]
	add	x15, x14, x15
	bic	x14, x14, x24
invalidate_line:
	dc	ivac, x14
	add	x14, x14, x23
	cmp	x14, x15
	b.lo	invalidate_line
	add	x11, x11, #12
	subs	w12, w12, #1
	b.ne	next_payload
	dsb	sy
	ic	iallu
	dsb	sy
	isb
	/* Fetch Linux's first instructions from memory, not a cache. */
	mrs	x16, CurrentEL
	cmp	x16, #8
	b.ne	el1_caches
	mrs	x16, sctlr_el2
	bic	x16, x16, #(1 << 12)
	bic	x16, x16, #(1 << 2)
	msr	sctlr_el2, x16
	b	caches_off
el1_caches:
	mrs	x16, sctlr_el1
	bic	x16, x16, #(1 << 12)
	bic	x16, x16, #(1 << 2)
	msr	sctlr_el1, x16
caches_off:
	isb
	ic	iallu
	dsb	sy
	isb
	str	w10, [x9, #0x104]
	mov	w10, #1
	str	w10, [x9, #0x108]	/* Green at the Linux branch. */
	dsb	sy
	mov	x0, #0x42000000
	mov	x1, xzr
	mov	x2, xzr
	mov	x3, xzr
	mov	x9, #0x41000000
	br	x9

/* A destination did not hold the copied data: fast red blink. */
copy_failed:
	mov	w10, #0x1000
	str	w10, [x9, #0x108]
	mov	w10, #1
1:	str	w10, [x9, #0x104]
	dsb	sy
	mov	w14, #0x2000000
2:	subs	w14, w14, #1
	b.ne	2b
	str	w10, [x9, #0x108]
	dsb	sy
	mov	w14, #0x2000000
3:	subs	w14, w14, #1
	b.ne	3b
	b	1b
