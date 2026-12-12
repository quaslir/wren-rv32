/*
 * wren_test_asm.h - macros for self-checking assembly tests (sw/tests/isa).
 * Include from a .S file (preprocessed by gcc).
 *
 * Protocol: a0 = 0x600D on pass, otherwise the number of the failing check
 * (kept in gp). The last register write before the halt loop is a0, which
 * is what tb_cpu_prog reports. t6 is reserved as scratch for the macros.
 *
 *     TEST_BEGIN
 *     li    a1, 2
 *     add   a2, a1, a1
 *     CHECK 1, a2, 4
 *     TEST_END
 */
#ifndef WREN_TEST_ASM_H
#define WREN_TEST_ASM_H

#define TEST_PASS_CODE 0x600D

/* Entry point: stack pointer from the linker script, check number 0. */
.macro TEST_BEGIN
    .section .text.start, "ax"
    .globl _start
_start:
    la    sp, __stack_top
    li    gp, 0
.endm

/* Check n fails unless register reg equals the constant val. */
.macro CHECK n, reg, val
    li    gp, \n
    li    t6, \val
    beq   \reg, t6, .Lcheck_ok\@
    j     test_fail
.Lcheck_ok\@:
.endm

/* Check n fails unless registers ra and rb are equal. */
.macro CHECK_REG n, ra, rb
    li    gp, \n
    beq   \ra, \rb, .Lcheck_ok\@
    j     test_fail
.Lcheck_ok\@:
.endm

/* Unconditional failure of check n (for paths that must not be reached). */
.macro FAIL n
    li    gp, \n
    j     test_fail
.endm

/*
 * Pass and fail exits: result in a0, then a self-loop the testbench detects.
 * The test body falls through into test_pass. Put helper functions after
 * TEST_END (in .text) and data in .data.
 */
.macro TEST_END
test_pass:
    li    a0, TEST_PASS_CODE
    add   a0, a0, x0
.Lpass_halt\@:
    beq   x0, x0, .Lpass_halt\@
test_fail:
    addi  a0, gp, 0
    add   a0, a0, x0
.Lfail_halt\@:
    beq   x0, x0, .Lfail_halt\@
.endm

#endif /* WREN_TEST_ASM_H */
