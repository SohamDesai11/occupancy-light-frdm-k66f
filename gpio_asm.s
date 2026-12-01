    .syntax unified
    .cpu cortex-m4
    .thumb
    .text

    .equ SIM_SCGC5,    0x40048038
    .equ PORTC_PCR12,  0x4004B030
    .equ PORTD_PCR0,   0x4004C000
    .equ GPIOC_PDIR,   0x400FF090
    .equ GPIOC_PDDR,   0x400FF094
    .equ GPIOD_PSOR,   0x400FF0C4
    .equ GPIOD_PCOR,   0x400FF0C8
    .equ GPIOD_PDDR,   0x400FF0D4

/* void gpio_init(void): clocks on, PTC12 input, PTD0 output (off) */
    .global gpio_init
    .thumb_func
gpio_init:
    ldr  r0, =SIM_SCGC5
    ldr  r1, [r0]
    ldr  r2, =0x1800            /* PORTC (bit 11) + PORTD (bit 12) */
    orr  r1, r1, r2
    str  r1, [r0]

    ldr  r0, =PORTC_PCR12       /* PTC12 -> GPIO (MUX = 1) */
    ldr  r1, =0x100
    str  r1, [r0]

    ldr  r0, =PORTD_PCR0        /* PTD0 -> GPIO (MUX = 1) */
    str  r1, [r0]

    ldr  r0, =GPIOC_PDDR        /* PTC12 = input */
    ldr  r1, [r0]
    bic  r1, r1, #(1 << 12)
    str  r1, [r0]

    ldr  r0, =GPIOD_PDDR        /* PTD0 = output */
    ldr  r1, [r0]
    orr  r1, r1, #1
    str  r1, [r0]

    ldr  r0, =GPIOD_PCOR        /* LED starts off */
    mov  r1, #1
    str  r1, [r0]
    bx   lr

/* uint32_t pir_read(void): returns 1 if PTC12 is high, else 0 */
    .global pir_read
    .thumb_func
pir_read:
    ldr  r0, =GPIOC_PDIR
    ldr  r0, [r0]
    ubfx r0, r0, #12, #1
    bx   lr

/* void led_on(void) */
    .global led_on
    .thumb_func
led_on:
    ldr  r1, =GPIOD_PSOR
    mov  r0, #1
    str  r0, [r1]
    bx   lr

/* void led_off(void) */
    .global led_off
    .thumb_func
led_off:
    ldr  r1, =GPIOD_PCOR
    mov  r0, #1
    str  r0, [r1]
    bx   lr
