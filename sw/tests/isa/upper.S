/*
 * upper.S - lui and auipc: upper-immediate loads, lui+addi constant
 * building with a negative low part, and auipc pc-relative results.
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    lui   a1, 0xFFFFF
    CHECK 1, a1, 0xFFFFF000
    lui   a1, 0x80000
    CHECK 2, a1, 0x80000000
    lui   a1, 0
    CHECK 3, a1, 0
    lui   a1, 0x12345
    addi  a1, a1, 0x678
    CHECK 4, a1, 0x12345678
    lui   a1, 0x12346
    addi  a1, a1, -0x544       /* low part sign-extended: 0x12346000 - 0x544 */
    CHECK 5, a1, 0x12345ABC

    /* auipc: four consecutive instructions, compare the differences */
.Lpc1:
    auipc a2, 0
    auipc a3, 0
    auipc a4, 1                /* pc + 0x1000 */
    auipc a5, 0xFFFFF          /* pc - 0x1000 */
    sub   a6, a3, a2
    CHECK 6, a6, 4
    sub   a6, a4, a3
    CHECK 7, a6, 0x1004
    sub   a6, a5, a4
    CHECK 8, a6, -8188

    /* auipc result equals the link-time address */
    lui   a6, %hi(.Lpc1)
    addi  a6, a6, %lo(.Lpc1)
    CHECK_REG 9, a6, a2

    /* lui to x0 is discarded */
    lui   x0, 0xABCDE
    CHECK 10, x0, 0

    TEST_END
