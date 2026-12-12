/*
 * alu_reg.S - register-register ALU instructions (R-type):
 * add sub and or xor slt sltu sll srl sra, including overflow,
 * signed/unsigned edges, shift amounts taken from rs2[4:0], rd == rs and x0.
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    /* add / sub wrap around */
    li    a1, 0x7FFFFFFF
    li    a2, 1
    add   a3, a1, a2
    CHECK 1, a3, 0x80000000
    li    a1, -1
    li    a2, -1
    add   a3, a1, a2
    CHECK 2, a3, -2
    li    a1, 0
    li    a2, 1
    sub   a3, a1, a2
    CHECK 3, a3, -1
    li    a1, 0x80000000
    li    a2, 1
    sub   a3, a1, a2
    CHECK 4, a3, 0x7FFFFFFF

    /* logic */
    li    a1, 0xF0F0F0F0
    li    a2, 0xFF00FF00
    and   a3, a1, a2
    CHECK 5, a3, 0xF000F000
    or    a3, a1, a2
    CHECK 6, a3, 0xFFF0FFF0
    xor   a3, a1, a2
    CHECK 7, a3, 0x0FF00FF0

    /* set-less-than, signed and unsigned */
    li    a1, -1
    li    a2, 1
    slt   a3, a1, a2
    CHECK 8, a3, 1
    sltu  a3, a1, a2
    CHECK 9, a3, 0
    slt   a3, a2, a1
    CHECK 10, a3, 0
    sltu  a3, a2, a1
    CHECK 11, a3, 1
    slt   a3, a1, a1
    CHECK 12, a3, 0
    li    a1, 0x80000000
    li    a2, 0x7FFFFFFF
    slt   a3, a1, a2
    CHECK 13, a3, 1
    sltu  a3, a1, a2
    CHECK 14, a3, 0

    /* shifts use rs2[4:0] only */
    li    a1, 0x80000001
    li    a2, 33
    sll   a3, a1, a2
    CHECK 15, a3, 0x00000002
    srl   a3, a1, a2
    CHECK 16, a3, 0x40000000
    sra   a3, a1, a2
    CHECK 17, a3, 0xC0000000
    li    a2, 31
    sll   a3, a1, a2
    CHECK 18, a3, 0x80000000
    srl   a3, a1, a2
    CHECK 19, a3, 0x00000001
    sra   a3, a1, a2
    CHECK 20, a3, 0xFFFFFFFF
    li    a2, 0
    sll   a3, a1, a2
    CHECK 21, a3, 0x80000001
    sra   a3, a1, a2
    CHECK 22, a3, 0x80000001
    li    a2, -32
    srl   a3, a1, a2
    CHECK 23, a3, 0x80000001

    /* destination equal to a source */
    li    a1, 5
    add   a1, a1, a1
    CHECK 24, a1, 10
    sub   a1, a1, a1
    CHECK 25, a1, 0

    /* writes to x0 are discarded */
    li    a1, 123
    add   x0, a1, a1
    CHECK 26, x0, 0
    sub   a2, x0, a1
    CHECK 27, a2, -123

    TEST_END
