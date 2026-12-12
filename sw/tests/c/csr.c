/*
 * csr.c - the wren_csr.h accessors from C: read/write/set/clear/swap on the
 * implemented machine CSRs and their WARL behaviour. Interrupt enables in
 * mie stay 0 while mstatus.MIE is touched, so no trap is taken.
 *
 * wren-test: no-host
 */
#include "wren_test.h"
#include "wren_csr.h"

int main(void)
{
    csr_write(mie, 0);
    csr_write(mstatus, 0);

    csr_write(mtvec, 0x00002003u);
    CHECK_EQ(csr_read(mtvec), 0x00002000u);
    CHECK_EQ(csr_swap(mtvec, 0x400u), 0x00002000u);
    CHECK_EQ(csr_read(mtvec), 0x400u);

    csr_write(mepc, 0xFFFFFFFFu);
    CHECK_EQ(csr_read(mepc), 0xFFFFFFFCu);

    csr_write(mcause, MCAUSE_MEI);
    CHECK_EQ(csr_read(mcause), MCAUSE_MEI);
    CHECK(csr_read(mcause) & MCAUSE_INTERRUPT);

    csr_set(mstatus, MSTATUS_MPIE);
    CHECK_EQ(csr_read(mstatus), MSTATUS_MPIE);
    CHECK_EQ(csr_read_set(mstatus, MSTATUS_MIE), MSTATUS_MPIE);
    CHECK_EQ(csr_read_clear(mstatus, MSTATUS_MIE | MSTATUS_MPIE), MSTATUS_MIE | MSTATUS_MPIE);
    CHECK_EQ(csr_read(mstatus), 0u);

    irq_global_enable();
    CHECK_EQ(csr_read(mstatus) & MSTATUS_MIE, MSTATUS_MIE);
    irq_global_disable();
    CHECK_EQ(csr_read(mstatus) & MSTATUS_MIE, 0u);

    csr_set(mie, MIE_MTIE | MIE_MEIE | 0x8u);
    CHECK_EQ(csr_read(mie), MIE_MTIE | MIE_MEIE);
    csr_clear(mie, MIE_MTIE);
    CHECK_EQ(csr_read(mie), MIE_MEIE);
    csr_write(mie, 0);
    CHECK_EQ(csr_read(mie), 0u);

    /* CSR values flow through ordinary C code */
    uint32_t acc = 0;
    for (uint32_t i = 1; i <= 8; i++) {
        csr_write(mcause, i * 0x11u);
        acc += csr_read(mcause);
    }
    CHECK_EQ(acc, 0x11u * 36u);

    csr_write(mtvec, 0);
    csr_write(mepc, 0);
    csr_write(mcause, 0);
    TEST_PASS();
}
