/*
 * sort.S - a small program: bubble sort of 16 signed words in memory,
 * then check order, the extreme values, and that sum and xor of the
 * elements did not change (the result is a permutation of the input).
 */
#include "wren_test_asm.h"

    .equ N, 16

    TEST_BEGIN

    /* sum and xor before sorting */
    la    a0, array
    li    a1, N
    call  checksum
    mv    s2, a0
    mv    s3, a1

    /* bubble sort, signed ascending */
    la    s0, array
1:  li    t0, 0                /* swapped */
    mv    t1, s0
    li    t2, N - 1
2:  lw    t3, 0(t1)
    lw    t4, 4(t1)
    ble   t3, t4, 3f
    sw    t4, 0(t1)
    sw    t3, 4(t1)
    li    t0, 1
3:  addi  t1, t1, 4
    addi  t2, t2, -1
    bnez  t2, 2b
    bnez  t0, 1b

    /* ascending order */
    li    gp, 1
    mv    t1, s0
    li    t2, N - 1
4:  lw    t3, 0(t1)
    lw    t4, 4(t1)
    bgt   t3, t4, .Lfail
    addi  t1, t1, 4
    addi  t2, t2, -1
    bnez  t2, 4b

    /* known positions: -2^31 -2048 -77 -3 -1 0 1 2 5 7 7 9 13 42 100 2^31-1 */
    lw    a1, 0(s0)
    CHECK 2, a1, 0x80000000
    lw    a1, 4(s0)
    CHECK 3, a1, -2048
    lw    a1, 60(s0)           /* element 15 */
    CHECK 4, a1, 0x7FFFFFFF
    lw    a1, 24(s0)           /* element 6 */
    CHECK 5, a1, 1
    lw    a1, 36(s0)           /* elements 9 and 10: the duplicate 7 */
    CHECK 6, a1, 7
    lw    a1, 40(s0)
    CHECK 7, a1, 7

    /* same multiset */
    la    a0, array
    li    a1, N
    call  checksum
    CHECK_REG 8, a0, s2
    CHECK_REG 9, a1, s3

    j     test_pass
.Lfail:
    j     test_fail

    TEST_END

    .text
/* checksum(a0 = array, a1 = n) -> a0 = sum, a1 = xor */
checksum:
    li    t0, 0
    li    t1, 0
1:  lw    t2, 0(a0)
    add   t0, t0, t2
    xor   t1, t1, t2
    addi  a0, a0, 4
    addi  a1, a1, -1
    bnez  a1, 1b
    mv    a0, t0
    mv    a1, t1
    ret

    .data
    .balign 4
array:
    .word 5, -3, 100, 0, 7, 7, -2048, 0x7FFFFFFF
    .word 42, -1, 13, 0x80000000, 9, 1, 2, -77
