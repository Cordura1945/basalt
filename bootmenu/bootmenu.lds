ENTRY(_start)
SECTIONS
{
    . = 0;
    .text : { KEEP(*(.text.start)) *(.text*) }
    .rodata : { *(.rodata*) }
    .data : { *(.data*) }
    /* Part of the file, so that nothing has to be cleared or reserved behind it. */
    .bss : { *(.bss*) *(COMMON) . = ALIGN(4096); BYTE(0) . = ALIGN(4096); }
    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
    ASSERT(SIZEOF(.data) == 0, "no initialized data expected")
}
