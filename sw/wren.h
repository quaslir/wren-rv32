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

#define LED_ADDR         (GPIO_BASE + 0x00u)
#define SW_ADDR          (GPIO_BASE + 0x04u)
#define HEX_ADDR         (HEX_BASE + 0x00u)
#define MTIME_LO_ADDR    (TIMER_BASE + 0x00u)
#define MTIME_HI_ADDR    (TIMER_BASE + 0x04u)
#define MTIMECMP_LO_ADDR (TIMER_BASE + 0x08u)
#define MTIMECMP_HI_ADDR (TIMER_BASE + 0x0Cu)
#define IRQ_ADDR         (IRQC_BASE + 0x00u)

#define LED         WREN_REG32(LED_ADDR)
#define SW          WREN_REG32(SW_ADDR)
#define HEX         WREN_REG32(HEX_ADDR)
#define MTIME_LO    WREN_REG32(MTIME_LO_ADDR)
#define MTIME_HI    WREN_REG32(MTIME_HI_ADDR)
#define MTIMECMP_LO WREN_REG32(MTIMECMP_LO_ADDR)
#define MTIMECMP_HI WREN_REG32(MTIMECMP_HI_ADDR)
#define IRQ         WREN_REG32(IRQ_ADDR)

#define LED_MASK  0x3FFu
#define SW_MASK   0x3FFu
#define HEX_MASK  0xFFFFFFu
#define IRQ_CLEAR 1u
#define IRQ_SET   2u

#endif