    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ PORTC_PCR12,  0x4004B030
    .equ PORTC_ISFR,   0x4004B0A0
    .equ GPIOC_PDIR,   0x400FF090
    .equ PIT_CVAL1,    0x40037114    /* PIT channel 1 current value (stopwatch) */

    .bss
    .align 2
pir_level:   .space 4                /* latest PIR level (0/1), set by the ISR */
pir_edges:   .space 4                /* number of real PIR edges seen */
pir_stamp:   .space 4                /* stopwatch value at the last rising edge */
pir_pending: .space 4                /* 1 = rising edge not yet measured */

    .text

/* void pir_irq_init(void): PTC12 as GPIO with an interrupt on either edge.
   Call before enabling PORTC_IRQn in the NVIC. */
    .global pir_irq_init
    .thumb_func
pir_irq_init:
    ldr  r0, =PORTC_PCR12
    ldr  r1, =0xB0100                /* MUX = GPIO, IRQC = 0xB (either edge) */
    str  r1, [r0]

    ldr  r0, =PORTC_ISFR             /* clear any stale flag (write 1) */
    mov  r1, #(1 << 12)
    str  r1, [r0]

    ldr  r0, =GPIOC_PDIR             /* starting level, in case PIR is already high */
    ldr  r0, [r0]
    ubfx r0, r0, #12, #1
    ldr  r1, =pir_level
    str  r0, [r1]

    mov  r0, #0                      /* clear the counters */
    ldr  r1, =pir_edges
    str  r0, [r1]
    ldr  r1, =pir_pending
    str  r0, [r1]
    bx   lr

/* void PORTC_IRQHandler(void): PIR edge. Timestamp first, then clear the flag,
   read the pin, and count/timestamp only real level changes. */
    .global PORTC_IRQHandler
    .thumb_func
PORTC_IRQHandler:
    ldr  r3, =PIT_CVAL1
    ldr  r3, [r3]                    /* stopwatch right at the interrupt */

    ldr  r0, =PORTC_ISFR
    mov  r1, #(1 << 12)
    str  r1, [r0]                    /* clear the PTC12 interrupt flag */
    dsb

    ldr  r0, =GPIOC_PDIR
    ldr  r0, [r0]
    ubfx r0, r0, #12, #1             /* PIR level now */
    ldr  r1, =pir_level
    ldr  r2, [r1]                    /* previous level */
    str  r0, [r1]
    cmp  r0, r2
    beq  irq_done                    /* same level: glitch, ignore */

    ldr  r1, =pir_edges              /* count the real edge */
    ldr  r2, [r1]
    add  r2, r2, #1
    str  r2, [r1]

    cmp  r0, #1
    bne  irq_done                    /* falling edge: nothing to time */
    ldr  r1, =pir_stamp              /* rising edge: save the timestamp */
    str  r3, [r1]
    mov  r2, #1
    ldr  r1, =pir_pending
    str  r2, [r1]
irq_done:
    bx   lr

/* uint32_t pir_level_get(void): latest PIR level from the interrupt */
    .global pir_level_get
    .thumb_func
pir_level_get:
    ldr  r0, =pir_level
    ldr  r0, [r0]
    bx   lr

/* uint32_t pir_edges_get(void): real PIR edges counted since startup */
    .global pir_edges_get
    .thumb_func
pir_edges_get:
    ldr  r0, =pir_edges
    ldr  r0, [r0]
    bx   lr

/* uint32_t pir_pending_get(void): 1 if a rising edge is waiting to be measured */
    .global pir_pending_get
    .thumb_func
pir_pending_get:
    ldr  r0, =pir_pending
    ldr  r0, [r0]
    bx   lr

/* uint32_t pir_stamp_take(void): returns the stopwatch value at the last rising
   edge and clears the pending flag */
    .global pir_stamp_take
    .thumb_func
pir_stamp_take:
    ldr  r1, =pir_pending
    mov  r2, #0
    str  r2, [r1]
    ldr  r1, =pir_stamp
    ldr  r0, [r1]
    bx   lr
