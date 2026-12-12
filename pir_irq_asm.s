/*
 * pir_irq_asm.s  -  PIR edge interrupt (PTC12) with a latency timestamp
 * GenAI Declaration - pir_irq_asm.s
 * - Claude (Anthropic) was used to generate all code in this file
 *   (entire file), including the PTC12 edge-interrupt setup, NVIC
 *   enable, and the PORTC_IRQHandler in assembly.
 * - Claude was used to explain the interrupt flow from PORTC to NVIC.
 * - Our group tested and debugged this code on the FRDM-K66F board.
 *
 *
 * PTC12 is configured to interrupt on BOTH edges. The handler runs every time
 * the PIR output changes, so the main loop no longer has to poll the pin.
 *
 * What the handler does:
 *   1. reads the PIT channel 1 stopwatch immediately (for the latency number)
 *   2. clears the pin's interrupt flag
 *   3. reads the pin and stores the new level in pir_level
 *   4. ignores the interrupt if the level did not really change (a glitch)
 *   5. counts the real edge; on a RISING edge, saves the timestamp and sets
 *      the pending flag so the main loop can measure edge-to-LED latency
 *
 * Interrupt rules used here: on entry the hardware already pushes r0-r3, r12,
 * lr, pc and xpsr, so a handler that only uses r0-r3 needs no push/pop and can
 * return with a plain "bx lr". The handler's name must be exactly
 * PORTC_IRQHandler because that is the symbol in the vector table.
 */



    .syntax unified
    .cpu cortex-m4
    .thumb

	.equ PORTC_PCR12,  0x4004B030    /* PTC12 pin control (mux and interrupt mode) */
    .equ PORTC_ISFR,   0x4004B0A0    /* PORTC interrupt status flags (write 1 to clear a flag) */
    .equ GPIOC_PDIR,   0x400FF090    /* GPIOC input register */
    .equ PIT_CVAL1,    0x40037114    /* PIT channel 1 current value (the stopwatch, counts DOWN) */

    .bss
    .align 2
pir_level:   .space 4                /* latest PIR level (0/1), set by the ISR */
pir_edges:   .space 4                /* number of real PIR edges seen */
pir_stamp:   .space 4                /* stopwatch value at the last rising edge */
pir_pending: .space 4                /* 1 = rising edge not yet measured */

    .text

/* void pir_irq_init(void): PTC12 as GPIO with an interrupt on either edge.
* PTC12 as GPIO with an interrupt on either edge. The C code calls this
 * BEFORE enabling PORTC_IRQn in the NVIC, so no interrupt can arrive while the
 * variables are still being set up. */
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

 * Runs on every PTC12 edge. The timestamp is taken first, so the latency
 * measurement starts as close to the real edge as possible. */
    .global PORTC_IRQHandler
    .thumb_func
PORTC_IRQHandler:
    ldr  r3, =PIT_CVAL1
    ldr  r3, [r3]                    /* r3 = stopwatch value right at the interrupt */

    ldr  r0, =PORTC_ISFR
    mov  r1, #(1 << 12)
    str  r1, [r0]                    /* clear the PTC12 interrupt flag */
    dsb								/* make sure the clear finished before we return,
                                        otherwise the interrupt can fire a second time */

    ldr  r0, =GPIOC_PDIR
    ldr  r0, [r0]
    ubfx r0, r0, #12, #1             /* r0 = PIR level now */
    ldr  r1, =pir_level
    ldr  r2, [r1]                    /* r2 = previous level */
    str  r0, [r1]					/* store the new level for the main loop */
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
    ldr  r1, =pir_pending			/* tell the main loop to measure it */
    str  r2, [r1]
irq_done:
    bx   lr

/* latest PIR level from the interrupt */
    .global pir_level_get
    .thumb_func
pir_level_get:
    ldr  r0, =pir_level
    ldr  r0, [r0]
    bx   lr

/* real PIR edges counted since startup */
    .global pir_edges_get
    .thumb_func
pir_edges_get:
    ldr  r0, =pir_edges
    ldr  r0, [r0]
    bx   lr

/* 1 if a rising edge is waiting to be measured */
    .global pir_pending_get
    .thumb_func
pir_pending_get:
    ldr  r0, =pir_pending
    ldr  r0, [r0]
    bx   lr

/* uint32_t pir_stamp_take(void): returns the stopwatch value at the last rising
   edge and clears the pending flag so each edge is measured once */
    .global pir_stamp_take
    .thumb_func
pir_stamp_take:
    ldr  r1, =pir_pending
    mov  r2, #0
    str  r2, [r1]
    ldr  r1, =pir_stamp
    ldr  r0, [r1]
    bx   lr
