#include <stdint.h>
#include "board.h"
#include "pin_mux.h"
#include "clock_config.h"
#include "fsl_debug_console.h"

/* gpio_asm.s */
extern void     gpio_init(void);
extern uint32_t pir_read(void);

/* occupancy_asm.s */
extern void     occ_init(void);
extern uint32_t occ_step(uint32_t pir, uint32_t tick);
extern void     occ_apply(uint32_t state);
extern uint32_t occ_get_count(void);

/* pwm_asm.s, rgb_asm.s */
extern void     pwm_init(void);
extern void     rgb_init(void);

/* mode_asm.s */
extern uint32_t mode_next(void);
extern uint32_t mode_get(void);
extern uint32_t mode_apply(uint32_t state);

#define STATE_IDLE 2

volatile uint32_t g_ticks = 0;       /* incremented once per second */

void PIT0_IRQHandler(void)
{
    PIT->CHANNEL[0].TFLG = PIT_TFLG_TIF_MASK;   /* clear the flag */
    g_ticks++;
    __DSB();
}

static void pit_start_1s(void)
{
    SIM->SCGC6 |= SIM_SCGC6_PIT_MASK;
    PIT->MCR = 0;
    PIT->CHANNEL[0].LDVAL = CLOCK_GetFreq(kCLOCK_BusClk) - 1U;
    PIT->CHANNEL[0].TCTRL = PIT_TCTRL_TIE_MASK | PIT_TCTRL_TEN_MASK;
    EnableIRQ(PIT0_IRQn);
}

/* SW3 as a GPIO input with the internal pull-up (pressed = low) */
static void button_init(void)
{
    SIM->SCGC5 |= SIM_SCGC5_PORTA_MASK | SIM_SCGC5_PORTB_MASK |
                  SIM_SCGC5_PORTC_MASK | SIM_SCGC5_PORTD_MASK |
                  SIM_SCGC5_PORTE_MASK;
    BOARD_SW3_PORT->PCR[BOARD_SW3_GPIO_PIN] =
        PORT_PCR_MUX(1U) | PORT_PCR_PE_MASK | PORT_PCR_PS_MASK;
    BOARD_SW3_GPIO->PDDR &= ~(1UL << BOARD_SW3_GPIO_PIN);
}

static uint32_t sw3_down(void)
{
    return ((BOARD_SW3_GPIO->PDIR >> BOARD_SW3_GPIO_PIN) & 1U) == 0U;
}

/* Returns 1 once per press (falling edge, with a short debounce) */
static uint32_t button_pressed(void)
{
    static uint32_t wasDown = 0;
    uint32_t down = sw3_down();
    uint32_t pressed = 0;

    if (down && !wasDown)
    {
        for (volatile uint32_t i = 0; i < 400000U; i++) { }   /* ~20 ms */
        if (sw3_down())
        {
            pressed = 1;
        }
    }
    wasDown = down;
    return pressed;
}

int main(void)
{
    BOARD_InitBootPins();
    BOARD_InitBootClocks();
    BOARD_InitDebugConsole();

    gpio_init();
    occ_init();
    rgb_init();
    CLOCK_EnableClock(kCLOCK_Ftm3);
    pwm_init();
    button_init();
    pit_start_1s();

    const char *names[]     = { "OFF", "OCCUPIED", "IDLE" };
    const char *modeNames[] = { "AUTO", "FORCE ON", "FORCE OFF" };
    uint32_t lastState = 0xFF;
    uint32_t lastTicks = 0;

    PRINTF("Occupancy light started. Mode: %s\r\n", modeNames[mode_get()]);

    while (1)
    {
        uint32_t t = g_ticks;
        uint32_t tick = (t != lastTicks);
        lastTicks = t;

        uint32_t state = mode_apply(occ_step(pir_read(), tick));
        occ_apply(state);

        if (button_pressed())
        {
            PRINTF("Mode: %s\r\n", modeNames[mode_next()]);
        }

        if (state != lastState)
        {
            PRINTF("State: %s\r\n", names[state]);
            lastState = state;
        }
        else if (state == STATE_IDLE && tick)
        {
            PRINTF("Idle, light off in %d s\r\n", (int)occ_get_count());
        }
    }
}
