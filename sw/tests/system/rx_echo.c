#include <stdint.h>

#define TEXT "Hello, wren-rv32! RX irq echo 0123456789 ~{|}"

#ifndef HOST
#include "wren.h"
#define DONE_BIT (1u << 21)
#endif

static volatile uint32_t n_rx, sum, bad, spurious;

__attribute__((noinline)) static uint32_t mix(uint32_t x)
{
    for (uint32_t i = 0; i < 6; i++)
        x = (x << 5) ^ (x >> 3) ^ (x * 0x9E3779B1u) ^ i;
    return x;
}

__attribute__((noinline)) static uint32_t workload(void)
{
    uint32_t acc = 0x1234u;
    for (uint32_t r = 0; r < 300; r++) {
        int8_t b = (int8_t)acc;
        acc = mix(acc + r) + (uint32_t)(int32_t)b;
    }
    return acc;
}

#ifndef HOST
__attribute__((interrupt("machine"))) void irq_handler(void)
{
    uint32_t cause;
    __asm__ volatile("csrr %0, mcause" : "=r"(cause));
    if (cause != 0x8000000Bu)
        bad++;
    if ((IRQC_PENDING & IRQ_SRC_UART) == 0u)
        spurious++;
    while (UART_STATUS & UART_RX_VALID) {
        uint32_t c = UART_RXDATA;
        while (UART_STATUS & UART_TX_BUSY)
            ;
        UART_TXDATA = c;
        n_rx++;
        sum = sum * 31u + c;
    }
}
#endif

int main(void)
{
    uint32_t ok = 1;
#ifndef HOST
    UART_DIV = 16u;
    IRQC_ENABLE = IRQ_SRC_UART;
    __asm__ volatile("csrw mtvec, %0" : : "r"(irq_handler));
    __asm__ volatile("csrw mie, %0" : : "r"(0x800u));
    __asm__ volatile("csrsi mstatus, 8");
    GPIO_ODR = 2u;
#endif
    uint32_t result = workload();
#ifndef HOST
    while ((GPIO_IDR & DONE_BIT) == 0u)
        ;
    __asm__ volatile("csrci mstatus, 8");
    uint32_t exp_sum = 0, len = 0;
    for (const char *p = TEXT; *p; p++) {
        exp_sum = exp_sum * 31u + (uint8_t)*p;
        len++;
    }
    if (n_rx != len || sum != exp_sum || bad != 0u || spurious != 0u || (UART_STATUS & (UART_OVERRUN | UART_FRAME_ERR)))
        ok = 0;
    GPIO_ODR = 3u;
#endif
    return (int)(result + (ok ? 0u : 0xBAD00000u));
}
