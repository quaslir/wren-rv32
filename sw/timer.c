#include <stdint.h>

#define REG32(a) (*(volatile uint32_t *)(a))
#define REG16(a) (*(volatile uint16_t *)(a))
#define REG8(a)  (*(volatile uint8_t *)(a))

#define LED         REG32(0x80000000u)
#define MTIME_LO    REG32(0x80000010u)
#define MTIME_HI    REG32(0x80000014u)
#define MTIMECMP_LO REG32(0x80000018u)
#define MTIMECMP_HI REG32(0x8000001Cu)
#define EMPTY       REG32(0x80000020u)

#define E_RESET     (1u << 0)
#define E_COUNTS    (1u << 1)
#define E_STEP      (1u << 2)
#define E_MONOTONIC (1u << 3)
#define E_WRITE     (1u << 4)
#define E_CARRY     (1u << 5)
#define E_CMP_RW    (1u << 6)
#define E_CMP_BYTE  (1u << 7)
#define E_TIME_BYTE (1u << 8)
#define E_EMPTY     (1u << 9)
#define E_LED_SIDE  (1u << 10)
#define E_DELAY     (1u << 11)

static uint64_t read_mtime(void)
{
    uint32_t hi, lo, hi2;
    do {
        hi = MTIME_HI;
        lo = MTIME_LO;
        hi2 = MTIME_HI;
    } while (hi != hi2);
    return ((uint64_t)hi << 32) | lo;
}

static void delay_cycles(uint32_t n)
{
    uint64_t end = read_mtime() + n;
    while (read_mtime() < end)
        ;
}

int main(void)
{
    uint32_t err = 0;

#ifndef HOST
    if (MTIMECMP_LO != 0xFFFFFFFFu || MTIMECMP_HI != 0xFFFFFFFFu)
        err |= E_RESET;

    uint32_t a = MTIME_LO;
    uint32_t b = MTIME_LO;
    if (b == a)
        err |= E_COUNTS;
    if (b - a > 20u)
        err |= E_STEP;

    uint64_t prev = read_mtime();
    for (int i = 0; i < 200; i++) {
        uint64_t now = read_mtime();
        if (now <= prev)
            err |= E_MONOTONIC;
        prev = now;
    }

    MTIME_HI = 0;
    MTIME_LO = 0x1000u;
    uint32_t t = MTIME_LO;
    if (MTIME_HI != 0 || t < 0x1000u || t > 0x1000u + 20u)
        err |= E_WRITE;

    MTIME_HI = 5;
    MTIME_LO = 0xFFFFFF00u;
    for (int i = 0; i < 10000 && MTIME_LO >= 0xFFFFFF00u; i++)
        ;
    if (MTIME_HI != 6 || MTIME_LO > 0x100u)
        err |= E_CARRY;

    MTIMECMP_HI = 0x0BADCAFEu;
    MTIMECMP_LO = 0x11223344u;
    if (MTIMECMP_HI != 0x0BADCAFEu || MTIMECMP_LO != 0x11223344u)
        err |= E_CMP_RW;

    REG8(0x80000019u) = 0xABu;
    if (MTIMECMP_LO != 0x1122AB44u)
        err |= E_CMP_BYTE;
    REG16(0x8000001Au) = 0xBEEFu;
    if (MTIMECMP_LO != 0xBEEFAB44u || MTIMECMP_HI != 0x0BADCAFEu)
        err |= E_CMP_BYTE;
    REG8(0x8000001Fu) = 0x7Fu;
    if (MTIMECMP_HI != 0x7FADCAFEu)
        err |= E_CMP_BYTE;

    MTIME_LO = 0x10u;
    REG8(0x80000013u) = 0x7Fu;
    t = MTIME_LO;
    if ((t >> 24) != 0x7Fu || (t & 0x00FFFFFFu) > 0x40u)
        err |= E_TIME_BYTE;

    if (EMPTY != 0)
        err |= E_EMPTY;

    LED = 0x2A5u;
    if (LED != 0x2A5u || MTIMECMP_HI != 0x7FADCAFEu)
        err |= E_LED_SIDE;
    LED = 0;

    uint64_t t0 = read_mtime();
    delay_cycles(500);
    uint64_t dt = read_mtime() - t0;
    if (dt < 500u || dt > 600u)
        err |= E_DELAY;

    MTIMECMP_HI = 0xFFFFFFFFu;
    MTIMECMP_LO = 0xFFFFFFFFu;
    LED = err;
#endif
    return (int)err;
}
