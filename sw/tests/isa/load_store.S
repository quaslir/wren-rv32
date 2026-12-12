/*
 * load_store.S - lb lbu lh lhu lw and sb sh sw: sign/zero extension of every
 * byte and halfword lane, positive and negative offsets, byte-lane stores
 * that must leave the other bytes untouched, and store-then-load.
 * Little-endian, naturally aligned accesses only.
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    la    t0, src              /* src word 0 = 0x80FF7F01: bytes 01 7F FF 80 */

    /* byte loads */
    lb    a1, 0(t0)
    CHECK 1, a1, 0x00000001
    lb    a1, 1(t0)
    CHECK 2, a1, 0x0000007F
    lb    a1, 2(t0)
    CHECK 3, a1, 0xFFFFFFFF
    lb    a1, 3(t0)
    CHECK 4, a1, 0xFFFFFF80
    lbu   a1, 2(t0)
    CHECK 5, a1, 0x000000FF
    lbu   a1, 3(t0)
    CHECK 6, a1, 0x00000080
    lbu   a1, 1(t0)
    CHECK 7, a1, 0x0000007F

    /* halfword loads */
    lh    a1, 0(t0)
    CHECK 8, a1, 0x00007F01
    lh    a1, 2(t0)
    CHECK 9, a1, 0xFFFF80FF
    lhu   a1, 2(t0)
    CHECK 10, a1, 0x000080FF
    lhu   a1, 0(t0)
    CHECK 11, a1, 0x00007F01

    /* word loads, positive and negative offsets */
    lw    a1, 0(t0)
    CHECK 12, a1, 0x80FF7F01
    lw    a1, 4(t0)
    CHECK 13, a1, 0x12345678
    addi  t1, t0, 8
    lw    a1, -8(t1)
    CHECK 14, a1, 0x80FF7F01
    lh    a1, -2(t1)
    CHECK 15, a1, 0x00001234
    lbu   a1, -1(t1)
    CHECK 16, a1, 0x00000012
    lb    a1, 3(t1)            /* word 2 = 0xFEDCBA98, byte 3 = 0xFE */
    CHECK 17, a1, 0xFFFFFFFE

    /* byte and halfword stores only touch their lanes */
    la    t2, dst
    li    a1, 0xAABBCCDD
    sw    zero, 0(t2)
    sw    zero, 4(t2)
    sb    a1, 0(t2)
    lw    a2, 0(t2)
    CHECK 18, a2, 0x000000DD
    sb    a1, 3(t2)
    lw    a2, 0(t2)
    CHECK 19, a2, 0xDD0000DD
    sb    a1, 1(t2)
    sb    a1, 2(t2)
    lw    a2, 0(t2)
    CHECK 20, a2, 0xDDDDDDDD
    sh    a1, 4(t2)
    lw    a2, 4(t2)
    CHECK 21, a2, 0x0000CCDD
    sh    a1, 6(t2)
    lw    a2, 4(t2)
    CHECK 22, a2, 0xCCDDCCDD

    /* full word store, then narrow loads of it */
    sw    a1, 8(t2)
    lw    a2, 8(t2)
    CHECK 23, a2, 0xAABBCCDD
    lbu   a2, 9(t2)
    CHECK 24, a2, 0x000000CC
    lh    a2, 10(t2)
    CHECK 25, a2, 0xFFFFAABB
    lhu   a2, 10(t2)
    CHECK 26, a2, 0x0000AABB

    /* store with a negative offset */
    addi  t3, t2, 16
    li    a1, 0x01020304
    sw    a1, -4(t3)
    lw    a2, 12(t2)
    CHECK 27, a2, 0x01020304

    /* overwrite one byte of a word, neighbours keep their value */
    li    a1, 0x5A
    sb    a1, 13(t2)
    lw    a2, 12(t2)
    CHECK 28, a2, 0x01025A04

    /* overwrite the upper halfword */
    li    a1, 0xFFFF8001
    sh    a1, 14(t2)
    lw    a2, 12(t2)
    CHECK 29, a2, 0x80015A04
    lh    a2, 14(t2)
    CHECK 30, a2, 0xFFFF8001

    /* loads into x0 are discarded */
    lw    x0, 0(t0)
    CHECK 31, x0, 0

    TEST_END

    .data
    .balign 4
src:
    .word 0x80FF7F01
    .word 0x12345678
    .word 0xFEDCBA98
dst:
    .space 16
