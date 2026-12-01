    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ STATE_OCCUPIED, 1
    .equ STATE_IDLE,     2

    .equ SIM_SCGC5,    0x40048038
    .equ PORTA_PCR11,  0x4004902C
    .equ PORTC_PCR9,   0x4004B024
    .equ PORTE_PCR6,   0x4004D018
    .equ GPIOA_PSOR,   0x400FF004
    .equ GPIOA_PCOR,   0x400FF008
    .equ GPIOA_PDDR,   0x400FF014
    .equ GPIOC_PSOR,   0x400FF084
    .equ GPIOC_PCOR,   0x400FF088
    .equ GPIOC_PDDR,   0x400FF094
    .equ GPIOE_PSOR,   0x400FF104
    .equ GPIOE_PCOR,   0x400FF108
    .equ GPIOE_PDDR,   0x400FF114

    .bss
    .align 2
rgb_last:   .space 4                 /* last state shown, avoids flicker */

    .text

/* void rgb_init(void): RGB pins as GPIO outputs, all LEDs off */
    .global rgb_init
    .thumb_func
rgb_init:
    push {lr}
    ldr  r0, =SIM_SCGC5              /* clock PORTA (bit 9) + PORTE (bit 13) */
    ldr  r1, [r0]
    ldr  r2, =0x2200
    orr  r1, r1, r2
    str  r1, [r0]

    ldr  r1, =0x100                  /* mux = GPIO for all three pins */
    ldr  r0, =PORTA_PCR11
    str  r1, [r0]
    ldr  r0, =PORTC_PCR9
    str  r1, [r0]
    ldr  r0, =PORTE_PCR6
    str  r1, [r0]

    ldr  r0, =GPIOA_PDDR             /* blue = PTA11 output */
    ldr  r1, [r0]
    orr  r1, r1, #(1 << 11)
    str  r1, [r0]
    ldr  r0, =GPIOC_PDDR             /* red = PTC9 output */
    ldr  r1, [r0]
    orr  r1, r1, #(1 << 9)
    str  r1, [r0]
    ldr  r0, =GPIOE_PDDR             /* green = PTE6 output */
    ldr  r1, [r0]
    orr  r1, r1, #(1 << 6)
    str  r1, [r0]

    bl   rgb_all_off
    mov  r1, #0xFF                   /* force the first rgb_set to update */
    ldr  r0, =rgb_last
    str  r1, [r0]
    pop  {pc}

/* void rgb_all_off(void): drive all three pins high (LEDs are active-low) */
    .global rgb_all_off
    .thumb_func
rgb_all_off:
    mov  r1, #(1 << 11)
    ldr  r0, =GPIOA_PSOR
    str  r1, [r0]
    mov  r1, #(1 << 9)
    ldr  r0, =GPIOC_PSOR
    str  r1, [r0]
    mov  r1, #(1 << 6)
    ldr  r0, =GPIOE_PSOR
    str  r1, [r0]
    bx   lr

/* void rgb_set(uint32_t state): show the state's color, only on a change */
    .global rgb_set
    .thumb_func
rgb_set:
    push {r4, lr}
    ldr  r2, =rgb_last
    ldr  r3, [r2]
    cmp  r0, r3
    beq  rgb_done                    /* same state, leave the LED alone */
    str  r0, [r2]
    mov  r4, r0
    bl   rgb_all_off
    cmp  r4, #STATE_OCCUPIED
    beq  rgb_green
    cmp  r4, #STATE_IDLE
    beq  rgb_blue
    mov  r1, #(1 << 9)               /* OFF: red */
    ldr  r0, =GPIOC_PCOR
    str  r1, [r0]
    b    rgb_done
rgb_green:
    mov  r1, #(1 << 6)               /* OCCUPIED: green */
    ldr  r0, =GPIOE_PCOR
    str  r1, [r0]
    b    rgb_done
rgb_blue:
    mov  r1, #(1 << 11)              /* IDLE: blue */
    ldr  r0, =GPIOA_PCOR
    str  r1, [r0]
rgb_done:
    pop  {r4, pc}
