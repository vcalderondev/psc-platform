/* SPDX-License-Identifier: GPL-2.0-only */
.syntax unified
.arm
.arch armv7-a
.arch_extension sec
.global _start
_start:
    mrc p15,0,r3,c1,c0,0
    tst r3,#5
    bne resume
    adr r5,saved
    stmia r5,{r0-r2,lr}
    ldr r6,=0x40008000
    ldr r7,=0xeb00468e
    str r7,[r6]
    ldr r6,=0x1000b000
    ldr r7,[r6,#0x300]
    bic r7,r7,#7
    str r7,[r6,#0x300]
    ldr r7,[r6,#0x320]
    bic r7,r7,#0x1c0
    str r7,[r6,#0x320]
    ldr r7,=0x1001
    str r7,[r6,#4]
    str r7,[r6,#0x104]
    dsb sy
    mov r0,#0
    mcr p15,0,r0,c7,c5,0
    dsb sy
    isb
    ldr r0,=0x82000200
    adr r1,entry64
    mov r3,#0
    mov r4,#1
    smc #0
reader:
    /* Decode the RAM log before the ARM32 kernel reuses its BSS. */
    adr r5,record
    ldr r6,=0x4070e08e
    mov r7,#5
1:  ldrb r8,[r5],#1
    strb r8,[r6],#1
    subs r7,r7,#1
    bne 1b
    ldr r6,=0x4070e0a4
    mov r7,#16
2:  ldrb r8,[r5],#1
    strb r8,[r6],#1
    subs r7,r7,#1
    bne 2b
    dsb sy
    adr r5,saved
    ldmia r5,{r0-r2,lr}
resume:
    b original_target
.ltorg
.balign 8
saved: .space 16
record: .ascii "V6RET----------------"
.balign 8
back: .word reader
table:
    .word header - ., 0x41000000, 64
    .word cache - ., 0x41021f80, 96
    .word head - ., 0x41866000, 0x12040
entry64: .incbin "entry.bin"
.balign 8
header: .incbin "header.bin"
cache: .incbin "cache.bin"
head: .incbin "head.bin"
