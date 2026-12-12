    /*
 * pwm_asm.s  -  PWM dimming of the external LED on PTD0 (FTM3 channel 0)
 *
 *
 * GenAI Declaration - pwm_asm.s
 * - Claude (Anthropic) was used to generate all code in this file
 *   (entire file), including the FTM3 channel 0 PWM setup on PTD0
 *   and the full/dim/off brightness routines.
 * - Claude was used to explain how the FTM registers set duty cycle.
 * - Our group tested and debugged this code on the FRDM-K66F board.
 *
 *
 *
 *
 * How the brightness works: the LED is switched on and off about 940 times
 * per second. The fraction of each period that it is ON (the duty) sets the
 * average brightness, and also the average LED power:
 *     duty 1000 = always on (full), duty 100 = on 10% of the time, duty 0 = off.
 *
 * PWM frequency = FTM clock / prescaler / period
 *               = bus clock (about 60 MHz) / 64 / 1000  =  about 940 Hz
 * (fast enough that the eye sees steady dimming, not flicker).
 *
 * The FTM3 clock gate is enabled in C (CLOCK_EnableClock(kCLOCK_Ftm3)).
 * PORTD's clock is enabled by gpio_init().
 */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .text

	.equ PORTD_PCR0,  0x4004C000    /* pin control register for PTD0 */
    .equ FTM3_SC,     0x400B9000    /* FTM3 status and control: clock source, prescaler */
    .equ FTM3_CNT,    0x400B9004    /* FTM3 counter */
    .equ FTM3_MOD,    0x400B9008    /* FTM3 modulo: the counter runs 0..MOD (sets the period) */
    .equ FTM3_C0SC,   0x400B900C    /* channel 0 status and control: PWM mode */
    .equ FTM3_C0V,    0x400B9010    /* channel 0 value: the duty (output switches at this count) */


/* void pwm_init(void): PTD0 -> FTM3_CH0, edge-aligned PWM, 940 Hz, starting at 0% duty.
   The FTM3 clock must already be enabled (done in C). */
    .global pwm_init
    .thumb_func
pwm_init:
    ldr  r0, =PORTD_PCR0         /* PTD0 mux = ALT4 (FTM3_CH0) */
    ldr  r1, =0x400
    str  r1, [r0]

    ldr  r0, =FTM3_SC            /* stop the counter while configuring */
    mov  r1, #0
    str  r1, [r0]

    ldr  r0, =FTM3_CNT           /* counter back to zero */
    mov  r1, #0
    str  r1, [r0]

    ldr  r0, =FTM3_MOD           /* period = 1000 counts (0..999) */
    ldr  r1, =999
    str  r1, [r0]

    ldr  r0, =FTM3_C0V           /* start at 0% duty */
    mov  r1, #0
    str  r1, [r0]

    ldr  r0, =FTM3_C0SC          /* edge-aligned PWM, high-true pulses */
    mov  r1, #0x28
    str  r1, [r0]

    ldr  r0, =FTM3_SC            /* system clock source, prescaler /64 */
    							/* Writing a clock source here also starts the counter*/
    mov  r1, #0x0E
    str  r1, [r0]
    bx   lr

/* void pwm_set_duty(uint32_t duty): duty 0..1000 (above 999 = always on) */
    .global pwm_set_duty
    .thumb_func
pwm_set_duty:
    ldr  r1, =FTM3_C0V
    str  r0, [r1]
    bx   lr
