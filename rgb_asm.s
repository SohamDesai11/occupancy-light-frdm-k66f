 /*
 * GenAI Declaration - rgb_asm.s
 * - Claude (Anthropic) was used to generate all code in this file
 *   (entire file), including the onboard RGB LED routines
 *   (PTC9 red, PTE6 green, PTA11 blue) that show the system state.
 * - Our group tested and debugged this code on the FRDM-K66F board.
 *
 *
 *   OCCUPIED = green     IDLE = blue     OFF = red
 *
 * Pins: red = PTC9, green = PTE6, blue = PTA11.
 * The three LEDs are ACTIVE-LOW: driving the pin LOW turns the LED ON and
 * driving it HIGH turns it OFF. So "set" (PSOR, drive high) = off and
 * "clear" (PCOR, drive low) = on.
 */



    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ STATE_OCCUPIED, 1 /* same state numbers as occupancy_asm.s */
    .equ STATE_IDLE,     2

    .equ SIM_SCGC5,    0x40048038    /* clock gates for the ports */
    .equ PORTA_PCR11,  0x4004902C    /* blue pin control */
    .equ PORTC_PCR9,   0x4004B024    /* red pin control */
    .equ PORTE_PCR6,   0x4004D018    /* green pin control */
    .equ GPIOA_PSOR,   0x400FF004    /* PSOR: write 1 = pin high (LED OFF) */
    .equ GPIOA_PCOR,   0x400FF008    /* PCOR: write 1 = pin low  (LED ON) */
    .equ GPIOA_PDDR,   0x400FF014    /* PDDR: direction register (1 = output) */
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

* RGB pins as GPIO outputs, all LEDs off. Needs the PORTC clock, which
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

/* void rgb_all_off(void) */
/* Drives all three pins high (LEDs are active-low, so this turns them off). */
    .global rgb_all_off
    .thumb_func
rgb_all_off:
    mov  r1, #(1 << 11)      /* Blue Off */
    ldr  r0, =GPIOA_PSOR
    str  r1, [r0]
    mov  r1, #(1 << 9)
    ldr  r0, =GPIOC_PSOR	/* Red off */
    str  r1, [r0]
    mov  r1, #(1 << 6)
    ldr  r0, =GPIOE_PSOR	/* Green Off */
    str  r1, [r0]
    bx   lr


* Shows the state's colour, but only when the state changed. occ_apply calls
 * this on every main-loop pass; skipping repeats avoids pointless writes and
 * any flicker from turning the LED off and on again each pass. */
    .global rgb_set
    .thumb_func
rgb_set:
    push {r4, lr}
    ldr  r2, =rgb_last
    ldr  r3, [r2]
    cmp  r0, r3
    beq  rgb_done                    /* same state, leave the LED alone */
    str  r0, [r2]
    mov  r4, r0						/* r4 survives the bl below (r0-r3 doesn't) */
    bl   rgb_all_off
    cmp  r4, #STATE_OCCUPIED
    beq  rgb_green
    cmp  r4, #STATE_IDLE
    beq  rgb_blue
    mov  r1, #(1 << 9)               /* OFF: red PCOR drives LOW */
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
