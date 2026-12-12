#include <stdint.h>

#define N_SIM 8u
#define PERIOD 900u

#ifndef HOST
#include "wren.h"
#define DONE_BIT (1u << 21)
#define REQ_BIT  (1u << 4)
#define MIP_MEIP 0x800u
#define MIP_MTIP 0x080u
#endif

static volatile uint32_t log_n;
static volatile uint32_t log_c[64];
static volatile uint32_t key_cnt, soft_cnt, ticks, bad, mode, cmp_lo;

__attribute__((noinline)) static uint32_t mix(uint32_t x)
{
    for (uint32_t i = 0; i < 8; i++)
        x = (x ^ (x >> 7)) * 0x2545F491u + i;
    return x;
}

__attribute__((noinline)) static uint32_t workload(void)
{
    uint32_t v[24], acc = 0xC0FFEEu;
    for (uint32_t r = 0; r < 40; r++) {
        for (uint32_t i = 0; i < 24; i++)
            v[i] = mix(acc + i * r);
        for (uint32_t i = 1; i < 24; i++)
            for (uint32_t j = i; j > 0 && v[j - 1] > v[j]; j--) {
                uint32_t t = v[j];
                v[j] = v[j - 1];
                v[j - 1] = t;
            }
        acc ^= v[r % 24] + (uint32_t)(int8_t)(acc >> 5) - (uint32_t)(int16_t)(acc >> 9);
    }
    return acc;
}

#ifndef HOST
static inline uint32_t csr_mip(void)
{
    uint32_t v;
    __asm__ volatile("csrr %0, mip" : "=r"(v));
    return v;
}

__attribute__((interrupt("machine"))) void irq_handler(void)
{
    uint32_t cause;
    __asm__ volatile("csrr %0, mcause" : "=r"(cause));
    uint32_t n = log_n;
    if (n < 64u)
        log_c[n] = cause;
    log_n = n + 1u;
    if (cause == 0x8000000Bu) {
        uint32_t p = IRQC_PENDING;
        if (p & IRQ_SRC_SOFT) {
            IRQC_SOFT = 0u;
            soft_cnt++;
        }
        if (p & IRQ_SRC_GPIO) {
            GPIO_PR = KEY1_BIT;
            key_cnt++;
        }
        if ((p & (IRQ_SRC_SOFT | IRQ_SRC_GPIO)) == 0u)
            bad++;
    } else if (cause == 0x80000007u) {
        ticks++;
        if (mode == 0u) {
            MTIMECMP_HI = 0xFFFFFFFFu;
            MTIMECMP_LO = 0xFFFFFFFFu;
        } else {
            cmp_lo += PERIOD;
            MTIMECMP_HI = 0xFFFFFFFFu;
            MTIMECMP_LO = cmp_lo;
            MTIMECMP_HI = 0u;
        }
    } else {
        bad++;
    }
}

static uint32_t phase_sim(void)
{
    uint32_t ok = 0, keys = 0;
    for (uint32_t i = 0; i < N_SIM; i++) {
        if (i & 1u) {
            GPIO_SET = REQ_BIT;
            for (uint32_t t = 0; t < 100000u && (GPIO_PR & KEY1_BIT) == 0u; t++)
                ;
            GPIO_CLR = REQ_BIT;
            keys++;
        } else {
            IRQC_SOFT = 1u;
        }
        MTIMECMP_HI = 0u;
        MTIMECMP_LO = 0u;
        for (uint32_t t = 0; t < 1000u && (csr_mip() & (MIP_MEIP | MIP_MTIP)) != (MIP_MEIP | MIP_MTIP); t++)
            ;
        if ((csr_mip() & (MIP_MEIP | MIP_MTIP)) != (MIP_MEIP | MIP_MTIP))
            ok |= 1u;
        uint32_t n0 = log_n;
        __asm__ volatile("csrsi mstatus, 8");
        for (uint32_t t = 0; t < 2000u && log_n < n0 + 2u; t++)
            ;
        __asm__ volatile("csrci mstatus, 8");
        if (log_n != n0 + 2u || log_c[n0] != 0x8000000Bu || log_c[n0 + 1u] != 0x80000007u)
            ok |= 2u;
    }
    if (key_cnt != keys || soft_cnt != N_SIM - keys || ticks != N_SIM)
        ok |= 4u;
    return ok;
}
#endif

int main(void)
{
    uint32_t ok = 0;
#ifndef HOST
    GPIO_PR = 0xFFFFFFFFu;
    GPIO_FTSR = KEY1_BIT;
    GPIO_IMR = KEY1_BIT;
    IRQC_SOFT = 0u;
    IRQC_ENABLE = IRQ_SRC_GPIO | IRQ_SRC_SOFT;
    __asm__ volatile("csrw mtvec, %0" : : "r"(irq_handler));
    __asm__ volatile("csrw mie, %0" : : "r"(MIP_MEIP | MIP_MTIP));
    ok = phase_sim();
    uint32_t ticks0 = ticks;
    mode = 1u;
    uint32_t start = MTIME_LO + PERIOD;
    cmp_lo = start;
    MTIMECMP_HI = 0xFFFFFFFFu;
    MTIMECMP_LO = cmp_lo;
    MTIMECMP_HI = 0u;
    GPIO_ODR = 2u;
    __asm__ volatile("csrsi mstatus, 8");
#endif
    uint32_t result = workload();
#ifndef HOST
    GPIO_ODR = 3u;
    while ((GPIO_IDR & DONE_BIT) == 0u)
        ;
    for (volatile uint32_t i = 0; i < 100u; i++)
        ;
    __asm__ volatile("csrci mstatus, 8");
    uint32_t now = MTIME_LO;
    uint32_t t2 = ticks - ticks0;
    uint32_t due = (now - start) / PERIOD + 1u;
    if (now < start)
        due = 0u;
    if (t2 + 1u < due || t2 > due)
        ok |= 8u;
    if (key_cnt != SW_READ())
        ok |= 16u;
    if (bad != 0u)
        ok |= 32u;
    if ((GPIO_PR & KEY1_BIT) != 0u)
        ok |= 64u;
#endif
    return (int)(result + (ok ? 0xBAD00000u + (ok << 8) : 0u));
}
