 /*
 * stats_asm.s  -  Time-in-state counters and the "energy saved" calculation
 * GenAI Declaration - stats_asm.s
 * - Claude (Anthropic) was used to generate all code in this file
 *   (entire file), including the energy-saved calculation and the
 *   PIR-edge-to-LED latency measurement.
 * - Our group ran the measurement tests on the FRDM-K66F board.
 *
 *
 * The main loop calls stats_tick(state) once per second (AUTO mode only), so
 * stats_data holds how many seconds the system spent in each state.
 *
 * Energy model: LED power is assumed proportional to the PWM duty.
 *   OCCUPIED = duty 1000 -> weight 10      IDLE = duty 100 -> weight 1
 *   OFF      = duty 0    -> weight 0
 * Baseline = a light that stays at full brightness for the whole time:
 *   baseline = total_s * 10
 *   used     = occ_s * 10 + idle_s * 1
 *   saved    = 1 - used/baseline = 1 - (used*100/total_s)/1000
 * The function returns it in tenths of a percent (685 = 68.5%) so that the
 * whole calculation stays in integer arithmetic.
 *
 * Only the LED is counted. The MCU and the PIR draw power in every state.
 */




    .syntax unified
    .cpu cortex-m4
    .thumb

    /* LED power weight per state = PWM duty / 100 */
    .equ WEIGHT_OCC,   10            /* DUTY_FULL 1000 */
    .equ WEIGHT_IDLE,  1             /* DUTY_IDLE 100  */

    .bss
    .align 2
stats_data: .space 16                /* [0]=OFF s, [1]=OCCUPIED s, [2]=IDLE s, [3]=total s */

    .text

/* add one second to that state and the total */
    .global stats_tick
    .thumb_func
stats_tick:
    cmp  r0, #2
    bhi  tick_done                   /* ignore invalid states unsigned > 2 */
    ldr  r1, =stats_data
    ldr  r2, [r1, r0, lsl #2]			/* word index = state so shift it to the left 2 for bytes */
    add  r2, r2, #1
    str  r2, [r1, r0, lsl #2]
    ldr  r2, [r1, #12]               /* total counter */
    add  r2, r2, #1
    str  r2, [r1, #12]
tick_done:
    bx   lr

/*  * 0..2 = seconds in OFF / OCCUPIED / IDLE, 3 = total seconds. Others return 0. */*/
    .global stats_get
    .thumb_func
stats_get:
    cmp  r0, #3
    bhi  get_zero
    ldr  r1, =stats_data
    ldr  r0, [r1, r0, lsl #2]
    bx   lr
get_zero:
    mov  r0, #0
    bx   lr

* Energy saved versus an always-full light, in tenths of a percent.
 *   saved = 1000 - (occ_s*WEIGHT_OCC + idle_s*WEIGHT_IDLE) * 100 / total_s
 * Worked example: OFF 50 s, OCC 30 s, IDLE 20 s, total 100 s
 *   used = 30*10 + 20*1 = 320 ;  320*100/100 = 320 ;  1000 - 320 = 680  (68.0%)
 * Returns 0 when nothing has been measured yet (total = 0) to avoid dividing
 * by zero. */
    .global stats_saved_x10
    .thumb_func
stats_saved_x10:
    ldr  r1, =stats_data
    ldr  r3, [r1, #12]               /* r3 = total seconds */
    cmp  r3, #0
    beq  saved_zero                  /* nothing measured yet */
    ldr  r0, [r1, #4]                /* occupied seconds */
    mov  r2, #WEIGHT_OCC
    mul  r0, r0, r2                  /* occ * 10 */
    ldr  r2, [r1, #8]                /* idle seconds */
    mov  r1, #WEIGHT_IDLE            /* (r1 is reused, the array pointer is no longer needed) */
    mla  r0, r2, r1, r0              /* r0 = idle*1 + occ*10 = used */
    mov  r2, #100
    mul  r0, r0, r2                  /* used * 100 */
    udiv r0, r0, r3                  /* used*100 / total (whole-number division) */
    movw r1, #1000
    sub  r0, r1, r0                  /* 1000 - used share = saved, in tenths of a percent */
    bx   lr
saved_zero:
    mov  r0, #0
    bx   lr
