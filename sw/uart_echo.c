#include "wren.h"

int main(void)
{
    uint32_t n = 0;
    uint32_t bad = 0;
#ifdef UART_SET_DIV
    UART_DIV = UART_SET_DIV;
#endif
    uart_puts("echo\r\n");
    for (;;) {
        char c = uart_getc();
        if (UART_STATUS & (UART_OVERRUN | UART_FRAME_ERR)) {
            bad++;
        }
        uart_putc(c);
        n++;
        if (c == '.') {
            break;
        }
    }
    uart_puts("\r\nbye\r\n");
    return bad ? (int)(0xBAD00000u | bad) : (int)n;
}