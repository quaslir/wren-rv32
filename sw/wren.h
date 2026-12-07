#ifndef WREN_H
#define WREN_H

#include <stdint.h>

#define WREN_IO_BASE    0x80000000u
#define WREN_DEV(n)     (WREN_IO_BASE + ((n) << 8))

#define WREN_REG32(addr) (*(volatile uint32_t *)(addr))
#define WREN_REG16(addr) (*(volatile uint16_t *)(addr))
#define WREN_REG8(addr)  (*(volatile uint8_t *)(addr))

#define GPIO_BASE  WREN_DEV(0u)
#define HEX_BASE   WREN_DEV(1u)
#define UART_BASE  WREN_DEV(2u)
#define TIMER_BASE WREN_DEV(3u)
#define IRQC_BASE  WREN_DEV(4u)

#define GPIO_IDR_ADDR     (GPIO_BASE + 0x00u)
#define GPIO_ODR_ADDR     (GPIO_BASE + 0x04u)
#define GPIO_DIR_ADDR     (GPIO_BASE + 0x08u)
#define GPIO_SET_ADDR     (GPIO_BASE + 0x10u)
#define GPIO_CLR_ADDR     (GPIO_BASE + 0x14u)
#define GPIO_IMR_ADDR     (GPIO_BASE + 0x18u)
#define GPIO_RTSR_ADDR    (GPIO_BASE + 0x1Cu)
#define GPIO_FTSR_ADDR    (GPIO_BASE + 0x20u)
#define GPIO_PR_ADDR      (GPIO_BASE + 0x24u)
#define HEX_LO_ADDR       (HEX_BASE + 0x00u)
#define HEX_HI_ADDR       (HEX_BASE + 0x04u)
#define UART_TXDATA_ADDR  (UART_BASE + 0x00u)
#define UART_STATUS_ADDR  (UART_BASE + 0x04u)
#define UART_RXDATA_ADDR  (UART_BASE + 0x08u)
#define UART_DIV_ADDR     (UART_BASE + 0x0Cu)
#define MTIME_LO_ADDR     (TIMER_BASE + 0x00u)
#define MTIME_HI_ADDR     (TIMER_BASE + 0x04u)
#define MTIMECMP_LO_ADDR  (TIMER_BASE + 0x08u)
#define MTIMECMP_HI_ADDR  (TIMER_BASE + 0x0Cu)
#define IRQC_PENDING_ADDR (IRQC_BASE + 0x00u)
#define IRQC_ENABLE_ADDR  (IRQC_BASE + 0x04u)
#define IRQC_SOFT_ADDR    (IRQC_BASE + 0x08u)

#define GPIO_IDR     WREN_REG32(GPIO_IDR_ADDR)
#define GPIO_ODR     WREN_REG32(GPIO_ODR_ADDR)
#define GPIO_DIR     WREN_REG32(GPIO_DIR_ADDR)
#define GPIO_SET     WREN_REG32(GPIO_SET_ADDR)
#define GPIO_CLR     WREN_REG32(GPIO_CLR_ADDR)
#define GPIO_IMR     WREN_REG32(GPIO_IMR_ADDR)
#define GPIO_RTSR    WREN_REG32(GPIO_RTSR_ADDR)
#define GPIO_FTSR    WREN_REG32(GPIO_FTSR_ADDR)
#define GPIO_PR      WREN_REG32(GPIO_PR_ADDR)
#define HEX_LO       WREN_REG32(HEX_LO_ADDR)
#define HEX_HI       WREN_REG32(HEX_HI_ADDR)
#define UART_TXDATA  WREN_REG32(UART_TXDATA_ADDR)
#define UART_STATUS  WREN_REG32(UART_STATUS_ADDR)
#define UART_RXDATA  WREN_REG32(UART_RXDATA_ADDR)
#define UART_DIV     WREN_REG32(UART_DIV_ADDR)
#define MTIME_LO     WREN_REG32(MTIME_LO_ADDR)
#define MTIME_HI     WREN_REG32(MTIME_HI_ADDR)
#define MTIMECMP_LO  WREN_REG32(MTIMECMP_LO_ADDR)
#define MTIMECMP_HI  WREN_REG32(MTIMECMP_HI_ADDR)
#define IRQC_PENDING WREN_REG32(IRQC_PENDING_ADDR)
#define IRQC_ENABLE  WREN_REG32(IRQC_ENABLE_ADDR)
#define IRQC_SOFT    WREN_REG32(IRQC_SOFT_ADDR)

#define LED_MASK  0x000003FFu
#define SW_SHIFT  10u
#define SW_MASK   0x000FFC00u
#define KEY1_BIT  (1u << 20)
#define EXT_SHIFT 21u
#define EXT_MASK  0xFFE00000u
#define SW_READ() ((GPIO_IDR & SW_MASK) >> SW_SHIFT)

#define IRQ_SRC_GPIO 1u
#define IRQ_SRC_UART 2u
#define IRQ_SRC_SOFT 4u

#define HEX_SEG_A  0x01u
#define HEX_SEG_B  0x02u
#define HEX_SEG_C  0x04u
#define HEX_SEG_D  0x08u
#define HEX_SEG_E  0x10u
#define HEX_SEG_F  0x20u
#define HEX_SEG_G  0x40u
#define HEX_SEG_DP 0x80u

#define UART_TX_BUSY   1u
#define UART_RX_VALID  2u
#define UART_OVERRUN   4u
#define UART_FRAME_ERR 8u
#define UART_DIV_MASK  0xFFFFu

#define WREN_CLK_HZ     40000000u
#define UART_DIV_115200 ((WREN_CLK_HZ + 57600u) / 115200u)

static inline void uart_putc(char c)
{
    while (UART_STATUS & UART_TX_BUSY) {
    }
    UART_TXDATA = (uint8_t)c;
}

static inline char uart_getc(void)
{
    while (!(UART_STATUS & UART_RX_VALID)) {
    }
    return (char)UART_RXDATA;
}

static inline uint32_t uart_puts(const char *s)
{
    uint32_t n = 0;
    while (*s) {
        uart_putc(*s++);
        n++;
    }
    return n;
}

static inline uint32_t uart_puthex(uint32_t v)
{
    for (int sh = 28; sh >= 0; sh -= 4) {
        uart_putc("0123456789ABCDEF"[(v >> sh) & 0xFu]);
    }
    return 8;
}

static inline uint32_t uart_putdec(uint32_t v)
{
    char buf[10];
    uint32_t n = 0;
    do {
        buf[n++] = (char)('0' + v % 10u);
        v /= 10u;
    } while (v);
    for (uint32_t i = n; i > 0; i--) {
        uart_putc(buf[i - 1]);
    }
    return n;
}

#endif
