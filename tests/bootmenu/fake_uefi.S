/* Stands in for the UEFI in run_qemu.py: reports where it runs and what it got in x0. */
    .text
_start:
    b       1f
    .org    40
    .ascii  "_FVH"
1:  adr     x4, _start
    mov     x5, #0x9fc00000
    cmp     x4, x5
    b.ne    3f
    ldr     w6, [x0]            /* device tree magic, big endian */
    movz    w7, #0x0dd0
    movk    w7, #0xedfe, lsl #16
    cmp     w6, w7
    b.ne    3f
    /* The end of the image has to be there as well. */
    ldr     x6, marker
    ldr     x7, marker_copy
    cmp     x6, x7
    b.ne    3f
    adr     x1, ok
    b       2f
3:  adr     x1, bad
2:  mov     x2, #0x09000000
4:  ldrb    w3, [x1], #1
    cbz     w3, 5f
    str     w3, [x2]
    b       4b
5:  wfe
    b       5b
ok: .asciz  "FAKE-UEFI OK\n"
bad: .asciz "FAKE-UEFI BAD\n"
    .balign 8
marker: .quad 0x1122334455667788
    .org    0x7fff0
marker_copy: .quad 0x1122334455667788
    .quad   0
