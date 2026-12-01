    .syntax unified
    .cpu cortex-m4
    .thumb
    .text

    .equ PORTD_PCR0,  0x4004C000
    .equ FTM3_SC,     0x400B9000
    .equ FTM3_CNT,    0x400B9004
    .equ FTM3_MOD,    0x400B9008
    .equ FTM3_C0SC,   0x400B900C
    .equ FTM3_C0V,    0x400B9010

/* void pwm_init(void): PTD0 -> FTM3_CH0, edge-aligned PWM, ~1 kHz, 0% duty.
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
