#include "../wren.h"
#include <stdint.h>
#ifndef BOOT_TIMEOUT
#define BOOT_TIMEOUT WREN_CLK_HZ
#endif

#ifndef RAM_BYTES
#define RAM_BYTES 4096
#endif


static void run(void) {
while(UART_STATUS & UART_TX_BUSY) {}

__asm volatile("jr x0"); // jump on the 0 offset
__builtin_unreachable();
while(1) {}
}

static uint32_t get_u32(void) {
uint8_t offset = 0;
uint32_t result = 0;

for(uint8_t i = 0; i < 4; i++) {
    result |= ((uint32_t)(uart_getc()) << offset);
    offset += 8;
}
return result;
}
static uint32_t crc32(const volatile uint8_t* data, uint32_t len) {
    uint32_t crc = 0xFFFFFFFF;

    for(uint32_t i = 0; i < len ; i++) {
        crc ^= data[i];

        for(uint8_t i = 0; i < 8; i++) {
            if(crc & 1) {
                crc = (crc >> 1) ^ 0xEDB88320;
            } else {
                crc >>=1;
            }
        }
    }



    return ~crc;
}
static void load(void) {
    uint32_t len = get_u32();
    if(len == 0 || len > RAM_BYTES - 512) {
        uart_puts("ERR size\r\n");
        return;
    }
    volatile uint8_t * start = 0x0;

    for(uint32_t i = 0; i < len; i++) {
        start[i] = uart_getc();
    }

    uint32_t crc = get_u32();
    uint32_t expected = crc32(start, len);
    if(crc != expected) {
        uart_puts("ERR crc\r\n");
        return;
    }
    uart_puts("OK\r\n");
    run();
}


int main(void) {
    #ifdef UART_SET_DIV
    UART_DIV = UART_SET_DIV;
    #endif
uint32_t start = MTIME_LO;
uart_puts("wren boot\r\n");
while(!(UART_STATUS & UART_RX_VALID)) {
if(MTIME_LO - start >= BOOT_TIMEOUT) {
    uart_puts("run\r\n");
    run();
}
}
char c;
uint32_t idx = 0;
while(1) {
c = uart_getc();
    if(c == "WREN"[idx]) {
        idx++;
    } else if(c == 'W') {
        idx = 1;
    }
    else idx = 0;

    if(idx == 4) {
        load();
        idx = 0;
    }

}
}
