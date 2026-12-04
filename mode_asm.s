    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ MODE_AUTO,      0
    .equ MODE_ON,        1
    .equ MODE_OFF,       2
    .equ STATE_OFF,      0
    .equ STATE_OCCUPIED, 1

    .bss
    .align 2
occ_mode:   .space 4                 /* 0 = AUTO at startup */

    .text

/* uint32_t mode_next(void): AUTO -> ON -> OFF -> AUTO, returns the new mode */
    .global mode_next
    .thumb_func
mode_next:
    ldr  r1, =occ_mode
    ldr  r0, [r1]
    add  r0, r0, #1
    cmp  r0, #3
    blo  mode_store                  /* still 0..2 */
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

/* uint32_t mode_apply(uint32_t state): AUTO keeps the state, ON and OFF
   replace it so the rest of the program just follows the result */
    .global mode_apply
    .thumb_func
mode_apply:
    ldr  r1, =occ_mode
    ldr  r1, [r1]
    cmp  r1, #MODE_ON
    beq  force_on
    cmp  r1, #MODE_OFF
    beq  force_off
    bx   lr                          /* AUTO: state unchanged */
force_on:
    mov  r0, #STATE_OCCUPIED
    bx   lr
force_off:
    mov  r0, #STATE_OFF
    bx   lr

/* void mode_set(uint32_t mode): 0 = AUTO, 1 = ON, 2 = OFF; ignores bad values */
    .global mode_set
    .thumb_func
mode_set:
    cmp  r0, #3
    bhs  set_done
    ldr  r1, =occ_mode
    str  r0, [r1]
set_done:
    bx   lr
