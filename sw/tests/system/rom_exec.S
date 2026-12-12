    .section .text
    .globl rom_entry
rom_entry:
    li t6, 0x5EED
    addi t5, t6, 1
    ret
