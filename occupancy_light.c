#include <stdint.h>
#include "board.h"
#include "pin_mux.h"
#include "clock_config.h"
#include "fsl_debug_console.h"

/* The UART used by the debug console. If this macro gives a build error, change
   it to:  #define CONSOLE_UART  UART4 */
#define CONSOLE_UART  ((UART_Type *)BOARD_DEBUG_UART_BASEADDR)

/* gpio_asm.s */
extern void     gpio_init(void);

/* occupancy_asm.s */
extern void     occ_init(void);
extern uint32_t occ_step(uint32_t pir, uint32_t tick);
extern void     occ_apply(uint32_t state);
extern uint32_t occ_get_count(void);
extern uint32_t occ_set_timeout(uint32_t seconds);
extern uint32_t occ_get_timeout(void);

/* pwm_asm.s, rgb_asm.s */
extern void     pwm_init(void);
extern void     rgb_init(void);

/* mode_asm.s */
extern uint32_t mode_next(void);
extern uint32_t mode_get(void);
extern uint32_t mode_apply(uint32_t state);
extern void     mode_set(uint32_t mode);

/* pir_irq_asm.s */
extern void     pir_irq_init(void);
extern uint32_t pir_level_get(void);
extern uint32_t pir_edges_get(void);
extern uint32_t pir_pending_get(void);
extern uint32_t pir_stamp_take(void);

/* stats_asm.s */
extern void     stats_tick(uint32_t state);
extern uint32_t stats_get(uint32_t index);
extern uint32_t stats_saved_x10(void);

#define STATE_OFF       0U
#define STATE_OCCUPIED  1U
#define STATE_IDLE      2U
#define CMD_MAX         32U

static const char *stateNames[] = { "OFF", "OCCUPIED", "IDLE" };
static const char *modeNames[]  = { "AUTO", "FORCE ON", "FORCE OFF" };

volatile uint32_t g_ticks = 0;       /* incremented once per second */
static uint32_t g_state  = 0;        /* latest state, for the status command */
static uint32_t g_pir    = 0;        /* latest PIR level (from the interrupt) */
static uint32_t g_busMHz = 60;       /* set in main from the real bus clock */

static uint32_t latCount = 0;        /* latency statistics (in timer cycles) */
static uint32_t latSum   = 0;
static uint32_t latMin   = 0xFFFFFFFFU;
static uint32_t latMax   = 0;

static char     cmdBuf[CMD_MAX];
static uint32_t cmdLen = 0;

/* ---------------- timers ---------------- */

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

    /* channel 0: interrupt once per second */
    PIT->CHANNEL[0].LDVAL = CLOCK_GetFreq(kCLOCK_BusClk) - 1U;
    PIT->CHANNEL[0].TCTRL = PIT_TCTRL_TIE_MASK | PIT_TCTRL_TEN_MASK;
    EnableIRQ(PIT0_IRQn);

    /* channel 1: free-running stopwatch for the latency measurement */
    PIT->CHANNEL[1].LDVAL = 0xFFFFFFFFU;
    PIT->CHANNEL[1].TCTRL = PIT_TCTRL_TEN_MASK;
}

/* ---------------- SW3 button ---------------- */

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

/* ---------------- printing helpers ---------------- */

static void print_us(uint32_t cycles)        /* cycles -> "x.y" microseconds */
{
    uint32_t t = (cycles * 10U) / g_busMHz;
    PRINTF("%d.%d", (int)(t / 10U), (int)(t % 10U));
}

static void print_energy(void)
{
    uint32_t s = stats_saved_x10();
    PRINTF("Energy saved: %d.%d%%  (OFF %ds, OCC %ds, IDLE %ds, total %ds)\r\n",
           (int)(s / 10U), (int)(s % 10U),
           (int)stats_get(0), (int)stats_get(1),
           (int)stats_get(2), (int)stats_get(3));
}

static void report_latency(uint32_t cycles)
{
    latCount++;
    latSum += cycles;
    if (cycles < latMin) { latMin = cycles; }
    if (cycles > latMax) { latMax = cycles; }

    PRINTF("PIR edge to LED update: %d cycles (", (int)cycles);
    print_us(cycles);
    PRINTF(" us) | n=%d min ", (int)latCount);
    print_us(latMin);
    PRINTF(" avg ");
    print_us(latSum / latCount);
    PRINTF(" max ");
    print_us(latMax);
    PRINTF(" us\r\n");
}

static void print_status(void)
{
    PRINTF("Mode: %s | State: %s | PIR: %d | Timeout: %d s | PIR edges: %d",
           modeNames[mode_get()], stateNames[g_state],
           (int)g_pir, (int)occ_get_timeout(), (int)pir_edges_get());
    if (g_state == STATE_IDLE)
    {
        PRINTF(" | Light off in %d s", (int)occ_get_count());
    }
    PRINTF("\r\n");
    print_energy();
}

/* ---------------- UART commands ---------------- */

/* Non-blocking read of one character from the debug UART, or -1 if none */
static int uart_getc(void)
{
    UART_Type *u = CONSOLE_UART;
    uint8_t s1 = u->S1;
    if (s1 & (UART_S1_RDRF_MASK | UART_S1_OR_MASK))
    {
        uint8_t d = u->D;                    /* reading S1 then D clears the flags */
        if (s1 & UART_S1_RDRF_MASK)
        {
            return d;
        }
    }
    return -1;
}

static void handle_command(char *cmd)
{
    if (strcmp(cmd, "help") == 0)
    {
        PRINTF("Commands: help, status, auto, on, off, timeout <1-255>\r\n");
    }
    else if (strcmp(cmd, "status") == 0)
    {
        print_status();
    }
    else if (strcmp(cmd, "auto") == 0)
    {
        mode_set(0U);
        PRINTF("Mode: %s\r\n", modeNames[mode_get()]);
    }
    else if (strcmp(cmd, "on") == 0)
    {
        mode_set(1U);
        PRINTF("Mode: %s\r\n", modeNames[mode_get()]);
    }
    else if (strcmp(cmd, "off") == 0)
    {
        mode_set(2U);
        PRINTF("Mode: %s\r\n", modeNames[mode_get()]);
    }
    else if (strcmp(cmd, "timeout") == 0)
    {
        PRINTF("Timeout: %d s\r\n", (int)occ_get_timeout());
    }
    else if (strncmp(cmd, "timeout ", 8) == 0)
    {
        int v = atoi(cmd + 8);
        if (v < 1)
        {
            PRINTF("Timeout must be 1 to 255 seconds\r\n");
        }
        else
        {
            PRINTF("Timeout set to %d s\r\n", (int)occ_set_timeout((uint32_t)v));
        }
    }
    else
    {
        PRINTF("Unknown command. Type help.\r\n");
    }
}

/* Collect typed characters into a line, run it when Enter is pressed */
static void uart_poll(void)
{
    int c = uart_getc();
    if (c < 0)
    {
        return;
    }

    if (c == '\r' || c == '\n')
    {
        if (cmdLen > 0U)
        {
            PRINTF("\r\n");
            cmdBuf[cmdLen] = '\0';
            while (cmdLen > 0U && cmdBuf[cmdLen - 1U] == ' ')
            {
                cmdBuf[--cmdLen] = '\0';             /* trim trailing spaces */
            }
            handle_command(cmdBuf);
            cmdLen = 0;
        }
    }
    else if ((c == 0x08 || c == 0x7F) && cmdLen > 0U)    /* backspace */
    {
        cmdLen--;
        PRINTF("\b \b");
    }
    else if (c >= 32 && c < 127 && cmdLen < CMD_MAX - 1U)
    {
        if (c >= 'A' && c <= 'Z')
        {
            c += 32;                                    /* accept upper case */
        }
        cmdBuf[cmdLen++] = (char)c;
        PUTCHAR(c);                                     /* echo */
    }
}

/* ---------------- main ---------------- */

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
    pir_irq_init();
    EnableIRQ(PORTC_IRQn);                  /* PIR edge interrupt */
    pit_start_1s();

    g_busMHz = CLOCK_GetFreq(kCLOCK_BusClk) / 1000000U;
    if (g_busMHz == 0U)
    {
        g_busMHz = 1U;
    }

    uint32_t lastState = 0xFF;
    uint32_t lastTicks = 0;

    PRINTF("Occupancy light started. Mode: %s. Type help for commands.\r\n",
           modeNames[mode_get()]);

    while (1)
    {
        uint32_t t = g_ticks;
        uint32_t tick = (t != lastTicks);
        lastTicks = t;

        g_pir   = pir_level_get();
        g_state = mode_apply(occ_step(g_pir, tick));
        occ_apply(g_state);

        /* latency: PIR rising edge (stamped in the interrupt) to LED updated */
        if (pir_pending_get())
        {
            if (mode_get() != 0U || !g_pir)
            {
                (void)pir_stamp_take();             /* override active or pulse gone: discard */
            }
            else if (g_state == STATE_OCCUPIED)
            {
                uint32_t t0 = pir_stamp_take();
                report_latency(t0 - PIT->CHANNEL[1].CVAL);
            }
        }

        if (tick && mode_get() == 0U)
        {
            stats_tick(g_state);                    /* one more second in this state */
        }

        if (button_pressed())
        {
            PRINTF("Mode: %s\r\n", modeNames[mode_next()]);
        }

        uart_poll();

        if (g_state != lastState)
        {
            PRINTF("State: %s\r\n", stateNames[g_state]);
            if (g_state == STATE_OFF)
            {
                print_energy();
            }
            lastState = g_state;
        }
        else if (g_state == STATE_IDLE && tick)
        {
            PRINTF("Idle, light off in %d s\r\n", (int)occ_get_count());
        }
    }
}
