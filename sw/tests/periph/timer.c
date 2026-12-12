#include <stdint.h>

#define REG32(a) (*(volatile uint32_t *)(a))
#define REG16(a) (*(volatile uint16_t *)(a))
#define REG8(a)  (*(volatile uint8_t *)(a))

#define LED         REG32(0x80000004u)
#define MTIME_LO    REG32(0x80000300u)
#define MTIME_HI    REG32(0x80000304u)
#define MTIMECMP_LO REG32(0x80000308u)
#define MTIMECMP_HI REG32(0x8000030Cu)
#define EMPTY       REG32(0x80000310u)
#define EMPTY_DEV   REG32(0x80000500u)

#define csr_read(csr) ({ uint32_t v_; __asm__ volatile("csrr %0, " #csr : "=r"(v_)); v_; })
#define csr_write(csr, v) __asm__ volatile("csrw " #csr ", %0" : : "r"(v))
#define csr_set(csr, v)   __asm__ volatile("csrs " #csr ", %0" : : "r"(v))
#define csr_clear(csr, v) __asm__ volatile("csrc " #csr ", %0" : : "r"(v))

#define MSTATUS_MIE (1u << 3)
#define MIE_MTIE    (1u << 7)
#define MIP_MTIP    (1u << 7)
#define CAUSE_TIMER 0x80000007u

#define PERIOD      400u
#define TICKS       10u
#define MAX_LATENCY 80u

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
#define E_MIP       (1u << 12)
#define E_MASKED    (1u << 13)
#define E_TICKS     (1u << 14)
#define E_CAUSE     (1u << 15)
#define E_LATENCY   (1u << 16)
#define E_RATE      (1u << 17)
#define E_STOP      (1u << 18)

static volatile uint32_t ticks;
static volatile uint32_t bad_cause;
static volatile uint32_t max_latency;
static volatile uint64_t deadline;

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

static void set_mtimecmp(uint64_t t)
{
    MTIMECMP_LO = 0xFFFFFFFFu;
    MTIMECMP_HI = (uint32_t)(t >> 32);
    MTIMECMP_LO = (uint32_t)t;
}

static int mtip_becomes(uint32_t want)
{
    for (int i = 0; i < 16; i++)
        if (((csr_read(mip) & MIP_MTIP) != 0) == want)
            return 1;
    return 0;
}

static void delay_cycles(uint32_t n)
{
    uint64_t end = read_mtime() + n;
    while (read_mtime() < end)
        ;
}

__attribute__((interrupt("machine"))) void trap_handler(void)
{
    uint64_t now = read_mtime();
    if (csr_read(mcause) != CAUSE_TIMER) {
        bad_cause++;
        set_mtimecmp(~(uint64_t)0);
        return;
    }
    uint32_t late = (uint32_t)(now - deadline);
    if (late > max_latency)
        max_latency = late;
    ticks++;
    if (ticks < TICKS) {
        deadline += PERIOD;
        set_mtimecmp(deadline);
    } else {
        set_mtimecmp(~(uint64_t)0);
    }
}

static uint32_t polled_tests(void)
{
    uint32_t err = 0;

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

    REG8(0x80000309u) = 0xABu;
    if (MTIMECMP_LO != 0x1122AB44u)
        err |= E_CMP_BYTE;
    REG16(0x8000030Au) = 0xBEEFu;
    if (MTIMECMP_LO != 0xBEEFAB44u || MTIMECMP_HI != 0x0BADCAFEu)
        err |= E_CMP_BYTE;
    REG8(0x8000030Fu) = 0x7Fu;
    if (MTIMECMP_HI != 0x7FADCAFEu)
        err |= E_CMP_BYTE;

    MTIME_LO = 0x10u;
    REG8(0x80000303u) = 0x7Fu;
    t = MTIME_LO;
    if ((t >> 24) != 0x7Fu || (t & 0x00FFFFFFu) > 0x40u)
        err |= E_TIME_BYTE;

    if (EMPTY != 0 || EMPTY_DEV != 0)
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

    set_mtimecmp(~(uint64_t)0);
    return err;
}

static uint32_t interrupt_tests(void)
{
    uint32_t err = 0;

    csr_write(mtvec, (uint32_t)trap_handler);

    set_mtimecmp(read_mtime() - 1u);
    if (!mtip_becomes(1))
        err |= E_MIP;
    set_mtimecmp(~(uint64_t)0);
    if (!mtip_becomes(0))
        err |= E_MIP;

    set_mtimecmp(read_mtime());
    csr_set(mstatus, MSTATUS_MIE);
    delay_cycles(200);
    if (ticks != 0)
        err |= E_MASKED;
    csr_clear(mstatus, MSTATUS_MIE);
    csr_set(mie, MIE_MTIE);
    delay_cycles(200);
    if (ticks != 0)
        err |= E_MASKED;
    csr_clear(mie, MIE_MTIE);
    set_mtimecmp(~(uint64_t)0);

    uint64_t start = read_mtime() + PERIOD;
    deadline = start;
    set_mtimecmp(start);
    csr_set(mie, MIE_MTIE);
    csr_set(mstatus, MSTATUS_MIE);

    uint64_t timeout = start + (uint64_t)PERIOD * (TICKS + 4u);
    uint32_t work = 0;
    while (ticks < TICKS && read_mtime() < timeout)
        work = work * 33u + ticks;
    uint64_t end = read_mtime();

    delay_cycles(3u * PERIOD);
    csr_clear(mstatus, MSTATUS_MIE);
    csr_clear(mie, MIE_MTIE);

    if (ticks != TICKS)
        err |= E_TICKS;
    if (bad_cause != 0)
        err |= E_CAUSE;
    if (max_latency > MAX_LATENCY)
        err |= E_LATENCY;
    uint64_t span = end - start;
    if (span < (uint64_t)PERIOD * (TICKS - 1u) || span > (uint64_t)PERIOD * (TICKS - 1u) + 2u * MAX_LATENCY)
        err |= E_RATE;
    if (MTIMECMP_LO != 0xFFFFFFFFu || MTIMECMP_HI != 0xFFFFFFFFu)
        err |= E_STOP;
    if (work == 0xFFFFFFFFu)
        err |= E_STOP;
    return err;
}

int main(void)
{
    uint32_t err = polled_tests();
    err |= interrupt_tests();
    LED = err;
    return (int)err;
}