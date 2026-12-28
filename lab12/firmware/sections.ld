OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS
{
    . = 0x00000000;
    .text : {
        *(.text.entry)
        *(.text*)
    }

    . = 0x00100000;
    .data : {
        *(.rodata*)
        *(.srodata*)
        *(.data*)
        *(.sdata*)
    }

    .bss (NOLOAD) : {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss*)
        *(.sbss*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    }

    _stack_top = 0x0010C000;
    ASSERT(__bss_end <= 0x0010A000, "DMEM overflow (8 KiB stack reserved)")
    ASSERT(SIZEOF(.text) <= 40960, "IMEM overflow")
}
