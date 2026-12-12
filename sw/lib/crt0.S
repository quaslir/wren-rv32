/*
 * crt0.S - C runtime start-up for wren-rv32 test programs.
 *
 * Sets the stack pointer, clears .bss, calls main() and leaves its return
 * value in a0 (the add makes it the last register write, which tb_cpu_prog
 * reports), then halts in a self-loop.
 */
    .section .text.start, "ax"
    .globl _start
    .type  _start, @function
_start:
    la    sp, __stack_top
    la    t0, __bss_start
    la    t1, __bss_end
1:  bgeu  t0, t1, 2f
    sw    zero, 0(t0)
    addi  t0, t0, 4
    j     1b
2:  call  main
    add   a0, a0, x0
3:  beq   x0, x0, 3b
    .size _start, . - _start
