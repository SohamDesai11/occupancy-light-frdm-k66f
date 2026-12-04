# Energy-Saving Occupancy Lighting Controller (FRDM-K66F)

A PIR-based occupancy light controller for the NXP **FRDM-K66F** board, written in C and **ARM Cortex-M4 GNU assembly**. The light turns on at full brightness when motion is detected, dims after the room goes quiet, and turns off after a configurable idle timeout, so lighting energy is only used when someone is actually there.

Built for **SEH500 – Microprocessors and Computer Architecture** (Seneca Polytechnic). Supports **UN SDG 7** (Affordable and Clean Energy) and **SDG 13** (Climate Action).

**Authors:** Soham Desai, [add group members]

---

## Features

- **PIR motion sensing** with a GPIO **edge interrupt** (rising and falling) on PTC12
- **Idle-timeout state machine** (OCCUPIED, IDLE, OFF), written in assembly
- **PWM dimming** of an external LED (full brightness when occupied, dimmed during the idle countdown, off after timeout)
- **Onboard RGB LED** shows the current state (green / blue / red)
- **Periodic timer interrupt** (PIT, 1 second tick) drives the countdown
- **Button override** with SW3: AUTO, FORCE ON, FORCE OFF
- **UART command interface** (115200 baud) for status and control
- **Measurements:** estimated energy saved and PIR-edge-to-LED latency (using a hardware stopwatch)
- Well over **100 lines of GNU assembly** organized as functional blocks (GPIO driver, state machine, PWM, RGB, mode logic, interrupt handler, statistics)

---

## Hardware

| Part | Notes |
|---|---|
| NXP FRDM-K66F | Powered and programmed over the "Power/OpenSDAv2" micro USB port |
| PIR motion sensor (HC-SR501 style) | Set the trigger jumper to **H** (repeatable) and the delay knob to minimum for testing |
| 1 LED + resistor (220 to 330 ohm) | The resistor protects the LED |
| Breadboard + male-to-male jumper wires | |

### Wiring

| From | To (K66F) | Header / location |
|---|---|---|
| PIR **VCC** | `P5V_USB` | Upper-left header, outer column |
| PIR **GND** | `GND` | Upper-left header, outer column |
| PIR **OUT** | `PTC12` | Lower-right header, outer column |
| Resistor (free end) | `PTD0` | Upper-right header, outer column |
| LED **short leg (cathode)** | `GND` | Shared with the PIR ground column, or any other GND pin |

LED path on the breadboard: `PTD0 -> resistor -> LED long leg (+) -> LED short leg (-) -> GND`.

The onboard RGB LED (red PTC9, green PTE6, blue PTA11) and the SW3 button need no wiring.

---

## How it works

### States

| State | Condition | External LED | RGB LED |
|---|---|---|---|
| **OCCUPIED** | PIR output is high (motion) | Full brightness | Green |
| **IDLE** | Motion just stopped, countdown running | Dimmed (about 10%) | Blue |
| **OFF** | Countdown reached zero | Off | Red |

Motion at any time, including during the countdown, returns the system to OCCUPIED and reloads the countdown. The default idle timeout is **10 seconds** and can be changed with the `timeout` command.

### Modes

| Mode | Behaviour |
|---|---|
| **AUTO** | PIR and state machine control the light (default after reset) |
| **FORCE ON** | Light at full brightness regardless of the PIR |
| **FORCE OFF** | Light off regardless of the PIR |

SW3 cycles AUTO -> FORCE ON -> FORCE OFF -> AUTO.

### UART commands (115200 baud, 8N1)

| Command | Action |
|---|---|
| `help` | List commands |
| `status` | Show mode, state, PIR level, timeout, PIR edge count, and the energy-saved summary |
| `auto` / `on` / `off` | Set the mode |
| `timeout <1-255>` | Set the idle timeout in seconds (values outside the range are clamped) |
| `timeout` | Show the current timeout |

### Interrupts and timers

- **PORTC interrupt (PTC12):** fires on every PIR edge. The handler, written in assembly, clears the flag, reads the pin, stores the level, counts real edges, and timestamps rising edges.
- **PIT channel 0:** 1 second periodic interrupt used for the idle countdown and the energy statistics.
- **PIT channel 1:** free-running down counter used as a stopwatch for the latency measurement.
- **FTM3 channel 0 (PTD0):** edge-aligned PWM at roughly 1 kHz for LED dimming.

---

## Project structure

All source files are in the `source/` folder.

| File | Purpose |
|---|---|
| `occupancy_light.c` | Main program: initialisation, main loop, UART commands, SW3 button, measurement reporting |
| `gpio_asm.s` | Port clocks and pin setup for the PIR input and LED pin |
| `occupancy_asm.s` | Occupancy state machine, idle countdown, changeable timeout, LED/RGB update from state |
| `pwm_asm.s` | FTM3 PWM setup and duty control on PTD0 |
| `rgb_asm.s` | Onboard RGB LED state colours |
| `mode_asm.s` | AUTO / FORCE ON / FORCE OFF logic |
| `pir_irq_asm.s` | PIR edge interrupt handler, edge counter, latency timestamp |
| `stats_asm.s` | Per-state time counters and energy-saved calculation |

---

## Build and run

1. Install **MCUXpresso IDE** and the **FRDM-K66F SDK**.
2. Create or import the project `occupancy_light` for the FRDM-K66F board (**File -> Import -> Existing Projects into Workspace** if cloning this repo).
3. Make sure all eight source files above are in the project's `source` folder.
4. Build the project.
5. Connect the board using the **Power/OpenSDAv2** micro USB port and click **Debug**, then press **Resume (F8)**. To run without the debugger, terminate the debug session and replug the USB cable; the program starts from flash.
6. Open a serial terminal on the board's virtual COM port at **115200 baud, 8 data bits, no parity, 1 stop bit**. You should see:

```
Occupancy light started. Mode: AUTO. Type help for commands.
```

---

## Measurements

### Energy saved

The controller counts the seconds spent in each state and compares the LED energy used against a light that stays at full brightness for the same period.

- Relative energy per second: OCCUPIED = 1.0 (full duty), IDLE = 0.1 (about 10% duty), OFF = 0.
- `saved = 1 - (occupied_s x 10 + idle_s x 1) / (total_s x 10)`
- Printed on every OFF transition and with the `status` command, for example: `Energy saved: 68.0% (OFF 50s, OCC 30s, IDLE 20s, total 100s)`.

Assumptions and limits: LED power is assumed to scale with PWM duty; only the LED is counted (the MCU and PIR draw power in every state); statistics only count time in AUTO mode.

| Run (5 minutes, same present/absent pattern) | Idle timeout | Energy saved |
|---|---|---|
| Run 1 | 10 s | [fill in] |
| Run 2 | 30 s | [fill in] |

### Detection latency

On each PIR rising edge the interrupt handler records the stopwatch value. After the main loop has updated the LED, the difference is printed: `PIR edge to LED update: N cycles (x.y us)`.

- With the main loop idle, the measured latency is about **3.5 to 5 microseconds** (about 210 to 300 cycles at a 60 MHz bus clock).
- Worst case is longer, because the main loop can be busy sending a blocking UART message when the edge arrives (a short line takes about 1 ms at 115200 baud).
- The measurement does **not** include the PIR module's own response time.

| Samples (n) | Min (us) | Avg (us) | Max (us) |
|---|---|---|---|
| [fill in] | [fill in] | [fill in] | [fill in] |

---

## Test checklist

| # | Test | Expected | Result |
|---|---|---|---|
| 1 | Startup | Start message, state OFF (or OCCUPIED if PIR already high) | [ ] |
| 2 | `help`, `status` | Command list; status line plus energy line | [ ] |
| 3 | Motion on | OCCUPIED, green RGB, full LED, latency line | [ ] |
| 4 | Idle countdown | IDLE, blue RGB, dim LED, countdown from timeout - 1 | [ ] |
| 5 | Timeout to off | OFF, red RGB, LED dark, energy line | [ ] |
| 6 | Retrigger during countdown | Back to OCCUPIED, no OFF in between | [ ] |
| 7 | `timeout 5` | Next countdown starts from 4 | [ ] |
| 8 | `timeout 0`, `timeout 300` | Error message; clamped to 255 | [ ] |
| 9 | `on`, `off`, `auto` | Mode changes and LEDs follow | [ ] |
| 10 | SW3 presses | FORCE ON, FORCE OFF, AUTO, one change per press | [ ] |
| 11 | PIR in FORCE OFF | No change in state | [ ] |
| 12 | PIR edge counter | Increases by 2 per motion event (rise and fall) | [ ] |
| 13 | 60 s countdown with a stopwatch | About 59 to 60 s, no flips back to OCCUPIED | [ ] |

---

## Troubleshooting

- **No reaction to motion:** check the PIR power (VCC to `P5V_USB`, GND connected), the jumper cap on H, and wait 30 to 60 seconds after power-up. Test the code without the sensor by touching the PIR OUT wire to a `P3V3` pin (never 5V) for "motion" and a GND pin for "no motion".
- **Countdown restarts on its own:** the PIR output may be chattering. Check that the OUT wire is firmly seated at both ends, keep the sensor away from heat sources and sunlight, lower the sensitivity knob, and keep the wires short.
- **Nothing in the terminal:** confirm the COM port and 115200 baud, and make sure the debug session is running (press Resume).
- **Board Reset button shows a halted thread in the debugger:** click Resume, or use the debugger's Restart button instead.

---

## Notes

- Brightness levels and the default timeout are constants at the top of `occupancy_asm.s` (`DUTY_FULL`, `DUTY_IDLE`, `IDLE_TIMEOUT`).
- Register addresses are used directly in the assembly files (K66 reference manual); the pin choices are documented in the wiring table above.
