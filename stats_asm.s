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

/* void stats_tick(uint32_t state): add one second to that state and the total */
    .global stats_tick
    .thumb_func
stats_tick:
    cmp  r0, #2
    bhi  tick_done                   /* ignore invalid states */
    ldr  r1, =stats_data
    ldr  r2, [r1, r0, lsl #2]
    add  r2, r2, #1
    str  r2, [r1, r0, lsl #2]
    ldr  r2, [r1, #12]               /* total */
    add  r2, r2, #1
    str  r2, [r1, #12]
tick_done:
    bx   lr

/* uint32_t stats_get(uint32_t index): 0..2 = seconds in OFF/OCC/IDLE, 3 = total */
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

/* uint32_t stats_saved_x10(void): energy saved vs always-full, in tenths of a
   percent (685 = 68.5%). saved = 1000 - used*100/total, where
   used = occ_s*WEIGHT_OCC + idle_s*WEIGHT_IDLE */
    .global stats_saved_x10
    .thumb_func
stats_saved_x10:
    ldr  r1, =stats_data
    ldr  r3, [r1, #12]               /* total seconds */
    cmp  r3, #0
    beq  saved_zero                  /* nothing measured yet */
    ldr  r0, [r1, #4]                /* occupied seconds */
    mov  r2, #WEIGHT_OCC
    mul  r0, r0, r2
    ldr  r2, [r1, #8]                /* idle seconds */
    mov  r1, #WEIGHT_IDLE
    mla  r0, r2, r1, r0              /* used = occ*10 + idle*1 */
    mov  r2, #100
    mul  r0, r0, r2
    udiv r0, r0, r3                  /* used*100 / total */
    movw r1, #1000
    sub  r0, r1, r0
    bx   lr
saved_zero:
    mov  r0, #0
    bx   lr
