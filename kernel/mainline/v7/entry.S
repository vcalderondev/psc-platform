/* SPDX-License-Identifier: GPL-2.0-only */
.text
.global _start
.include "layout.inc"
_start:
    adr x28,_start
    sub x28,x28,#64
    mov w8,#'A'
    strb w8,[x28,#5]
    mrs x8,CurrentEL
    lsr x8,x8,#2
    add w8,w8,#'0'
    strb w8,[x28,#6]
    dsb sy
    .include "copy.inc"
    mov w8,#'C'
    strb w8,[x28,#7]
    mov x26,sp
    adr x27,returned
    /* The sparse Image omits the zero-filled page-table arena. */
    ldr x10,=TABLE_BASE
    ldr x11,=TABLE_END
1:  stp xzr,xzr,[x10],#16
    cmp x10,x11
    b.lo 1b
    dsb sy
    br x9
returned:
    /* Return immediately after Linux's create_init_idmap. No TTBR writes. */
    mov x11,sp
    mov sp,x26
    dsb sy
    mov w8,#'H'
    strb w8,[x28,#8]
    ldr x10,=EARLY_STACK
    cmp x11,x10
    b.ne failed
    mov w8,#'S'
    strb w8,[x28,#9]
    cbnz x19,failed
    mrs x10,CurrentEL
    cmp x10,#8
    b.ne 2f
    mrs x10,sctlr_el2
    b 3f
2:  mrs x10,sctlr_el1
3:  tbnz x10,#0,failed
    mov w8,#'0'
    strb w8,[x28,#10]
    mov x9,#0x42000000
    cmp x21,x9
    b.ne failed
    ldr x10,=BOOT_ARGS
    ldp x11,x12,[x10]
    ldp x13,x14,[x10,#16]
    cmp x11,x9
    b.ne failed
    orr x12,x12,x13
    orr x12,x12,x14
    cbnz x12,failed
    mov w8,#'B'
    strb w8,[x28,#11]
    ldr x1,=TABLE_BASE
    ldr x2,=TABLE_END
    cmp x0,x1
    b.ls failed
    cmp x0,x2
    b.hi failed
    tst x0,#4095
    b.ne failed
    sub x8,x0,x1
    lsr x8,x8,#12
    cmp x8,#9
    b.hi failed
    add w8,w8,#'0'
    strb w8,[x28,#12]
    /* Walk the 48-bit initial idmap at 4 KiB granularity. */
    ldr x3,=TEXT_START
    ldr x4,=IMAGE_END
page:
    mov x5,x1
    mov x6,#39
level:
    lsr x7,x3,x6
    and x7,x7,#511
    ldr x8,[x5,x7,lsl #3]
    tbz x8,#0,failed
    ubfx x5,x8,#12,#36
    lsl x5,x5,#12
    cmp x6,#12
    b.eq leaf
    tbz x8,#1,block
    cmp x5,x1
    b.lo failed
    cmp x5,x0
    b.hs failed
    sub x6,x6,#9
    b level
block:
    cmp x6,#21
    b.ne failed
    and x7,x3,#0x1fffff
    add x5,x5,x7
    b check
leaf:
    tbz x8,#1,failed
check:
    cmp x5,x3
    b.ne failed
    tbz x8,#10,failed
    cmp x3,x1
    b.hs data_page
    tbz x8,#7,failed
    tbnz x8,#53,failed
    b advance
data_page:
    tbnz x8,#7,failed
    tbz x8,#53,failed
advance:
    add x3,x3,#4096
    cmp x3,x4
    b.lo page
    mov w8,#'I'
    strb w8,[x28,#13]
    mov w8,#'O'
    strb w8,[x28,#2]
    mov w8,#'K'
    strb w8,[x28,#3]
    mov w8,#'!'
    strb w8,[x28,#4]
    b go_back
copy_failed:
    mov w8,#'X'
    strb w8,[x28,#7]
failed:
    mov w8,#'E'
    strb w8,[x28,#2]
    mov w8,#'R'
    strb w8,[x28,#3]
    strb w8,[x28,#4]
go_back:
    dsb sy
    ldr w1,[x28,#24]
    ldp w2,w3,[x28,#-12]
    ldr w0,=0x82000200
    mov w4,#0
    smc #0
    /* A rejected second request cannot resume the ARM32 kernel. */
1:  wfe
    b 1b
.ltorg
