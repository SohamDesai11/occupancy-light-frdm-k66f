/*
* gpio_asm.s - Pin Setup for the PIR input and the external LED
*
* GenAI Declaration - gpio_asm.s
* - Claude (Anthropic) was used to generate all code in this file
*   (entire file), including the port clock enable and the GPIO
*   setup for PTC12 (PIR input) and PTD0 (LED output).
* - Claude was used to explain the K66F registers used in this file.
* - Our group wired the hardware, tested and debugged this code on
*   the FRDM-K66F board.
*
*  Pins : PTC12 = PIR OUT (input) PTD0 = external LED (Output)
*
*
*   - arguments in r0-r3, return value in r0
*   - r0-r3 and r12 are scratch (a function may overwrite them)
*   - r4-r11 must be preserved (push/pop them if you use them)
*   - a function that calls another one with "bl" must save lr (push {lr})

*/





    .syntax unified
    .cpu cortex-m4
    .thumb
    .text


	/*/* Register addresses (K66 reference manual) */*/
    .equ SIM_SCGC5,    0x40048038   /* SIM clock gate register 5: enables the PORTx clocks */
    .equ PORTC_PCR12,  0x4004B030   /* PORTC pin control register for pin 12 (mux, pulls, irq) */
    .equ PORTD_PCR0,   0x4004C000   /* PORTD pin control register for pin 0 */
    .equ GPIOC_PDIR,   0x400FF090   /* GPIOC port data INPUT register (reads the pin levels) */
    .equ GPIOC_PDDR,   0x400FF094   /* GPIOC data DIRECTION register (1 = output, 0 = input) */
    .equ GPIOD_PSOR,   0x400FF0C4   /* GPIOD port SET output register (write 1 = drive high) */
    .equ GPIOD_PCOR,   0x400FF0C8   /* GPIOD port CLEAR output register (write 1 = drive low) */
    .equ GPIOD_PDDR,   0x400FF0D4   /* GPIOD data direction register */

/* void gpio_init(void)
 * Turns on the PORTC and PORTD clocks, makes PTC12 a GPIO input (PIR) and
 * PTD0 a GPIO output (LED, starts off). Must run first: it also enables the
 * PORTC clock that rgb_init() and pir_irq_init() rely on. */
    .global gpio_init
    .thumb_func
gpio_init:
    ldr  r0, =SIM_SCGC5
    ldr  r1, [r0]
    ldr  r2, =0x1800            /* read-modify-write so other clock bits are kept */
    orr  r1, r1, r2				/* PORTC (bit 11) + PORTD (bit 12) */
    str  r1, [r0]

    ldr  r0, =PORTC_PCR12       /* PTC12 -> GPIO (MUX = 1, bits 10:8 = 001) */
    ldr  r1, =0x100
    str  r1, [r0]

    ldr  r0, =PORTD_PCR0        /* PTD0 -> GPIO (MUX = 1); r1 still holds 0x100 */
    str  r1, [r0]

    ldr  r0, =GPIOC_PDDR        /* PTC12 = input (clear bit 12) */
    ldr  r1, [r0]
    bic  r1, r1, #(1 << 12)
    str  r1, [r0]

    ldr  r0, =GPIOD_PDDR        /* PTD0 = output (set bit 0) */
    ldr  r1, [r0]
    orr  r1, r1, #1
    str  r1, [r0]

    ldr  r0, =GPIOD_PCOR        /* LED starts off (writing 1 to PCOR drives the pin low) */
    mov  r1, #1
    str  r1, [r0]
    bx   lr

/* uint32_t pir_read(void): returns 1 if PTC12 is high, else 0 */
* Polling read of the PIR pin. Returns 1 if PTC12 is high, else 0.
    .global pir_read
    .thumb_func
pir_read:
    ldr  r0, =GPIOC_PDIR
    ldr  r0, [r0]
    ubfx r0, r0, #12, #1
    bx   lr

/* void led_on(void)  - plain GPIO LED on (no effect once PTD0 is PWM) */
    .global led_on
    .thumb_func
led_on:
    ldr  r1, =GPIOD_PSOR
    mov  r0, #1
    str  r0, [r1]
    bx   lr

/* void led_off(void) - plain GPIO LED off (no effect once PTD0 is PWM) */
    .global led_off
    .thumb_func
led_off:
    ldr  r1, =GPIOD_PCOR
    mov  r0, #1
    str  r0, [r1]
    bx   lr
