ENTRY(_start)
MEMORY
{
    ROM (rx) : ORIGIN = 0x40000000, LENGTH = ROM_BYTES
}
SECTIONS
{
    .text : { *(.text.start) *(.text .text.*) } > ROM
    .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > ROM
    .data : { *(.data .data.* .sdata .sdata.*) } > ROM
    .bss : { *(.bss .bss.* .sbss .sbss.* COMMON) } > ROM
    ASSERT(SIZEOF(.data) == 0, "boot ROM: no initialized globals allowed")
    ASSERT(SIZEOF(.bss) == 0, "boot ROM: no zero-initialized globals allowed")
}
