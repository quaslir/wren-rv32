    .section .text
    .globl _start
_start:
    la    t0, table
    lw    a1, 0(t0)
    lw    a2, 4(t0)
    lbu   a3, 9(t0)
    li    t1, 0x100
    sw    a1, 0(t1)
    sw    a2, 4(t1)
    lw    a4, 0(t1)
    lw    a5, 4(t1)
    sw    zero, 0(t0)
    sb    zero, 4(t0)
    lw    a6, 0(t0)
    lw    a7, 4(t0)
    li    t2, 0x200
    lw    t3, 12(t0)
    sw    t3, 0(t2)
    lw    t3, 16(t0)
    sw    t3, 4(t2)
    li    a0, 10
    jalr  ra, 0(t2)
    add   a0, a0, a1
    add   a0, a0, a2
    add   a0, a0, a3
    add   a0, a0, a4
    add   a0, a0, a5
    add   a0, a0, a6
    add   a0, a0, a7
    add   x10, a0, x0
hang:
    beq   x0, x0, hang
    .balign 4
table:
    .word 0x11111111
    .word 0x22222222
    .word 0x5A6B7C8D
    addi  a0, a0, 5
    jalr  x0, 0(ra)
