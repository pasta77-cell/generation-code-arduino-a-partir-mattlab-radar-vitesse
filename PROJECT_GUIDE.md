# Complete Technical Guide: Radar Vitesse (MATLAB / Simulink / Arduino Uno)

This guide walks through **every file**, **every function**, **every Simulink block**, and **how timing ("the clock") works** across the entire project in 

---

## 1. Big-Picture System Architecture

The project has two halves that work together:
1. **Embedded Arduino Uno Firmware (built from Simulink):** Runs autonomously on the Arduino Uno at **20 Hz (every 0.05 s)**, reads the two HC-SR04 sensors, computes speed, drives the LEDs, buzzer, and I2C 16x2 LCD, and sends a 4-byte binary packet over USB Serial whenever an object completes a pass.
2. **PC MATLAB Logger (`radar_logger.m`):** Listens on the USB Serial port (`9600` baud), decodes each 4-byte packet, updates the live `radar_db` table in MATLAB's Workspace, and saves every measurement to `radar_database.csv` and `radar_database.mat`.

```mermaid
flowchart LR
    subgraph HW_IN["Inputs (Arduino Uno)"]
        S1["HC-SR04 #1 Entry<br/>TRIG D2 / ECHO D3"]
        S2["HC-SR04 #2 Exit (30 cm)<br/>TRIG D4 / ECHO D5"]
        MT["MODE_TEST Constant<br/>(false = real, true = bench)"]
    end

    subgraph CORE["Simulink Fixed-Step @ 0.05 s (20 Hz)"]
        RC["RadarController<br/>(MATLAB Function:<br/>radar_controller.m)"]
    end

    subgraph HW_OUT["Outputs (Arduino Uno)"]
        LCD["LCD_I2C_16x2<br/>(I2C_LCD_Display.m +<br/>MW_I2C_LCD.cpp)<br/>SDA=A4, SCL=A5"]
        G["LED_Verte_D8 (D8)<br/>Normal <= 3.0 km/h"]
        R["LED_Rouge_D9 (D9)<br/>+ LED_Uno_D13 (D13)<br/>Exces > 3.0 km/h"]
        B["Buzzer_D10 (D10)<br/>Exces > 3.0 km/h"]
        SER["SendToLaptop<br/>(Enabled Subsystem:<br/>SerialTransmit_Port0)<br/>9600 baud USB"]
    end

    subgraph PC["Laptop (MATLAB)"]
        LOG["radar_logger.m"]
        DB["radar_db Workspace<br/>radar_database.csv<br/>radar_database.mat"]
    end

    S1 -->|d1 meters| RC
    S2 -->|d2 meters| RC
    MT -->|boolean| RC

    RC -->|vmes, rouge, envoi| LCD
    RC -->|vert| G
    RC -->|rouge| R
    RC -->|buzzer| B
    RC -->|envoi Enable + packet| SER
    SER -->|4-byte frame 0xAA hi lo ex| LOG
    LOG --> DB
```

---

## 2. Did We Use a Clock? How Timing Actually Works

> [!IMPORTANT]
> **There is NO Simulink `Clock` block in the model.** Instead, timing is handled cleanly by three layers working together: Simulink's **Fixed-Step Discrete Solver**, the **Arduino AVR hardware timer scheduler**, and an **integer tick counter `n`** inside `radar_controller.m`.

### Layer 1: Simulink Fixed-Step Discrete Solver (`0.05 s` = 20 Hz)
In [build_radar_arduino_model.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/build_radar_arduino_model.m#L74-L78), we configure the model solver as:
- `SolverType = "Fixed-step"`
- `Solver = "FixedStepDiscrete"`
- `FixedStep = "0.05"` (50 milliseconds per tick = 20 steps per second)
- `StopTime = "inf"` (runs forever on the Arduino)

### Layer 2: Arduino Hardware Timer Interrupt (`arduinoAVRScheduler.cpp`)
When Simulink compiles [radar_vitesse_arduino.slx](file:///home/dev77/Documents/MATLAB/RadarVitesse/radar_vitesse_arduino.slx) for the Arduino Uno (ATmega328P at 16 MHz), the Simulink Arduino Support Package links `arduinoAVRScheduler.cpp`. It programs an **AVR hardware timer interrupt** to fire every **50 ms**, calling the generated `radar_vitesse_arduino_step()` function at a steady 20 Hz rate.

### Layer 3: Software Tick Counter (`persistent n`) in `radar_controller.m`
Inside [radar_controller.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/radar_controller.m#L30-L43), every time the 50 ms step runs, we execute:
```matlab
n = n + uint32(1);
```
Every timer in the system is derived from `n` and `TS = 0.05`:
- **Speed measurement ($\Delta t$):**
  - When HC-SR04 #1 triggers, we save `n1 = n`.
  - When HC-SR04 #2 triggers, elapsed ticks = `dt = double(n - n1)`, so elapsed seconds = `max(dt, 1.0) * 0.05`.
  - Speed formula:
    $$v = \frac{D}{\max(n - n_1, 1) \times T_s} \times 3.6 = \frac{0.30}{\Delta t} \times 3.6 \text{ km/h}$$
- **3.0 s LED & Buzzer hold timer (`reste_led`):**
  - Set to `round(T_LED / TS) = round(3.0 / 0.05) = 60` ticks when a pass completes.
  - Decremented by `1` every 50 ms step while `reste_led > 0`.
- **5.0 s Sensor-2 timeout (`T_TIMEOUT`):**
  - Checks `double(n - n1) * 0.05 > 5.0` (100 ticks). If Sensor #2 never triggers, it resets to State 0.
- **4.0 s Bench-test timer (`n_test`):**
  - Increments every step; triggers a simulated car whenever `n_test >= 80` (`80 * 0.05 = 4.0 s`).

**Why use `uint32` tick counting instead of a Simulink `Clock` block?**
- Exact integer arithmetic (no floating-point drift over long uptime).
- Very small RAM/CPU footprint on the 8-bit ATmega328P.
- A `uint32` counter at 20 Hz runs for over **6.8 years** before overflowing.

### Microsecond Hardware Timing (Inside Low-Level Drivers)
Two hardware drivers also perform short microsecond timing internally during their C++ calls:
- **HC-SR04 (`MW_Ultrasonic.cpp`, built into Simulink):** Sends a 10 µs pulse on `TRIG` and measures the `ECHO` pulse duration in microseconds (`pulseIn`), then converts echo time to meters (`d = echo_us * 0.000343 / 2`).
- **I2C LCD (`MW_I2C_LCD.cpp`, custom):** Uses `delay()` / `delayMicroseconds()` strictly for the HD44780 LCD enable pulse (`2 µs` / `50 µs`) and power-on reset sequence (`50 ms` / `4.5 ms`).

---

## 3. Simulink Blocks Used & Exact Wiring

### Top-Level Blocks in [radar_vitesse_arduino.slx](file:///home/dev77/Documents/MATLAB/RadarVitesse/radar_vitesse_arduino.slx) (10 Blocks)

| # | Block Name | Simulink Block / Library | Key Parameters | Role |
|---|---|---|---|---|
| 1 | `HC_SR04_1_Entry` | `arduinosensorlib/Ultrasonic Sensor` | `NumSignalPins=2`, `TrigPin=2`, `EchoPin=3`, `SampleTime_=0.05` | Reads Entry ultrasonic sensor distance `d1` in meters. |
| 2 | `HC_SR04_2_Exit` | `arduinosensorlib/Ultrasonic Sensor` | `NumSignalPins=2`, `TrigPin=4`, `EchoPin=5`, `SampleTime_=0.05` | Reads Exit ultrasonic sensor distance `d2` in meters (30 cm away). |
| 3 | `MODE_TEST` | `simulink/Sources/Constant` | `Value=false`, `OutDataTypeStr=boolean`, `SampleTime=0.05` | Selects real sensors (`false`) vs simulated bench test (`true`). |
| 4 | `RadarController` | `simulink/User-Defined Functions/MATLAB Function` | Embeds `radar_controller.m` | Runs the 3-state speed-trap state machine, LED/buzzer timer, and serial packet builder. |
| 5 | `LCD_I2C_16x2` | `simulink/User-Defined Functions/MATLAB System` | `System='I2C_LCD_Display'`, `I2CAddress=0` (auto `0x27`/`0x3F`) | Drives the 16x2 I2C LCD on `SDA=A4`, `SCL=A5` whenever `envoi` pulses `true`. |
| 6 | `LED_Verte_D8` | `arduinolib/Digital Output` | `pinNumber=8` | Drives the Green LED (`1` when `v <= 3.0 km/h` for 3 s). |
| 7 | `LED_Rouge_D9` | `arduinolib/Digital Output` | `pinNumber=9` | Drives the Red LED (`1` when `v > 3.0 km/h` for 3 s). |
| 8 | `LED_Uno_D13` | `arduinolib/Digital Output` | `pinNumber=13` | Mirrors `LED_Rouge_D9` onto the Uno's built-in onboard `"L"` LED. |
| 9 | `Buzzer_D10` | `arduinolib/Digital Output` | `pinNumber=10` | Drives the 5V active buzzer (`1` when `v > 3.0 km/h` for 3 s; digital 5V, no PWM). |
| 10 | `SendToLaptop` | `simulink/Ports & Subsystems/Enabled Subsystem` | Triggered by `Enable` port (`envoi`) | Executes **only** on the single step when a car finishes passing, preventing serial flooding. |

### Inside `SendToLaptop` Subsystem (3 Blocks)
| Block Name | Simulink Block / Library | Key Parameters | Role |
|---|---|---|---|
| `packet` | `Inport` | `1x4 uint8` vector | Receives `[170, hi_byte, lo_byte, exces]`. |
| `Enable` | `EnablePort` | Triggered by `RadarController/5` (`envoi`) | Gates transmission so only 1 packet is sent per pass. |
| `SerialTransmit_Port0` | `arduinolib/Serial Transmit` | `portNumber=0`, `sendmode=write`, `header=[]`, `terminator=[]` | Sends the raw 4 bytes over Arduino USB Serial (TX/RX pins D0/D1) at 9600 baud. |

### Top-Level Signal Connections
- `HC_SR04_1_Entry/1` → `RadarController/1` (`d1`)
- `HC_SR04_2_Exit/1` → `RadarController/2` (`d2`)
- `MODE_TEST/1` → `RadarController/3` (`mode_test`)
- `RadarController/1` (`vmes`) → `LCD_I2C_16x2/1` (`vmes`)
- `RadarController/2` (`vert`) → `LED_Verte_D8/1`
- `RadarController/3` (`rouge`) → `LED_Rouge_D9/1`, `LED_Uno_D13/1`, **and** `LCD_I2C_16x2/2` (`exces` — on the detection tick `rouge` equals `exces`)
- `RadarController/4` (`buzzer`) → `Buzzer_D10/1`
- `RadarController/5` (`envoi`) → `SendToLaptop/Enable` **and** `LCD_I2C_16x2/3` (`trigger`)
- `RadarController/6` (`packet`) → `SendToLaptop/1` (`packet`)

### Difference in [radar_vitesse_bench_test.slx](file://MATLAB/RadarVitesse/radar_vitesse_bench_test.slx)
Identical structure except:
- `HC_SR04_1_Entry` and `HC_SR04_2_Exit` are replaced by two `Constant` blocks (`SimSensor1_Stub = 0`, `SimSensor2_Stub = 0`) so floating unconnected ECHO pins don't stall `pulseIn()` for 1 second.
- `MODE_TEST` is set to `true`, so `RadarController` alternates simulated passes of `1.50 km/h` (NORMAL) and `3.60 km/h` (EXCES) every 4 seconds (testing LEDs, buzzer, LCD, and serial logger without ultrasonic sensors).

---

## 4. State Machine Inside `RadarController`

```mermaid
stateDiagram-v2
    [*] --> State0_WaitEntry
    State0_WaitEntry: State 0 - Wait for Entry (HC-SR04 #1)
    State1_WaitExit: State 1 - Wait for Exit (HC-SR04 #2)
    State2_Hold: State 2 - Hold & Cooldown (3.0 s)

    State0_WaitEntry --> State1_WaitExit: s1 true (0.02 m < d1 < 0.20 m)<br/>save n1 = n
    State1_WaitExit --> State2_Hold: s2 true (0.02 m < d2 < 0.20 m)<br/>compute vit, exces, reste_led=60, envoi=true
    State1_WaitExit --> State0_WaitEntry: (n - n1)*0.05 > 5.0 s (timeout)
    State2_Hold --> State0_WaitEntry: reste_led == 0 AND ~s1 AND ~s2
```

---

## 5. File-by-File & Function-by-Function Reference

### A. MATLAB & C/C++ Source Files Created/Edited

#### 1. [radar_controller.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/radar_controller.m)
The brain of the radar (embedded into Simulink's `RadarController` MATLAB Function block, `#codegen`-compatible).
- **`radar_controller(d1, d2, mode_test)`** → returns `[vmes, vert, rouge, buzzer, envoi, packet]`:
  - **Constants:** `TS = 0.05`, `D = 0.30` (30 cm), `LIMITE = 3.0` (km/h), `SEUIL = 0.20` (20 cm), `D_MIN = 0.02` (2 cm), `T_LED = 3.0` s, `T_TIMEOUT = 5.0` s.
  - **Persistent variables (memory across 50 ms steps):** `etat`, `n`, `n1`, `vit`, `reste_led`, `exces`, `n_test`, `test_toggle`.
  - **Mode switch:**
    - If `mode_test == true`: alternates `1.50 km/h` (NORMAL) and `3.60 km/h` (EXCES) every `80` steps (`4.0 s`).
    - If `mode_test == false`: runs the 3-state FSM (`etat = 0, 1, 2`) using `s1 = (d1 > 0.02) && (d1 < 0.20)` and `s2 = (d2 > 0.02) && (d2 < 0.20)`.
  - **Serial frame encoder:** Clamps speed to `[0, 655.35]`, multiplies by 100 into a `uint16` (`speed_x100`), splits into big-endian `hi_byte` and `lo_byte`, and packs `[uint8(170), hi_byte, lo_byte, uint8(exces)]` (`170 = 0xAA` sync header).

---

#### 2. [build_radar_arduino_model.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/build_radar_arduino_model.m)
Programmatically generates both `.slx` Simulink models from scratch (making the project portable across Linux/Windows and different MATLAB versions).
- **`build_radar_arduino_model(modeTest, serialPort)`** *(main function)*:
  - Verifies the Simulink Support Package for Arduino Hardware (`which("arduinolib")`).
  - Creates a fresh model (`radar_vitesse_arduino` or `radar_vitesse_bench_test`), configures `HardwareBoard = "Arduino Uno"`, `FixedStepDiscrete`, `FixedStep = 0.05`, `StopTime = inf`, automatic COM port detection, and `Serial0_baud_rate = 9600`.
  - Adds all input blocks, loads `radar_controller.m` text into the `RadarController` Stateflow `EMChart`, adds `LCD_I2C_16x2`, digital outputs (`D8`, `D9`, `D13`, `D10`), and the `SendToLaptop` Enabled Subsystem, wires all lines, and saves the `.slx`.
- **`findArduinoBlock(libList, namePattern)`**: Searches `arduinolib` / `arduinosensorlib` by regex so the script works even when block paths differ between MATLAB releases.
- **`configureUltrasonicBlock(blk, trigPin, echoPin, sampleTime)`**: Sets 2-pin mode (`TRIG`, `ECHO`) and `0.05 s` sample time on an HC-SR04 block.
- **`configureDigitalOutBlock(blk, pinNum)`**: Sets the Arduino digital pin number (`8`, `9`, `10`, `13`).
- **`configureSerialTxBlock(blk, portNum)`**: Configures `Serial Transmit` on Port 0 in raw `write` mode with no header/terminator (since `packet` already carries `0xAA`).
- **`setIfPresent(blk, dialogNames, candidates, val)`**: Cross-release helper that matches whichever dialog parameter name a MATLAB release uses.
- **`ternary(cond, a, b)`**: Simple inline conditional helper for console printout.

---

#### 3. [I2C_LCD_Display.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/I2C_LCD_Display.m)
Custom Simulink System Object (`classdef I2C_LCD_Display < matlab.System & coder.ExternalDependency`) that bridges Simulink to our C++ I2C LCD driver.
- **Property:** `I2CAddress (1,1) uint8 = 0` (`0` = auto-detect `0x27` / `0x3F`).
- **`I2C_LCD_Display(varargin)`**: Constructor supporting name-value properties.
- **`setupImpl(obj)`**: Runs once at Arduino startup; includes `MW_I2C_LCD.h` and calls `coder.ceval('MW_I2C_LCD_Init', uint8(obj.I2CAddress))`.
- **`stepImpl(~, speedKmh, isOverspeed, trigger)`**: Runs every 50 ms step; includes `MW_I2C_LCD.h` and, **only when `logical(trigger)` is true**, calls `coder.ceval('MW_I2C_LCD_ShowSpeed', double(speedKmh), uint8(isOverspeed))`.
- **Simulink block interface methods:** `getNumInputsImpl` (`3`), `getNumOutputsImpl` (`0`), `getInputNamesImpl` (`{'vmes','exces','trigger'}`), `isInputSizeMutableImpl` (`false`), `getIconImpl`, `getSimulateUsingImpl`, `showSimulateUsingImpl`, `getHeaderImpl`.
- **External codegen dependency methods (`coder.ExternalDependency`):**
  - `getDescriptiveName`, `isSupportedContext` (`'rtw'` or `'sfun'`).
  - **`updateBuildInfo(buildInfo, context)`**: Calls MathWorks' official `codertarget.arduinobase.internal.arduinoI2CWrite.updateBuildInfo(buildInfo, context)` (which automatically adds `<Wire.h>` and links `libcomm.a`!), then adds `MW_I2C_LCD.h` and `MW_I2C_LCD.cpp` to the AVR build.

---

#### 4. [MW_I2C_LCD.h](file:///home/dev77/Documents/MATLAB/RadarVitesse/MW_I2C_LCD.h) & [MW_I2C_LCD.cpp](file:///home/dev77/Documents/MATLAB/RadarVitesse/MW_I2C_LCD.cpp)
Self-contained C/C++ driver for any standard **16x2 HD44780 LCD with PCF8574 I2C backpack** (`RS=0x01`, `EN=0x04`, `BL=0x08`, `D4..D7=high nibble`). Uses only Arduino's built-in `<Wire.h>` — zero external libraries needed.
- **`MW_I2C_LCD.h`**: Declares `MW_I2C_LCD_Init` and `MW_I2C_LCD_ShowSpeed` with `extern "C"` linkage for Arduino builds, and no-op stub macros during MATLAB desktop/MEX simulation.
- **`MW_I2C_LCD.cpp` public functions:**
  - **`MW_I2C_LCD_Init(uint8_T i2cAddr)`**: Starts `Wire` at 100 kHz, auto-probes `0x27` then `0x3F` (if unplugged, sets `g_lcdReady = 0` so the radar never blocks), executes the HD44780 4-bit initialization sequence, turns backlight ON, and prints `"RADAR VITESSE   "` / `"Lim: 3.0 km/h   "`.
  - **`MW_I2C_LCD_ShowSpeed(real_T speedKmh, uint8_T isOverspeed)`**: Clamps speed to `[0, 999.99]`, converts to integer `whole` and `frac` hundredths (because AVR `snprintf` disables `%f` by default!), formats `"Vit:%3u.%02u km/h "`, and overwrites Row 0 + Row 1 (`"Statut: NORMAL  "` or `"EXCES! >3.0 km/h"`) with zero clear flicker.
- **`MW_I2C_LCD.cpp` internal static helpers:**
  - `lcdProbeAddress`: Tests if an I2C address ACKs.
  - `lcdWriteExpander`: Writes 1 byte + backlight bit over I2C to PCF8574.
  - `lcdPulseEnable`: Pulses the HD44780 `EN` pin (`2 µs` high, `50 µs` low).
  - `lcdWrite4Bits`: Sends one 4-bit nibble + enable strobe.
  - `lcdSendByte`: Splits an 8-bit command/character into high nibble then low nibble.
  - `lcdCommand` / `lcdWriteChar`: Wrapper for command (`RS=0`) vs character (`RS=1`).
  - `lcdPrintRow`: Moves DDRAM cursor (`0x80` for row 0, `0xC0` for row 1) and writes exactly 16 space-padded characters.

---

#### 5. [radar_logger.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/radar_logger.m)
Runs in MATLAB on your laptop to capture every pass from the Arduino Uno into a persistent database.
- **`radar_logger(port, baudRate, limitKmh, maxRecords)`** *(main function, defaults: auto port, `9600` baud, `3.0` km/h, `inf` records)*:
  - Loads existing `radar_database.mat` (or creates a new table), publishes `radar_db` to MATLAB's base Workspace, opens `serialport`, waits 2 s for Arduino auto-reset, flushes stale bytes, then loops waiting for sync byte `170` (`0xAA`) + 3 payload bytes `[hi, lo, exces]`.
  - Reconstructs `speedKmh = double(bitor(bitshift(hiByte, 8), loByte)) / 100.0`, timestamps it, appends to `radar_db`, prints a formatted row in Command Window, and immediately saves both `radar_database.csv` and `radar_database.mat`.
- **`detectArduinoPort()`**: Cross-platform auto-detection (prefers non-`COM1` on Windows; `ttyACM`/`ttyUSB`/`usbmodem` on Linux/macOS).
- **`makeEmptyTable()`**: Initializes the 7-column typed MATLAB table (`ID`, `Timestamp`, `Vitesse_kmh`, `Limite_kmh`, `Statut`, `LED`, `Buzzer`).
- **`saveDatabase(radar_db, csvPath, matPath)`**: Writes CSV via `writetable` and MAT via `save`.
- **`closePort(sp)`**: Registered via `onCleanup` so pressing `Ctrl+C` cleanly releases the serial port.

---

#### 6. [test_radar_logic.m](file:///home/dev77/Documents/MATLAB/RadarVitesse/test_radar_logic.m)
Offline automated unit-test suite verifying `radar_controller.m` in MATLAB without needing hardware.
- **`test_radar_logic()`**: Runs 5 assertion-checked scenarios:
  1. **Test 1 (Normal speed):** `12 ticks` (`0.60 s`) over `0.30 m` → exact `1.80 km/h <= 3.0` → Green LED ON for 60 ticks (3.0 s), Red & Buzzer OFF, `envoi` pulses once, packet decodes to `1.80` & `exces=0`.
  2. **Test 2 (Overspeed):** `6 ticks` (`0.30 s`) over `0.30 m` → exact `3.60 km/h > 3.0` → Red LED + Buzzer ON, Green OFF, packet decodes to `3.60` & `exces=1`.
  3. **Test 3 (Timeout recovery):** Waits `5.25 s` after S1 with no S2 → verifies clean reset to State 0 and valid measurement on the next pass.
  4. **Test 4 (Noise/blind-zone rejection):** Feeds `0.0, 0.01, 0.02, 0.20, 0.50, Inf, NaN` → verifies zero false triggers.
  5. **Test 5 (`MODE_TEST` bench mode):** Runs 160 ticks with `mode_test = true` → verifies alternating `1.50 km/h` (NORMAL) and `3.60 km/h` (EXCES) events.

---

#### 7. Documentation & Data Files


---

### B. Auto-Generated Simulink / AVR Build Files (Do Not Edit Manually)
- **`radar_vitesse_arduino.slx` / `radar_vitesse_bench_test.slx`**: Simulink model files generated by `build_radar_arduino_model.m`.
- **`radar_vitesse_arduino_ert_rtw/` & `radar_vitesse_bench_test_ert_rtw/`**: C/C++ source code, Makefile (`.mk`), and object files (`.o`) auto-generated by Embedded Coder / Simulink Coder for AVR.
- **`*.elf` / `*.hex` / `*.eep`**: Compiled ATmega328P executable & flash image uploaded to the Arduino Uno by `avrdude`.
- **`*.slxc` & `slprj/`**: Simulink build cache folders used to speed up incremental rebuilds.
