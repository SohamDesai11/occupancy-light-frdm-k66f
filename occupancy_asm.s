    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ STATE_OFF,      0
    .equ STATE_OCCUPIED, 1
    .equ STATE_IDLE,     2
    .equ IDLE_TIMEOUT,   10          /* default seconds before the light turns off */
    .equ DUTY_FULL,      1000
    .equ DUTY_IDLE,      100

    .bss
    .align 2
occ_state:   .space 4                /* current state */
occ_count:   .space 4                /* idle countdown in seconds */
occ_timeout: .space 4                /* idle timeout in seconds (changeable) */

    .text

/* void occ_init(void): start in OFF, countdown cleared, default timeout */
    .global occ_init
    .thumb_func
occ_init:
    ldr  r0, =occ_state
    mov  r1, #STATE_OFF
    str  r1, [r0]
    ldr  r0, =occ_count
    mov  r1, #0
    str  r1, [r0]
    ldr  r0, =occ_timeout
    mov  r1, #IDLE_TIMEOUT
    str  r1, [r0]
    bx   lr

/* uint32_t occ_step(uint32_t pir, uint32_t tick)
   r0 = PIR reading (0/1), r1 = 1 if a one-second tick happened.
   Updates the state machine and returns the new state in r0. */
    .global occ_step
    .thumb_func
occ_step:
    push {r4, lr}
    ldr  r2, =occ_state
    ldr  r3, =occ_count
    ldr  r4, [r2]                    /* r4 = current state */

    cmp  r0, #0
    beq  no_motion
    mov  r4, #STATE_OCCUPIED         /* motion: occupied, reload countdown */
    ldr  r0, =occ_timeout
    ldr  r0, [r0]
    str  r0, [r3]
    b    step_done

no_motion:
    cmp  r4, #STATE_OCCUPIED
    bne  not_occupied
    mov  r4, #STATE_IDLE             /* motion just stopped: start countdown */
    ldr  r0, =occ_timeout
    ldr  r0, [r0]
    str  r0, [r3]
    b    step_done

not_occupied:
    cmp  r4, #STATE_IDLE
    bne  step_done                   /* OFF stays OFF until motion */
    cmp  r1, #0
    beq  step_done                   /* no tick, nothing to count */
    ldr  r0, [r3]
    subs r0, r0, #1                  /* one second elapsed */
    str  r0, [r3]
    bne  step_done                   /* still counting down */
    mov  r4, #STATE_OFF              /* timed out */

step_done:
    str  r4, [r2]
    mov  r0, r4
    pop  {r4, pc}

/* uint32_t occ_get_count(void): seconds left in the idle countdown */
    .global occ_get_count
    .thumb_func
occ_get_count:
    ldr  r0, =occ_count
    ldr  r0, [r0]
    bx   lr

/* uint32_t occ_set_timeout(uint32_t seconds): clamp to 1..255, store it,
   and return the value actually stored */
    .global occ_set_timeout
    .thumb_func
occ_set_timeout:
    cmp  r0, #1
    bhs  to_check_hi
    mov  r0, #1                      /* too small: use 1 */
to_check_hi:
    cmp  r0, #255
    bls  to_store
    mov  r0, #255                    /* too large: use 255 */
to_store:
    ldr  r1, =occ_timeout
    str  r0, [r1]
    bx   lr

/* uint32_t occ_get_timeout(void): current idle timeout in seconds */
    .global occ_get_timeout
    .thumb_func
occ_get_timeout:
    ldr  r0, =occ_timeout
    ldr  r0, [r0]
    bx   lr

/* void occ_apply(uint32_t state): set LED brightness and RGB color */
    .global occ_apply
    .thumb_func
occ_apply:
    push {r4, lr}
    mov  r4, r0                      /* keep the state for rgb_set */
    cmp  r4, #STATE_OCCUPIED
    beq  apply_full
    cmp  r4, #STATE_IDLE
    beq  apply_dim
    mov  r0, #0                      /* OFF: no light */
    b    apply_set
apply_full:
    movw r0, #DUTY_FULL              /* OCCUPIED: full brightness */
    b    apply_set
apply_dim:
    mov  r0, #DUTY_IDLE              /* IDLE: dimmed */
apply_set:
    bl   pwm_set_duty
    mov  r0, r4
    bl   rgb_set
    pop  {r4, pc}
