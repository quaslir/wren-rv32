    .section .text.start
    .globl _start
_start:
    j main

    .org 0x1000
main:
    li sp, 0x7000
    li s0, 0
    li s1, 0x80000000
    li s2, 0x80000200
    li s3, 0x40000000
    li s4, 0x00200000
    li t0, 16
    sw t0, 12(s2)
    li t0, 2
    sw t0, 4(s1)

    li a1, 0x100
    li t0, 0x11223344
    sw t0, 0(a1)
    li t0, 0x55667788
    sw t0, 4(a1)

    li s0, 1
    li a2, 0x40000100
    li t0, 0xDEADBEEF
    sw t0, 0(a2)
    sh t0, 4(a2)
    sb t0, 7(a2)
    sb t0, 1(a2)
    sw t0, -256(a2)
    lw t1, 0(a1)
    li t2, 0x11223344
    bne t1, t2, fail
    li s0, 2
    lw t1, 4(a1)
    li t2, 0x55667788
    bne t1, t2, fail

    li s0, 3
    li a3, 0
    li a4, 248
    mv a5, s3
    lui t5, 0x80000
rom_loop:
    slli t3, a3, 16
    xori t4, a3, 0x5A
    or t3, t3, t4
    or t3, t3, t5
    lw t1, 0(a5)
    bne t1, t3, fail
    addi a3, a3, 1
    addi a5, a5, 4
    blt a3, a4, rom_loop

    li s0, 4
    li a5, 0x40000000 + 4 * 0x37
    lb t1, 3(a5)
    li t2, -128
    bne t1, t2, fail
    lbu t1, 3(a5)
    li t2, 0x80
    bne t1, t2, fail
    lbu t1, 2(a5)
    li t2, 0x37
    bne t1, t2, fail
    lh t1, 2(a5)
    li t2, 0xFFFF8037
    bne t1, t2, fail
    lhu t1, 0(a5)
    li t2, 0x37 ^ 0x5A
    bne t1, t2, fail
    lb t1, 0(a5)
    li t2, 0x37 ^ 0x5A
    bne t1, t2, fail

    li s0, 5
    li t0, 0xCAFEF00D
    li a3, 0x80001100
    sw t0, 0(a3)
    li a3, 0xC0000100
    sw t0, 0(a3)
    li a3, 0x80000100
    sw t0, 0(a3)
    sh t0, 4(a3)
    sb t0, 6(a3)
    li a3, 0x8000F100
    sw t0, 0(a3)
    li a3, 0x80000F00
    sw t0, 0(a3)
    li a3, 0xFFFFF100
    sw t0, 0(a3)
    lw t1, 0(a1)
    li t2, 0x11223344
    bne t1, t2, fail
    lw t1, 4(a1)
    li t2, 0x55667788
    bne t1, t2, fail

    li s0, 6
    li a3, 0x80001100
    lw t1, 0(a3)
    bnez t1, fail
    li a3, 0xC0000100
    lw t1, 0(a3)
    bnez t1, fail
    li a3, 0x80000100
    lw t1, 0(a3)
    bnez t1, fail
    li a3, 0x80001004
    lw t1, 0(a3)
    bnez t1, fail

    li s0, 7
    li t0, 0xFFFFFFFF
    sw t0, 0x004(x0)
    sw t0, 0x008(x0)
    sw t0, 0x018(x0)
    sw t0, 0x404(x0)
    sw t0, 0x408(x0)
    sw t0, 0x20C(x0)
    sw x0, 0x308(x0)
    sw x0, 0x30C(x0)
    sb t0, 0x200(x0)
    lw t1, 4(s1)
    li t2, 2
    bne t1, t2, fail
    lw t1, 8(s1)
    bnez t1, fail
    lw t1, 0x18(s1)
    bnez t1, fail
    li a3, 0x80000400
    lw t1, 4(a3)
    bnez t1, fail
    lw t1, 8(a3)
    bnez t1, fail
    lw t1, 12(s2)
    li t2, 16
    bne t1, t2, fail
    li a3, 0x80000300
    lw t1, 8(a3)
    li t2, -1
    bne t1, t2, fail
    lw t1, 12(a3)
    bne t1, t2, fail
    lw t1, 4(s2)
    andi t1, t1, 1
    bnez t1, fail
    lw t1, 0x004(x0)
    li t2, -1
    bne t1, t2, fail
    lw t1, 0x308(x0)
    bnez t1, fail

    li s0, 8
wait_rx:
    lw t1, 4(s2)
    andi t1, t1, 2
    beqz t1, wait_rx
    lw t1, 0x208(x0)
    lbu t1, 0x208(x0)
    sw t0, 8(s2)
    sb t0, 8(s2)
    lw t1, 0x208(s3)
    li a3, 0x80001208
    lw t1, 0(a3)
    li a3, 0xC0000208
    lw t1, 0(a3)
    li a3, 0x80000308
    lw t1, 0(a3)
    lw t1, 4(s2)
    andi t1, t1, 2
    beqz t1, fail
    li s0, 9
    lbu t1, 8(s2)
    li t2, 0x5A
    bne t1, t2, fail
    lw t1, 4(s2)
    andi t1, t1, 0xE
    bnez t1, fail

    li s0, 10
    li t0, 0xAB
    sb t0, 5(s1)
    lw t1, 4(s1)
    li t2, 0xAB02
    bne t1, t2, fail
    li t0, 0xAB00
    sh t0, 0x14(s1)
    lw t1, 4(s1)
    li t2, 0x0002
    bne t1, t2, fail

    li s0, 11
    li a1, 0x100
    li t0, 0x11223344
    sw t0, 0(a1)
    li t0, 0xAB
    sb t0, 1(a1)
    li t0, 0xCDEF
    sh t0, 2(a1)
    lw t1, 0(a1)
    li t2, 0xCDEFAB44
    bne t1, t2, fail
    lbu t1, 1(a1)
    li t2, 0xAB
    bne t1, t2, fail
    lh t1, 2(a1)
    li t2, 0xFFFFCDEF
    bne t1, t2, fail

    li s0, 12
    li t6, 0
    li t5, 0
    li a3, 0x400003E0
    jalr ra, 0(a3)
    li t2, 0x5EED
    bne t6, t2, fail
    li t2, 0x5EEE
    bne t5, t2, fail

    li s0, 0
fail:
    li t0, 3
    sw t0, 4(s1)
wait_done:
    lw t1, 0(s1)
    and t1, t1, s4
    beqz t1, wait_done
    addi a0, s0, 0
halt:
    beq x0, x0, halt
