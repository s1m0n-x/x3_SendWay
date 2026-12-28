# x3_SendWay — Technical Reference & Wiki

[← Back to Overview (`README.md`)](README.md)

---

## 1. Supported Models & Auto-Detection

SendWay X3 automatically identifies the connected dashboard model from live CAN frames and displays it in the green topbar badge:

| Model | Auto-Detection | Display Modes | Special Lighting Codes | Notes |
|---|---|---|---|---|
| **Ninebot G3** | Rear light nibble `0x10` | `Walk`, `Eco`, `Drive`, `Sport` | Standard Off / On / Brake / Flash Brake | 4 riding profile slots |
| **Ninebot ZT3** | Rear light nibble `0x40` or `0x64` | `Walk`, `Eco`, `Drive`, `Sport` | `XLIGHT` (`0x64`) | 4 riding profile slots |
| **Ninebot GT3** | Mode `0x04` (`Race`) or nibble `0x50` | `Walk`, `Eco`, `Drive`, `Sport`, `Race` | `DRL` (`0x50`) | 4th profile slot displays as **`Race` / `S-Race`** and applies to Sport & Race |

- **Topbar Status Badges:**
  - **Left Badge (X3 Display Link):** Gray badge with red dot/text (`● X3 Offline`) when no display CAN frames arrive; green with detected model name (`● G3` / `● ZT3` / `● GT3`) when online.
  - **Right Badge (VESC Link):** Gray (`● Offline`) when VESC Tool is disconnected; green (`● VESC`) when connected.
  - **Orange `Unsaved` Badge:** Appears whenever you have uncommitted edits in `1. LISP CONFIG`.

---

## 2. VESC Tool Prerequisites

Configure these settings once in VESC Tool before riding:

| VESC Tool Setting | Required Value | Why |
|---|---|---|
| **VESC Firmware** | **v7+** | Uses `@const-start` flash-resident LispBM image & v7 extensions |
| **App Settings → General → App to Use** | **`ADC`** | LispBM detaches physical ADC pins (`app-adc-detach`) and injects CAN throttle/brake (`0.0–3.3 V`) |
| **App Settings → ADC → Control Type** | **`Current No Reverse Brake ADC2`** | Uses ADC1 for throttle and ADC2 for electric brake |
| **App Settings → ADC → CC Button** | **Enabled** *(if using Cruise)* | Required so VESC responds to LispBM cruise override |
| **App Settings → General → CAN Baudrate** | **`500K`** | Matches Ninebot X3 dashboard & original Ninebot BMS |
| **Dual Motor (optional)** | Unique CAN ID `> 0` on Slave VESC | Master sends speed & current limits to Slave via `can-cmd` |

> [!TIP]
> **Hardware Throttle/Brake Users:** If you prefer physical throttles wired directly to your VESC's ADC1/ADC2 pins instead of the X3 handlebar levers, enable **External ADC (Hardware)** in `1. LISP CONFIG`.

> [!CAUTION]
> **Spintend Ubox Safety & Native C Watchdog ([vedderb/bldc#974](https://github.com/vedderb/bldc/issues/974)):** On affected Spintend Ubox targets (FW 7.00: `75V / 80V / 85V / 100V / 126V`), the internal `Shutdown_ubox` thread calls `timeout_reset()` every `10 ms`. To mitigate this without custom firmware, SendWay X3 embeds an **independent 300 ms Native C Watchdog** (`native/x3_watchdog.c` → `qml/x3_watchdog.bin`, 564 B) running in its own ChibiOS thread outside LispBM: LispBM sends a 50 Hz heartbeat (`wd-kick`); if missed for `> 300 ms`, the C thread commands `10 A` brake current while moving (or `0 A` at standstill) on Master & Slave and only unlocks once throttle is neutral. **Always bench-test this fail-safe with the wheel off the ground** before riding on an affected Ubox, or use **External ADC (Hardware)**.

---

## 3. Tab 1 — `1. LISP CONFIG` (Settings Reference)

All settings are stored in VESC EEPROM (48 bytes across 16 slots, persisted across reboots). Saving and Factory Reset are **standstill-protected (`< 1 km/h`)** in both QML and LispBM.

### 3.1 Motor & CAN

| Setting | Default | Range / Options | Description |
|---|---|---|---|
| **Dual-Motor (Slave)** | `OFF` | `OFF` / `ON` | Enables Master + CAN Slave current/speed control, summed battery current, and max motor temp |
| **Slave CAN ID** | `0` | `0–254` | CAN ID of the front VESC. `0` strictly disables the slave — in Dual mode you must enter your Slave VESC's real CAN ID (`> 0`) |
| **CAN Watchdog** | `0.5 s` | `0.2–5.0 s` | Safety timeout: if X3 display frames stop arriving for longer than this duration, throttle, brake, and cruise immediately zero out |
| **External ADC (Hardware)** | `OFF` | `OFF` / `ON` | `OFF`: uses X3 CAN throttle & brake. `ON`: releases physical VESC ADC1/ADC2 inputs |

### 3.2 Police Mode & S-Mode Unlock

The scooter **always boots in Police / Standard Mode** and automatically locks back to Police Mode if the display turns off for `> 2 s` or if you hold **Throttle + Brake (`> 50 %`)** for the configured **Exit Hold Time**.

#### Unlock Method A — Mode Sequence
| Setting | Default | Description |
|---|---|---|
| **Sequence** | `E-D-S-D-S` | 3–8 mode steps using `W` (Walk), `E` (Eco), `D` (Drive), `S` (Sport/Race). No two identical consecutive modes allowed |
| **Trigger** | `Brake (CAN)` | Final confirmation input after the sequence: **Brake (> 50 %)** or **Horn** |
| **Precondition** | `OFF` | Optional extra lock: **Light must be ON** (for Brake trigger) or **Brake must be held** (for Horn trigger) |

#### Unlock Method B — Key Combo (Live Recording)
Record any **2–8 step** custom combination directly on your scooter (or build/edit it manually step-by-step):

| Input | Tap (`< Hold Threshold`) | Hold (`≥ Hold Threshold`) | Notes |
|---|---|---|---|
| **Horn** | ✅ | ✅ | Triggers `HOLD` immediately once held long enough |
| **Brake (`> 50 %`)** | ✅ | ✅ | Supports combos like *Hold Brake + Tap Horn* |
| **Throttle (`> 50 %`)** | ✅ | ✅ | Best combined with Brake or Park mode |
| **Turn L / Turn R** | ✅ | ✅ | Short toggle vs. left on past threshold |
| **Light** | ✅ | — | Toggle state change (brake-light flashes ignored) |
| **Walk / Eco / Drive / Sport** | ✅ | — | Mode switches (no two identical modes in a row) |

- **Hold Threshold:** `0.5 s` default (`0.3–1.5 s`).
- **Combo Timeout:** `4.0 s` inactivity between steps resets the input buffer automatically.
- **Live Recording:** Click **● Record**, perform your combo on the scooter (each detected step appears live as a colored chip), then click **■ Stop** (or auto-stops at 8/8 steps) and **Save Live (EEPROM)**.

#### Shared Unlock Controls
| Setting | Default | Options / Range | Description |
|---|---|---|---|
| **Speed Gate** | `Standstill (< 1 km/h)` | `Standstill` / `Rolling Window` / `Always allowed` | Controls at which wheel speed S-Mode unlock is accepted. **Rolling Window** (default `1–8 km/h`) only unlocks while pushing/rolling in that speed range — locked at standstill and full speed |
| **Exit Hold Time** | `0.50 s` | `0.10–5.00 s` | Hold Throttle + Brake (`> 50 %`) simultaneously to return to Police Mode immediately |

### 3.3 Riding Profiles (`Fahrprofile`)

8 independent slots — 4 green **Police Mode** profiles (`Walk`, `Eco`, `Drive`, `Sport`/`Race`) and 4 red **S-Mode** profiles (`S-Walk`, `S-Eco`, `S-Drive`, `S-Sport`/`S-Race`):

| Column | Unit / Range | Description |
|---|---|---|
| **Mode** | `100% R · Σ A` or `% R / % F · Σ A` | Live motor current distribution and total phase current (`Σ A`) |
| **Max Speed** | `1–255 km/h` | Applied to VESC `max-speed` (Master + Slave) |
| **Rear** | `0–255 A` | Master VESC `l-current-max` |
| **Front** | `0–255 A` | Slave VESC `l-current-max` (active only when Dual-Motor is enabled) |

### 3.4 Display & BMS

| Setting | Default | Options | Description |
|---|---|---|---|
| **Bypass Overspeed Warning** | `ON` | `OFF` / `ON` | Periodically injects a brief `1 km/h` frame when exceeding the dashboard's native limit so the display's built-in overspeed beep never triggers (cosmetic only) |
| **Freeze Battery ≥ 11 %** | `OFF` | `OFF` / `ON` | Floors the battery percentage sent to the display at `11 %` to prevent dashboard low-battery throttling |
| **Disable Profile Switching** | `OFF` | `OFF` / `ON` | Prevents dashboard mode changes from altering VESC speed/current limits |
| **Cruise** | `Via Display / App` | `Off` / `Via Display / App` / `Auto (5s steady gas)` | **Off:** ignores cruise. **Via Display / App:** accepts dashboard cruise (`0x06`). **Auto:** standalone VESC cruise — hold steady throttle for `5 s` at `≥ 5 km/h` to engage cruise + icon; tap brake or re-press throttle to disengage |
| **BMS** | `VESC BMS Emulation` | `VESC BMS Emulation` / `Original Ninebot BMS` | **VESC BMS Emulation:** emulates Ninebot BMS frames for custom batteries. **Original Ninebot BMS:** silences VESC BMS TX & J1939 so the stock Ninebot battery owns the bus while SendWay X3 passively reads live `V / A / SoC / Clock` |

---

## 4. Tab 2 — `2. DIAGNOSE` (Live Telemetry)

Polls at `500 ms` while open (and slows to `2000 ms` on `1. LISP CONFIG`, automatically pausing whenever VESC Tool is CAN-forwarding or scanning CAN devices):

- **Card 1 — Throttle, Brake, Battery & Temps:** Live analog CAN throttle & brake bars (`0–200` / `0.00–3.30 V`), pack voltage, total current (Master + Slave, or live Original Ninebot BMS), SoC `%`, and Master/Slave FET & motor temperatures.
- **Card 2 — X3 Display & Signals:** Active mode (`POLICE` / `S-MODE` + profile + active `km/h` & `A`), dashboard native limit, live status badges for **Indicator**, **Light**, **Horn**, **Throttle**, **Brake**, and **BMS Clock**.

---

## 5. Original Ninebot App & Hardware Notes

- **What keeps working via Ninebot App (Display BLE):** Display brightness, `km/h` vs. `mph`, auto-headlight / DRL / rear-light settings, clock sync, **AirLock / CodeLock** (dashboard sends `PARK` while locked, so VESC blocks throttle automatically), Apple Find My, and full battery stats when using **Original Ninebot BMS**.
- **What does not work via Ninebot App:** Motor power, acceleration, regen/E-brake, TCS, and zero-start (all handled by VESC). **Underglow** is not supported without the original ESC/VCU LED driver.
- **Firmware Updates:** Never run firmware updates from the Ninebot app. Neither ESC nor VCU/Display versions are spoofed by SendWay X3.
- **CAN Bus Termination:** A CAN bus should ideally measure ~`60 Ω` between `CAN-H` and `CAN-L` (two `120 Ω` terminators). On short scooter harnesses, VESC + Display + Stock BMS usually work out of the box, but check termination if you experience bus errors.

---

## 6. Architecture & CAN Protocol Summary

- **Memory Footprint:** Flash-resident LispBM image (`@const-start` + `(image-save)`) with zero-allocation pre-allocated runtime buffers (~215 B total RAM) plus a `564 B` STM32F4 PIC Native C Watchdog (`x3_watchdog.bin`, 12 B state + 512 B thread stack; console prints `[SENDWAY-X3] Ready (C-WD)` when active).
- **RX Standard IDs (11-bit, 500 kbit/s):** `0x100` (throttle, brake, drive/cruise mode, horn), `0x203` (riding profile), `0x20C` (indicators, rear light, native speed limit), plus passive `0x420` / `0x424` in Original Ninebot BMS mode.
- **TX Standard IDs (11-bit, 500 kbit/s):** `0x211`, `0x212` (speed, cruise ack, motor temp), `0x341–0x344`, `0x401`, plus optional BMS emulation `0x310–0x311`, `0x420–0x425`, `0x500–0x502`.
- **Extended IDs (29-bit J1939, Emulation mode only):** `0x18EC073E` / `0x18EB073E` → `0x1CEC3E07` (BMS clock time-sync), `0x18EF073E` → `0x18EF3E07` (voltage `0x8C` / current `0x8D` requests).

---

## 7. Troubleshooting

| Symptom | Cause / Fix |
|---|---|
| **`X3 Offline` (red badge) even with VESC connected** | Verify CAN Baudrate is `500K` in VESC Tool and check `CAN-H` / `CAN-L` wiring (try swapping H/L if no frames arrive). |
| **Throttle doesn't move motor** | Ensure **App to Use** is `ADC` (*Current No Reverse Brake ADC2*), **External ADC** is `OFF`, and the dashboard is in `DRIVE` (not `PARK` / AirLock). |
| **Cruise Control doesn't engage** | Enable **CC Button** under *VESC Tool → App Settings → ADC*, and select `Via Display / App` or `Auto (5s steady gas)` in `1. LISP CONFIG`. |
| **`Save Live (EEPROM)` button is disabled** | Check for red validation messages (Slave CAN ID `= 0` in Dual mode, invalid sequence/combo, `Max < Min` in Rolling Window, Exit Hold `< 0.10 s`, or wheel moving `≥ 1 km/h`). |
| **Original Ninebot battery shows wrong SoC or errors** | Switch **BMS** to `Original Ninebot BMS` and save — never run `VESC BMS Emulation` alongside a real Ninebot battery on the same CAN bus. |
| **Motor keeps spinning after stopping LispBM on Spintend Ubox** | Known upstream Ubox firmware bug ([vedderb/bldc#974](https://github.com/vedderb/bldc/issues/974)). Do not use CAN Software ADC on affected Ubox targets — switch to **External ADC (Hardware)**. |
