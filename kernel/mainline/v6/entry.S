/* SPDX-License-Identifier: GPL-2.0-only */
.text
.global _start
_start:
    adr x28,_start
    sub x28,x28,#64             /* RAM record at entry64 - 64. */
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
    adr x27,returned
    dsb sy
    br x9
returned:
    /* Linux preserved the DTB in x21 and the MMU-on flag in x19. */
    mov w8,#'H'
    strb w8,[x28,#8]
    add w8,w19,#'0'
    strb w8,[x28,#9]
    mov x9,#0x42000000
    cmp x21,x9
    b.ne failed
    mov w8,#'D'
    strb w8,[x28,#10]
    ldr x10,=0x419a4000
    ldp x11,x12,[x10]
    ldp x13,x14,[x10,#16]
    cmp x11,x9
    b.ne failed
    orr x12,x12,x13
    orr x12,x12,x14
    cbnz x12,failed
    mov w8,#'B'
    strb w8,[x28,#11]
    cbnz x19,failed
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
