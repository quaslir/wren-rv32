.section .text.start, "ax"
    .globl _start
_start:
    li   sp, BOOT_STACK_TOP
    call main
halt:
    beq  x0, x0, halt