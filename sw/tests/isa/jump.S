/*
 * jump.S - jal and jalr: link values, jalr offsets, jalr clearing bit 0,
 * jalr with rd == rs1, nested calls through the stack, and a jal whose
 * offset does not fit into a branch (> 4 KiB).
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    /* jal: rd = address of the next instruction */
    li    gp, 1
    jal   a1, 1f
.Llink1:
    j     test_fail
1:  la    a2, .Llink1
    CHECK_REG 2, a1, a2

    /* jalr with a positive offset */
    la    a3, .Ltgt2
    addi  a3, a3, -8
    li    gp, 3
    jalr  a4, 8(a3)
.Llink2:
    j     test_fail
.Ltgt2:
    la    a5, .Llink2
    CHECK_REG 4, a4, a5

    /* jalr with a negative offset */
    la    a3, .Ltgt3
    addi  a3, a3, 12
    li    gp, 5
    jalr  x0, -12(a3)
    j     test_fail
.Ltgt3:

    /* jalr clears bit 0 of the target */
    la    a3, .Ltgt4
    addi  a3, a3, 1
    li    gp, 6
    jalr  x0, 0(a3)
    j     test_fail
.Ltgt4:

    /* jalr with rd == rs1: the target uses the old value */
    la    t0, .Ltgt5
    li    gp, 7
.Ljr5:
    jalr  t0, 0(t0)
    j     test_fail
.Ltgt5:
    la    t1, .Ljr5
    addi  t1, t1, 4
    CHECK_REG 8, t0, t1

    /* jal to x0 does not write a register */
    li    gp, 9
    jal   x0, 2f
    j     test_fail
2:  CHECK 10, x0, 0

    /* nested calls: func_a saves ra on the stack and calls func_b */
    li    a0, 0
    call  func_a
    CHECK 11, a0, 111
    call  func_a
    CHECK 12, a0, 222

    /* the shadow of a jump must not execute */
    li    a3, 0
    j     3f
    addi  a3, a3, 1
    addi  a3, a3, 2
3:  CHECK 13, a3, 0

    /* jal over 1100 instructions (offset beyond the 4 KiB branch range) */
    li    gp, 14
    jal   a1, .Lfar
.Lfar_link:
    j     test_fail
    .rept 1100
    nop
    .endr
.Lfar:
    la    a2, .Lfar_link
    CHECK_REG 15, a1, a2
    /* and back again */
    li    gp, 16
    jal   x0, .Lback
.Lback_done:

    TEST_END

    .text
func_a:
    addi  sp, sp, -16
    sw    ra, 12(sp)
    addi  a0, a0, 1
    call  func_b
    addi  a0, a0, 100
    lw    ra, 12(sp)
    addi  sp, sp, 16
    ret

func_b:
    addi  a0, a0, 10
    ret

    /* far backward target, reached from check 16 */
    .rept 1100
    nop
    .endr
.Lback:
    j     .Lback_done
