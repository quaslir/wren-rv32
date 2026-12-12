/*
 * hazards.S - pipeline hazards seen by software: forwarding from MEM and WB,
 * newest-writer priority, x0 never forwarded, load-use stalls (rs1 and rs2),
 * load -> store data/address, load -> branch, load/ALU -> jalr base, and a
 * tight dependent loop.
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    /* back-to-back dependencies (MEM and WB forwarding) */
    li    a1, 1
    addi  a1, a1, 1
    addi  a1, a1, 1
    add   a2, a1, a1           /* a1 from MEM */
    add   a3, a1, a2           /* a1 from WB, a2 from MEM */
    CHECK 1, a3, 9

    /* the newest writer wins */
    li    a1, 10
    li    a1, 20
    add   a2, a1, x0
    CHECK 2, a2, 20
    li    a1, 30
    nop
    li    a1, 40
    add   a2, a1, x0
    CHECK 3, a2, 40

    /* x0 is never forwarded */
    addi  x0, x0, 7
    add   a2, x0, x0
    CHECK 4, a2, 0
    lui   x0, 0x12345
    add   a2, x0, x0
    CHECK 5, a2, 0

    /* load-use on rs1 and on rs2 */
    la    t0, data
    lw    a1, 0(t0)
    addi  a2, a1, 1
    CHECK 6, a2, 0x12
    lw    a1, 4(t0)
    add   a2, a1, a1
    CHECK 7, a2, 0x44
    lw    a1, 4(t0)
    sub   a2, x0, a1
    CHECK 8, a2, -0x22

    /* load -> store data */
    lw    a1, 8(t0)
    sw    a1, 12(t0)
    lw    a2, 12(t0)
    CHECK 9, a2, 0x33

    /* load -> store address */
    la    t1, ptr
    lw    a3, 0(t1)
    sw    a1, 0(a3)
    lw    a4, 0(a3)
    CHECK 10, a4, 0x33

    /* load -> load address (pointer chase) */
    lw    a3, 0(t1)
    lw    a4, 0(a3)
    CHECK 11, a4, 0x33

    /* load -> branch */
    li    a2, 0x11
    lw    a1, 0(t0)
    li    gp, 12
    beq   a1, a2, 1f
    j     test_fail
1:

    /* load -> jalr base */
    la    a5, jump_ptr
    lw    a6, 0(a5)
    li    gp, 13
    jalr  x0, 0(a6)
    j     test_fail
.Ljt1:

    /* ALU -> jalr base */
    la    a6, .Ljt2
    li    gp, 14
    jalr  x0, 0(a6)
    j     test_fail
.Ljt2:

    /* older load, newer ALU write to the same register */
    lw    a1, 0(t0)
    li    a1, 5
    add   a2, a1, x0
    CHECK 15, a2, 5

    /* two loads in a row, the second uses the first */
    la    t1, ptr
    lw    a3, 0(t1)
    lw    a4, 0(a3)
    addi  a4, a4, 1
    CHECK 16, a4, 0x34

    /* dependent loop: sum 1..100 */
    li    a1, 0
    li    a2, 100
2:  add   a1, a1, a2
    addi  a2, a2, -1
    bnez  a2, 2b
    CHECK 17, a1, 5050

    /* load-increment-store loop on one memory word */
    la    t2, counter
    li    a2, 25
3:  lw    a1, 0(t2)
    addi  a1, a1, 3
    sw    a1, 0(t2)
    addi  a2, a2, -1
    bnez  a2, 3b
    lw    a1, 0(t2)
    CHECK 18, a1, 75

    TEST_END

    .data
    .balign 4
data:
    .word 0x11, 0x22, 0x33, 0
ptr:
    .word slot
jump_ptr:
    .word .Ljt1
slot:
    .word 0
counter:
    .word 0
