/*
 * branch.S - conditional branches: beq bne blt bge bltu bgeu, each taken and
 * not taken, signed vs unsigned edges, x0 operands, a backward loop and the
 * branch shadow (instructions after a taken branch must not execute).
 */
#include "wren_test_asm.h"

/* Check n fails unless "op a, b" is taken. */
.macro BR_TAKEN n, op, a, b
    li    gp, \n
    li    a1, \a
    li    a2, \b
    \op   a1, a2, .Ltaken\@
    j     test_fail
.Ltaken\@:
.endm

/* Check n fails if "op a, b" is taken. */
.macro BR_NOT n, op, a, b
    li    gp, \n
    li    a1, \a
    li    a2, \b
    \op   a1, a2, .Lwrong\@
    j     .Lright\@
.Lwrong\@:
    j     test_fail
.Lright\@:
.endm

    TEST_BEGIN

    BR_TAKEN 1,  beq,  5, 5
    BR_TAKEN 2,  beq,  -1, -1
    BR_NOT   3,  beq,  5, 6
    BR_NOT   4,  beq,  0, 0x80000000

    BR_TAKEN 5,  bne,  0, 1
    BR_TAKEN 6,  bne,  0x80000000, 0
    BR_NOT   7,  bne,  7, 7

    BR_TAKEN 8,  blt,  -1, 0
    BR_TAKEN 9,  blt,  0x80000000, 0x7FFFFFFF
    BR_NOT   10, blt,  0, -1
    BR_NOT   11, blt,  3, 3

    BR_TAKEN 12, bge,  0, -1
    BR_TAKEN 13, bge,  3, 3
    BR_TAKEN 14, bge,  0x7FFFFFFF, 0x80000000
    BR_NOT   15, bge,  -1, 0

    BR_TAKEN 16, bltu, 0, -1
    BR_TAKEN 17, bltu, 0x7FFFFFFF, 0x80000000
    BR_NOT   18, bltu, -1, 0
    BR_NOT   19, bltu, 3, 3

    BR_TAKEN 20, bgeu, -1, 0
    BR_TAKEN 21, bgeu, 3, 3
    BR_NOT   22, bgeu, 0, -1

    /* x0 operands */
    li    gp, 23
    beq   x0, x0, 1f
    j     test_fail
1:  li    gp, 24
    bne   x0, x0, test_fail_far1
    li    gp, 25
    li    a1, -1
    blt   x0, a1, test_fail_far1      /* 0 < -1 is false (signed) */
    li    gp, 26
    bltu  x0, a1, 2f                  /* 0 < 0xFFFFFFFF (unsigned) */
    j     test_fail
2:

    /* backward loop: count to 10 */
    li    a1, 0
    li    a2, 10
3:  addi  a1, a1, 1
    bne   a1, a2, 3b
    CHECK 27, a1, 10

    /* branch shadow: the two addi after the taken branch must be squashed */
    li    a3, 0
    beq   x0, x0, 4f
    addi  a3, a3, 1
    addi  a3, a3, 2
4:  CHECK 28, a3, 0

    /* not-taken branch: the following instruction executes normally */
    li    a3, 0
    bne   x0, x0, 5f
    addi  a3, a3, 7
5:  CHECK 29, a3, 7

    /* branch on a value produced by the instruction right before it */
    li    a1, 41
    addi  a1, a1, 1
    li    a2, 42
    li    gp, 30
    bne   a1, a2, test_fail_far1

    j     test_pass

test_fail_far1:
    j     test_fail

    TEST_END
