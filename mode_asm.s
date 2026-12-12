/*
 * mode_asm.s  -  AUTO / FORCE ON / FORCE OFF override logic
 * GenAI Declaration - mode_asm.s
 * - Claude (Anthropic) was used to generate all code in this file
 *   (entire file), including the SW3 button override that switches
 *   between AUTO, FORCE ON and FORCE OFF modes.
 * - Our group tested and debugged this code on the FRDM-K66F board.
 *
 *
 *
 *   AUTO      (0)  the PIR and the state machine control the light (default)
 *   FORCE ON  (1)  full brightness no matter what the PIR says
 *   FORCE OFF (2)  light off no matter what the PIR says
 *
 * The mode is changed by the SW3 button (mode_next) or by the UART commands
 * "auto", "on" and "off" (mode_set).
 */


    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ MODE_AUTO,      0
    .equ MODE_ON,        1
    .equ MODE_OFF,       2
    .equ STATE_OFF,      0			/* same state numbers as occupancy_asm.s */
    .equ STATE_OCCUPIED, 1

    .bss
    .align 2
occ_mode:   .space 4                 /* 0 = AUTO at startup */

    .text

/* uint32_t mode_next(void): * Cycles AUTO -> ON -> OFF -> AUTO and returns the new mode (SW3 button). */
    .global mode_next
    .thumb_func
mode_next:
    ldr  r1, =occ_mode
    ldr  r0, [r1]
    add  r0, r0, #1
    cmp  r0, #3
    blo  mode_store                  /* unsigned lower than 3: still 0..2 */
    mov  r0, #MODE_AUTO              /* wrap back to AUTO */
mode_store:
    str  r0, [r1]
    bx   lr

/* uint32_t mode_get(void): returns the current mode */
    .global mode_get
    .thumb_func
mode_get:
    ldr  r0, =occ_mode
    ldr  r0, [r0]
    bx   lr

 * AUTO returns the state unchanged. ON and OFF replace it with OCCUPIED or OFF.
 * Called every main-loop pass, right after occ_step(). */
    .global mode_apply
    .thumb_func
mode_apply:
    ldr  r1, =occ_mode
    ldr  r1, [r1]
    cmp  r1, #MODE_ON
    beq  force_on
    cmp  r1, #MODE_OFF
    beq  force_off
    bx   lr                          /* AUTO: r0 us returned untouched */
force_on:
    mov  r0, #STATE_OCCUPIED
    bx   lr
force_off:
    mov  r0, #STATE_OFF
    bx   lr

 * Sets the mode directly (UART commands): 0 = AUTO, 1 = ON, 2 = OFF.
 * Values of 3 or more are ignored. */
    .global mode_set
    .thumb_func
mode_set:
    cmp  r0, #3
    bhs  set_done /* unsigned >= 3: invalid, do nothing */
    ldr  r1, =occ_mode
    str  r0, [r1]
set_done:
    bx   lr
