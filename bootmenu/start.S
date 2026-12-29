/*
 * Entry of the boot menu. tools/add_bootmenu.py appends this program to the kernel Image and lets
 * the first instruction of the Image branch here. State as in the arm64 boot protocol: MMU and
 * data cache off, x0 = device tree. The code runs wherever the bootloader has put the kernel.
 */
    .section .text.start, "ax"
    .globl _start
_start:
    b       1f
    .balign 8
    /* Filled in by tools/add_bootmenu.py, offsets are relative to _start. */
    .ascii  "BASALTBM"
    .globl  info
info:
    .quad   0                   /* kernel_entry: original target of the kernel's first branch */
    .quad   0                   /* uefi_offset */
    .quad   0                   /* uefi_size */

1:  mov     x19, x0
    mov     x20, x1
    mov     x21, x2
    mov     x22, x3
    adrp    x9, stack_top
    add     x9, x9, :lo12:stack_top
    mov     x23, sp
    mov     sp, x9

    mov     x0, x19
    bl      menu_main           /* 0: Basalt, 1: Windows */
    adr     x10, _start
    adr     x11, info
    cbnz    w0, boot_uefi

    ldr     x9, [x11]
    add     x9, x10, x9
    mov     sp, x23
    mov     x0, x19
    mov     x1, x20
    mov     x2, x21
    mov     x3, x22
    br      x9

boot_uefi:
    ldp     x12, x13, [x11, #8]
    add     x12, x10, x12       /* source */
    movz    x14, #0x9fc0, lsl #16   /* UEFI_BASE, checked by tools/add_bootmenu.py */

    /* Remove old cache lines of the target, they could hide the copy later. */
    mrs     x9, ctr_el0
    ubfx    x9, x9, #16, #4
    mov     x15, #4
    lsl     x15, x15, x9
    mov     x16, x14
    add     x17, x14, x13
2:  dc      civac, x16
    add     x16, x16, x15
    cmp     x16, x17
    b.lo    2b
    dsb     sy

    mov     x16, x14
3:  ldp     x1, x2, [x12], #16
    stp     x1, x2, [x16], #16
    cmp     x16, x17
    b.lo    3b
    dsb     sy
    ic      iallu
    dsb     sy
    isb

    mov     x0, x19
    mov     x1, x14
    mov     x2, xzr
    mov     x3, xzr
    br      x14

    .section .bss.stack, "aw", %nobits
    .balign 16
    .skip   0x4000
stack_top:
