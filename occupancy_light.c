/*
 * occupancy_light.c  -  Energy-Saving Occupancy Lighting Controller
 *                       (NXP FRDM-K66F, SEH500 Microprocessors)
 *
 *
 * GenAI Declaration - occupancy_light.c
 * - Claude (Anthropic) was used to generate all code in this file
 *   (entire file), including the main loop and the UART command
 *   parser (help, status, auto, on, off, timeout <1-255>).
 * - Claude was used to help fix build and integration errors in
 *   MCUXpresso.
 * - Our group tested and debugged this code on the FRDM-K66F board.
 *
 * What it does: a PIR sensor on PTC12 detects motion. The light on PTD0 is at
 * full brightness while someone is there (OCCUPIED), dims when the motion stops
 * and a countdown runs (IDLE), and turns off when the countdown reaches zero
 * (OFF). The onboard RGB LED shows the state: green / blue / red.
 *
 * Where the work is done:
 *   C (this file)   initialisation, the main loop, the PIT 1-second timer,
 *                   SW3 button, UART commands, and printing the measurements
 *   Assembly        gpio_asm.s       pin setup for the PIR and LED
 *                   occupancy_asm.s  the state machine and idle timeout
 *                   pwm_asm.s        PWM dimming (FTM3 channel 0 on PTD0)
 *                   rgb_asm.s        onboard RGB state colours
 *                   mode_asm.s       AUTO / FORCE ON / FORCE OFF override
 *                   pir_irq_asm.s    PIR edge interrupt handler and timestamp
 *                   stats_asm.s      time-in-state counters, energy saved
 *
 * Interrupts used:  PORTC (PTC12, PIR edge)  and  PIT0 (1 second tick).
 * Number codes shared with the assembly files:
 *   states: 0 = OFF, 1 = OCCUPIED, 2 = IDLE
 *   modes : 0 = AUTO, 1 = FORCE ON, 2 = FORCE OFF
 */
#include <stdint.h>
#include <stdlib.h>                 /* atoi() for the timeout command */
#include <string.h>                 /* strcmp()/strncmp() for the commands */
#include "board.h"
#include "pin_mux.h"
#include "clock_config.h"
#include "fsl_debug_console.h"

/* The UART used by the debug console. If this macro gives a build error, change
   it to:  #define CONSOLE_UART  UART4 */
#define CONSOLE_UART  ((UART_Type *)BOARD_DEBUG_UART_BASEADDR)

/* ---- Functions implemented in the assembly files ---- */

/* gpio_asm.s */
extern void     gpio_init(void);

/* occupancy_asm.s */
extern void     occ_init(void);
extern uint32_t occ_step(uint32_t pir, uint32_t tick);   /* runs the state machine, returns the state */
extern void     occ_apply(uint32_t state);               /* sets LED brightness and RGB colour */
extern uint32_t occ_get_count(void);                     /* idle seconds left */
extern uint32_t occ_set_timeout(uint32_t seconds);       /* clamps to 1..255 */
extern uint32_t occ_get_timeout(void);

/* pwm_asm.s, rgb_asm.s */
extern void     pwm_init(void);
extern void     rgb_init(void);

/* mode_asm.s */
extern uint32_t mode_next(void);                         /* SW3: AUTO -> ON -> OFF -> AUTO */
extern uint32_t mode_get(void);
extern uint32_t mode_apply(uint32_t state);              /* replaces the state when a mode is forced */
extern void     mode_set(uint32_t mode);                 /* UART commands */

/* pir_irq_asm.s */
extern void     pir_irq_init(void);
extern uint32_t pir_level_get(void);                     /* PIR level set by the interrupt */
extern uint32_t pir_edges_get(void);
extern uint32_t pir_pending_get(void);                   /* 1 = rising edge not yet measured */
extern uint32_t pir_stamp_take(void);                    /* timestamp of that edge, clears pending */

/* stats_asm.s */
extern void     stats_tick(uint32_t state);              /* +1 second in this state */
extern uint32_t stats_get(uint32_t index);               /* 0..2 = OFF/OCC/IDLE seconds, 3 = total */
extern uint32_t stats_saved_x10(void);                   /* energy saved, tenths of a percent */

#define STATE_OFF       0U
#define STATE_OCCUPIED  1U
#define STATE_IDLE      2U
#define CMD_MAX         32U          /* longest typed command, including the end marker */

static const char *stateNames[] = { "OFF", "OCCUPIED", "IDLE" };
static const char *modeNames[]  = { "AUTO", "FORCE ON", "FORCE OFF" };

/* volatile: changed in the PIT interrupt, read in the main loop, so the
   compiler must not keep it in a register. */
volatile uint32_t g_ticks = 0;       /* incremented once per second */
static uint32_t g_state  = 0;        /* latest state, for the status command */
static uint32_t g_pir    = 0;        /* latest PIR level (from the interrupt) */
static uint32_t g_busMHz = 60;       /* set in main from the real bus clock */

static uint32_t latCount = 0;        /* latency statistics, in stopwatch cycles */
static uint32_t latSum   = 0;
static uint32_t latMin   = 0xFFFFFFFFU;
static uint32_t latMax   = 0;

static char     cmdBuf[CMD_MAX];     /* the command being typed */
static uint32_t cmdLen = 0;

/* ---------------- timers ---------------- */

/* PIT channel 0 interrupt: fires once per second. It only counts; the main
   loop does the real work. The name must match the vector table symbol. */
void PIT0_IRQHandler(void)
{
    PIT->CHANNEL[0].TFLG = PIT_TFLG_TIF_MASK;   /* clear the flag (write 1) */
    g_ticks++;
    __DSB();                                    /* make sure the clear completed */
}

static void pit_start_1s(void)
{
    SIM->SCGC6 |= SIM_SCGC6_PIT_MASK;           /* clock the PIT module */
    PIT->MCR = 0;                               /* enable the PIT (also keeps it running in debug) */

    /* channel 0: interrupt once per second (reload value = bus clock cycles - 1) */
    PIT->CHANNEL[0].LDVAL = CLOCK_GetFreq(kCLOCK_BusClk) - 1U;
    PIT->CHANNEL[0].TCTRL = PIT_TCTRL_TIE_MASK | PIT_TCTRL_TEN_MASK;
    EnableIRQ(PIT0_IRQn);

    /* channel 1: free-running 32-bit down counter, used as a stopwatch for the
       latency measurement (elapsed cycles = start value - end value) */
    PIT->CHANNEL[1].LDVAL = 0xFFFFFFFFU;
    PIT->CHANNEL[1].TCTRL = PIT_TCTRL_TEN_MASK;
}

/* ---------------- SW3 button ---------------- */

/* SW3 as a GPIO input with the internal pull-up (pressed = low). The pin
   comes from the SDK board.h macros so it matches the board package. */
static void button_init(void)
{
    SIM->SCGC5 |= SIM_SCGC5_PORTA_MASK | SIM_SCGC5_PORTB_MASK |
                  SIM_SCGC5_PORTC_MASK | SIM_SCGC5_PORTD_MASK |
                  SIM_SCGC5_PORTE_MASK;       /* clocks for every port, in case SW3 is on any */
    BOARD_SW3_PORT->PCR[BOARD_SW3_GPIO_PIN] =
        PORT_PCR_MUX(1U) | PORT_PCR_PE_MASK | PORT_PCR_PS_MASK;   /* GPIO, pull enabled, pull-UP */
    BOARD_SW3_GPIO->PDDR &= ~(1UL << BOARD_SW3_GPIO_PIN);         /* input */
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

    if (down && !wasDown)                       /* just went down */
    {
        for (volatile uint32_t i = 0; i < 400000U; i++) { }   /* about 20 ms; skips contact bounce */
        if (sw3_down())                         /* still down: a real press */
        {
            pressed = 1;
        }
    }
    wasDown = down;
    return pressed;
}

/* ---------------- printing helpers ---------------- */

static void print_us(uint32_t cycles)        /* stopwatch cycles -> "x.y" microseconds */
{
    uint32_t t = (cycles * 10U) / g_busMHz;  /* tenths of a microsecond, integer maths */
    PRINTF("%d.%d", (int)(t / 10U), (int)(t % 10U));
}

static void print_energy(void)
{
    uint32_t s = stats_saved_x10();          /* ex. 680 means 68.0% */
    PRINTF("Energy saved: %d.%d%%  (OFF %ds, OCC %ds, IDLE %ds, total %ds)\r\n",
           (int)(s / 10U), (int)(s % 10U),
           (int)stats_get(0), (int)stats_get(1),
           (int)stats_get(2), (int)stats_get(3));
}

/* Records one latency sample and prints it with the running min/avg/max. */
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

/* Non-blocking read of one character from the debug UART, or -1 if none.
   (Reads the UART registers directly so the main loop never waits.) */
static int uart_getc(void)
{
    UART_Type *u = CONSOLE_UART;
    uint8_t s1 = u->S1;                      /* status register */
    if (s1 & (UART_S1_RDRF_MASK | UART_S1_OR_MASK))
    {
        uint8_t d = u->D;                    /* reading S1 then D clears the flags */
        if (s1 & UART_S1_RDRF_MASK)
        {
            return d;                        /* a real character arrived */
        }
    }
    return -1;                               /* nothing received (or only an overrun) */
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
        int v = atoi(cmd + 8);               /* the number after "timeout " */
        if (v < 1)
        {
            PRINTF("Timeout must be 1 to 255 seconds\r\n");
        }
        else
        {
            /* occ_set_timeout clamps values above 255 and returns what it stored */
            PRINTF("Timeout set to %d s\r\n", (int)occ_set_timeout((uint32_t)v));
        }
    }
    else
    {
        PRINTF("Unknown command. Type help.\r\n");
    }
}

/* Collects typed characters into a line and runs it when Enter is pressed.
   Called once per main-loop pass, so typing never blocks the controller. */
static void uart_poll(void)
{
    int c = uart_getc();
    if (c < 0)
    {
        return;
    }

    if (c == '\r' || c == '\n')                          /* Enter: run the command */
    {
        if (cmdLen > 0U)
        {
            PRINTF("\r\n");
            cmdBuf[cmdLen] = '\0';
            while (cmdLen > 0U && cmdBuf[cmdLen - 1U] == ' ')
            {
                cmdBuf[--cmdLen] = '\0';                 /* trim trailing spaces */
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
    else if (c >= 32 && c < 127 && cmdLen < CMD_MAX - 1U)   /* printable character */
    {
        if (c >= 'A' && c <= 'Z')
        {
            c += 32;                                     /* accept upper case */
        }
        cmdBuf[cmdLen++] = (char)c;
        PUTCHAR(c);                                      /* echo it back */
    }
}

/* ---------------- main ---------------- */

int main(void)
{
    BOARD_InitBootPins();
    BOARD_InitBootClocks();
    BOARD_InitDebugConsole();

    /* Order matters: gpio_init enables the PORTC/PORTD clocks that the other
       init functions rely on, and pir_irq_init must run before the NVIC
       enables the PORTC interrupt. */
    gpio_init();
    occ_init();
    rgb_init();
    CLOCK_EnableClock(kCLOCK_Ftm3);         /* clock for the PWM timer */
    pwm_init();                             /* PTD0 becomes PWM from here on */
    button_init();
    pir_irq_init();
    EnableIRQ(PORTC_IRQn);                  /* PIR edge interrupt */
    pit_start_1s();

    g_busMHz = CLOCK_GetFreq(kCLOCK_BusClk) / 1000000U;
    if (g_busMHz == 0U)
    {
        g_busMHz = 1U;                      /* avoid dividing by zero in print_us */
    }

    uint32_t lastState = 0xFF;              /* impossible value: forces the first state print */
    uint32_t lastTicks = 0;

    PRINTF("Occupancy light started. Mode: %s. Type help for commands.\r\n",
           modeNames[mode_get()]);

    while (1)
    {
        /* 1. Did one second pass since the last loop pass? */
        uint32_t t = g_ticks;
        uint32_t tick = (t != lastTicks);
        lastTicks = t;

        /* 2. Run the state machine on the interrupt-provided PIR level, apply
              any forced mode, and update the LED and RGB outputs. */
        g_pir   = pir_level_get();
        g_state = mode_apply(occ_step(g_pir, tick));
        occ_apply(g_state);

        /* 3. Latency: the PIR interrupt stamped the stopwatch at the rising
              edge. The LED has now been updated, so elapsed cycles =
              start value - current value (the counter counts down).
              Only measured in AUTO mode and while the PIR is still high. */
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

        /* 4. Energy statistics: one more second in this state. AUTO mode only,
              so forced modes do not distort the "energy saved" figure. */
        if (tick && mode_get() == 0U)
        {
            stats_tick(g_state);
        }

        /* 5. Inputs: SW3 button and typed commands */
        if (button_pressed())
        {
            PRINTF("Mode: %s\r\n", modeNames[mode_next()]);
        }

        uart_poll();

        /* 6. Terminal output. PRINTF blocks while it sends, which is why the
              worst-case latency is longer than the typical 3 to 5 microseconds. */
        if (g_state != lastState)
        {
            PRINTF("State: %s\r\n", stateNames[g_state]);
            if (g_state == STATE_OFF)
            {
                print_energy();                     /* summary every time the light goes off */
            }
            lastState = g_state;
        }
        else if (g_state == STATE_IDLE && tick)
        {
            PRINTF("Idle, light off in %d s\r\n", (int)occ_get_count());
        }
    }
}
