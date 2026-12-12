/*
 * wren_csr.h - machine-mode CSR access for wren-rv32 (RV32I + Zicsr).
 *
 * Implemented CSRs: mstatus (MIE, MPIE), mie (MTIE, MEIE), mtvec (direct),
 * mepc, mcause and mip (MTIP, MEIP; read-only). Others read as 0.
 */
#ifndef WREN_CSR_H
#define WREN_CSR_H

#include <stdint.h>

#define MSTATUS_MIE   (1u << 3)
#define MSTATUS_MPIE  (1u << 7)
#define MIE_MTIE      (1u << 7)
#define MIE_MEIE      (1u << 11)
#define MIP_MTIP      (1u << 7)
#define MIP_MEIP      (1u << 11)

#define MCAUSE_INTERRUPT 0x80000000u
#define MCAUSE_MTI       0x80000007u  /* machine timer interrupt    */
#define MCAUSE_MEI       0x8000000Bu  /* machine external interrupt */
#define MCAUSE_ECALL_M   0x0000000Bu  /* ecall from machine mode    */

#define csr_read(csr) \
    ({ uint32_t v_; __asm__ volatile("csrr %0, " #csr : "=r"(v_)); v_; })
#define csr_write(csr, v) \
    __asm__ volatile("csrw " #csr ", %0" : : "r"((uint32_t)(v)))
#define csr_set(csr, v) \
    __asm__ volatile("csrs " #csr ", %0" : : "r"((uint32_t)(v)))
#define csr_clear(csr, v) \
    __asm__ volatile("csrc " #csr ", %0" : : "r"((uint32_t)(v)))
#define csr_swap(csr, v) \
    ({ uint32_t o_; __asm__ volatile("csrrw %0, " #csr ", %1" : "=r"(o_) : "r"((uint32_t)(v))); o_; })
#define csr_read_set(csr, v) \
    ({ uint32_t o_; __asm__ volatile("csrrs %0, " #csr ", %1" : "=r"(o_) : "r"((uint32_t)(v))); o_; })
#define csr_read_clear(csr, v) \
    ({ uint32_t o_; __asm__ volatile("csrrc %0, " #csr ", %1" : "=r"(o_) : "r"((uint32_t)(v))); o_; })

static inline void irq_global_enable(void)  { __asm__ volatile("csrsi mstatus, 8"); }
static inline void irq_global_disable(void) { __asm__ volatile("csrci mstatus, 8"); }

#endif /* WREN_CSR_H */
