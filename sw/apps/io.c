#include "wren.h"

#define UNMAPPED WREN_REG32(WREN_IO_BASE + 0x500u)
#define OUT_MASK (LED_MASK | EXT_MASK)

static uint32_t fib(uint32_t n)
{
    uint32_t a = 0;
    uint32_t b = 1;
    while (n--) {
        uint32_t t = a + b;
        a = b;
        b = t;
    }
    return a;
}

int main(void)
{
    GPIO_DIR = OUT_MASK;
    WREN_REG8(GPIO_SET_ADDR + 1u) = 0x02u;
    for (;;) {
        uint32_t s = SW_READ();
        uint32_t n = s & 0x1Fu;
        uint32_t want = (fib(n) << EXT_SHIFT) | (s & 0x1FFu);

        GPIO_CLR = (EXT_MASK | 0x1FFu) & ~want;
        GPIO_SET = want;

        if (UNMAPPED != 0u) {
            GPIO_ODR = 0xFFFFFFFFu;
        }
    }
}
