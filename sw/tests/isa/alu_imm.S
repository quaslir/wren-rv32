/*
 * alu_imm.S - register-immediate ALU instructions (I-type):
 * addi slti sltiu xori ori andi slli srli srai, with 12-bit immediate
 * sign extension (-2048 .. 2047) and the sltiu "compare with 0xFFFFFFFF" case.
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    li    a1, 0
    addi  a2, a1, -2048
    CHECK 1, a2, 0xFFFFF800
    addi  a2, a1, 2047
    CHECK 2, a2, 0x000007FF
    li    a1, 0x7FFFFFFF
    addi  a2, a1, 1
    CHECK 3, a2, 0x80000000

    li    a1, -5
    slti  a2, a1, -4
    CHECK 4, a2, 1
    slti  a2, a1, -5
    CHECK 5, a2, 0
    sltiu a2, a1, -1           /* 0xFFFFFFFB < 0xFFFFFFFF */
    CHECK 6, a2, 1
    li    a1, 0
    sltiu a2, a1, 1            /* seqz */
    CHECK 7, a2, 1
    li    a1, 1
    sltiu a2, a1, 1
    CHECK 8, a2, 0

    li    a1, 0x12345678
    xori  a2, a1, -1           /* not */
    CHECK 9, a2, 0xEDCBA987
    ori   a2, a1, 0x0F0
    CHECK 10, a2, 0x123456F8
    andi  a2, a1, 0x0FF
    CHECK 11, a2, 0x00000078
    andi  a2, a1, -16
    CHECK 12, a2, 0x12345670
    xori  a2, a1, 0x7FF
    CHECK 13, a2, 0x12345187

    li    a1, 0x80000000
    srai  a2, a1, 4
    CHECK 14, a2, 0xF8000000
    srli  a2, a1, 4
    CHECK 15, a2, 0x08000000
    slli  a2, a1, 1
    CHECK 16, a2, 0
    li    a1, 1
    slli  a2, a1, 31
    CHECK 17, a2, 0x80000000
    li    a1, -1
    srli  a2, a1, 31
    CHECK 18, a2, 1
    srai  a2, a1, 31
    CHECK 19, a2, -1
    li    a1, 0x55AA55AA
    srai  a2, a1, 0
    CHECK 20, a2, 0x55AA55AA

    addi  x0, x0, 1
    CHECK 21, x0, 0

    /* chained immediates */
    li    a1, 0
    addi  a1, a1, 100
    addi  a1, a1, -300
    addi  a1, a1, 2047
    CHECK 22, a1, 1847

    TEST_END
