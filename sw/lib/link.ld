/*
 * link.ld - unified-memory layout for wren-rv32 programs.
 *
 * Code and data start at address 0 (the reset vector of tb_cpu_prog); the
 * stack grows down from the top of RAM. Pass the RAM size in bytes with
 *     -Wl,--defsym=__ram_size=<bytes>
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

PROVIDE(__ram_size   = 0x8000);
PROVIDE(__stack_size = 0x200);

SECTIONS
{
    . = 0;
    .text : {
        KEEP(*(.text.start))
        *(.text .text.*)
    }
    .rodata : ALIGN(4) {
        *(.rodata .rodata.* .srodata .srodata.*)
    }
    .data : ALIGN(4) {
        *(.data .data.* .sdata .sdata.*)
    }
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    }
    _end = .;
    __stack_top = __ram_size;

    ASSERT(_end + __stack_size <= __ram_size, "program and stack do not fit into RAM (increase MEM_WORDS)")

    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}
