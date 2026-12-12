    .section .text.start
    .globl _start
_start:
    li sp, 0x7000
    li s1, 0x80000000
    li s2, 0x80000200
    li s3, 0x80000400
    li s5, 0x00200000
    li s7, 0
    la t0, isr
    csrw mtvec, t0
    li t0, 16
    sw t0, 12(s2)
    li t0, 2
    sw t0, 4(s3)
    li t0, 0x800
    csrw mie, t0
    csrsi mstatus, 8
    li t0, 2
    sw t0, 4(s1)
loop:
    lw t3, 8(s2)
    lw t4, 0(s1)
    and t4, t4, s5
    beqz t4, loop
    csrci mstatus, 8
    lw t1, 4(s2)
    andi t1, t1, 0xE
    beqz t1, ok
    li s7, -1
ok:
    li t0, 3
    sw t0, 4(s1)
    addi a0, s7, 0
halt:
    beq x0, x0, halt

    .balign 4
isr:
    li s4, 0x80000200
    lw s6, 4(s4)
    andi s6, s6, 2
    beqz s6, isr_end
    lw s6, 8(s4)
    addi s7, s7, 1
isr_end:
    mret
