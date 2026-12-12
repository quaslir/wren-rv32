#include "wren.h"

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
    uint32_t n = 0;
#ifdef UART_SET_DIV
    UART_DIV = UART_SET_DIV;
#endif
    n += uart_puts("hello from wren\r\n");
    n += uart_puts("div=");
    n += uart_putdec(UART_DIV & UART_DIV_MASK);
    n += uart_puts("\r\nfib(20)=");
    n += uart_putdec(fib(20));
    n += uart_puts("\r\nhex=0x");
    n += uart_puthex(0xC0FFEE42u);
    n += uart_puts("\r\nbye\r\n");
    return (int)n;
}