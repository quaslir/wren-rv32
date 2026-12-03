#include "wren.h"

#ifndef RAM_BYTES
#define RAM_BYTES 4096u
#endif

#ifndef BOOT_TIMEOUT
#define BOOT_TIMEOUT WREN_CLK_HZ
#endif

#define BOOT_STACK 512u
#define MAX_IMAGE  (RAM_BYTES - BOOT_STACK)

static int getc_timeout(uint32_t start, uint32_t limit)
{
    while (!(UART_STATUS & UART_RX_VALID)) {
        if (limit != 0u && (MTIME_LO - start) >= limit) {
            return -1;
        }
    }
    return (int)(UART_RXDATA & 0xFFu);
}

static uint32_t get_u32(void)
{
    uint32_t v = 0;
    for (uint32_t i = 0; i < 4u; i++) {
        v |= (uint32_t)(uint8_t)uart_getc() << (8u * i);
    }
    return v;
}

static uint32_t crc32(const volatile uint8_t *p, uint32_t n)
{
    uint32_t crc = 0xFFFFFFFFu;
    for (uint32_t i = 0; i < n; i++) {
        crc ^= p[i];
        for (uint32_t k = 0; k < 8u; k++) {
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
        }
    }
    return ~crc;
}

static void run(void)
{
    while (UART_STATUS & UART_TX_BUSY) {
    }
    __asm volatile("jr zero");
    __builtin_unreachable();
}

static void load(void)
{
    volatile uint8_t *dst = (volatile uint8_t *)0;
    uint32_t len = get_u32();
    if (len == 0u || len > MAX_IMAGE) {
        uart_puts("ERR size\r\n");
        return;
    }
    for (uint32_t i = 0; i < len; i++) {
        dst[i] = (uint8_t)uart_getc();
    }
    uint32_t crc_rx = get_u32();
    if (crc32(dst, len) != crc_rx) {
        uart_puts("ERR crc\r\n");
        return;
    }
    uart_puts("OK\r\n");
    run();
}

int main(void)
{
    uint32_t idx = 0;
    uint32_t any = 0;
#ifdef UART_SET_DIV
    UART_DIV = UART_SET_DIV;
#endif
    uart_puts("wren boot\r\n");
    uint32_t t0 = MTIME_LO;
    for (;;) {
        int c = getc_timeout(t0, any ? 0u : BOOT_TIMEOUT);
        if (c < 0) {
            uart_puts("run\r\n");
            run();
        }
        any = 1;
        if (c == "WREN"[idx]) {
            idx++;
        } else {
            idx = (c == 'W') ? 1u : 0u;
        }
        if (idx == 4u) {
            load();
            idx = 0;
        }
    }
}