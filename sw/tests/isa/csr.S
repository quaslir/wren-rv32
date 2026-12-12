/*
 * csr.S - Zicsr instructions on the implemented machine CSRs:
 * csrrw/csrrs/csrrc and the immediate forms, old-value return, WARL masking
 * (mtvec/mepc bits 1:0, implemented bits of mstatus and mie), csrrs with
 * x0 as a pure read, and forwarding into and out of CSR instructions.
 * mie stays 0 whenever mstatus.MIE is set, so no interrupt can be taken.
 */
#include "wren_test_asm.h"

    TEST_BEGIN

    csrw  mie, zero
    csrw  mstatus, zero

    /* mtvec: direct mode, bits 1:0 read as zero */
    li    a1, 0x00001237
    csrw  mtvec, a1
    csrr  a2, mtvec
    CHECK 1, a2, 0x00001234

    /* csrrw returns the old value */
    li    a1, 0x00000100
    csrrw a2, mtvec, a1
    CHECK 2, a2, 0x00001234
    csrr  a3, mtvec
    CHECK 3, a3, 0x00000100

    /* mepc: bits 1:0 read as zero */
    li    a1, 0x12345677
    csrw  mepc, a1
    csrr  a2, mepc
    CHECK 4, a2, 0x12345674

    /* mcause holds all 32 bits */
    li    a1, 0xDEADBEEF
    csrw  mcause, a1
    csrr  a2, mcause
    CHECK 5, a2, 0xDEADBEEF

    /* csrrs / csrrc on mstatus.MPIE */
    li    a1, 0x80
    csrrs a2, mstatus, a1
    CHECK 6, a2, 0
    csrr  a3, mstatus
    CHECK 7, a3, 0x80
    csrrc a2, mstatus, a1
    CHECK 8, a2, 0x80
    csrr  a3, mstatus
    CHECK 9, a3, 0

    /* only MIE and MPIE exist in mstatus (mie is 0 here) */
    li    a1, -1
    csrw  mstatus, a1
    csrr  a2, mstatus
    csrw  mstatus, zero
    CHECK 10, a2, 0x88

    /* only MTIE and MEIE exist in mie (mstatus.MIE is 0 here) */
    csrw  mie, a1
    csrr  a2, mie
    csrw  mie, zero
    CHECK 11, a2, 0x880
    csrr  a2, mie
    CHECK 12, a2, 0

    /* immediate forms */
    csrwi mcause, 0x1F
    csrr  a2, mcause
    CHECK 13, a2, 0x1F
    csrrci a2, mcause, 0x3
    CHECK 14, a2, 0x1F
    csrr  a2, mcause
    CHECK 15, a2, 0x1C
    csrrsi a2, mcause, 0x2
    CHECK 16, a2, 0x1C
    csrr  a2, mcause
    CHECK 17, a2, 0x1E
    csrrwi a2, mcause, 0
    CHECK 18, a2, 0x1E
    csrr  a2, mcause
    CHECK 19, a2, 0

    /* csrrs / csrrc with x0 and with uimm 0 only read */
    li    a1, 0x55
    csrw  mcause, a1
    csrrs a2, mcause, x0
    CHECK 20, a2, 0x55
    csrrc a2, mcause, x0
    CHECK 21, a2, 0x55
    csrrsi a2, mcause, 0
    csrrci a3, mcause, 0
    CHECK 22, a3, 0x55

    /* forwarding: ALU result into the CSR source, CSR result into the ALU */
    li    a1, 0x40
    csrw  mtvec, a1
    csrr  a2, mtvec
    addi  a3, a2, 4
    CHECK 23, a3, 0x44

    /* back-to-back CSR writes, then a read */
    csrwi mcause, 1
    csrwi mcause, 2
    csrr  a2, mcause
    CHECK 24, a2, 2

    /* read-modify-write chain on the same CSR */
    csrw  mcause, zero
    li    a1, 1
    csrrs a2, mcause, a1
    slli  a1, a1, 4
    csrrs a2, mcause, a1
    CHECK 25, a2, 1
    csrr  a2, mcause
    CHECK 26, a2, 0x11

    /* csrrw with rd == rs1 swaps */
    li    a1, 0x200
    csrw  mtvec, a1
    li    a1, 0x300
    csrrw a1, mtvec, a1
    CHECK 27, a1, 0x200
    csrr  a1, mtvec
    CHECK 28, a1, 0x300

    csrw  mtvec, zero
    csrw  mcause, zero
    csrw  mepc, zero

    TEST_END
