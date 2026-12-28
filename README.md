# x3_SendWay

**All-in-One VESC Package (`SendWayX3.vescpkg`) for Ninebot X3-Series (G3 / GT3 / ZT3) Displays — running directly on your STM32 VESC over CAN.**

Replace the stock Ninebot ESC with a Single- or Dual-Motor VESC while keeping your original X3 dashboard, throttle, brake, buttons, and even the Ninebot app working seamlessly — **no ESP32, no VESC Express, and no extra bridge hardware required**.

> [!WARNING]
> **Status: `v0.1-alpha (untested)`** — Statically verified against VESC Firmware v7 and the Ninebot X3 CAN protocol, awaiting first full live hardware validation. Always bench-test with the wheel off the ground before riding!

> [!CAUTION]
> **Spintend Ubox Safety & Built-In Native C Watchdog (`vedderb/bldc#974`):** Affected **Spintend Ubox** firmwares (FW 7.00: `75V / 80V / 85V / 100V / 126V`) run an internal `Shutdown_ubox` thread that resets the VESC motor timeout every `10 ms`, which can leave Software-ADC throttle active if LispBM crashes. **SendWay X3 includes an independent 300 ms Native C Watchdog (`native/x3_watchdog.c`)** running outside the LispBM VM (50 Hz heartbeat → commands `10 A` brake current on Master & Slave if missing > 300 ms, re-enables only at neutral throttle). Because `v0.1-alpha` is **untested**, always verify the watchdog on a bench with the wheel lifted off the ground first, or use **External ADC (Hardware)**.

---

## Why SendWay X3?

| Area | External Bridge (ESP32 / VESC Express) | SendWay X3 (`SendWayX3.vescpkg`) |
|---|---|---|
| **Extra Hardware** | Requires separate ESP32-S3 or VESC Express board + wiring | **Zero extra hardware** — runs directly on your STM32 VESC |
| **Setup & Configuration** | Separate firmware flashing, code edits, or web portal | **Plug-and-play VESC Package** with live GUI inside VESC Tool (Desktop & Android) |
| **Riding Profiles** | Basic speed/mode mapping | **4 Police/Standard Modes + 4 S-Modes** (`Walk`, `Eco`, `Drive`, `Sport` / `Race`) with live Single & Dual-Motor `km/h` + `A` split |
| **S-Mode Unlock** | Fixed or code-defined | **Mode Sequence** *or* **Live-Recorded Key Combo** (distinguishes short `TAP` vs. `HOLD`) + configurable **Speed Gate** (Standstill / Rolling Window `min–max km/h` / Always) |
| **Cruise Control** | Depends on Ninebot app region locks | **3 modes:** Off, Via Display/App, or **Standalone Auto-Cruise** (5 s steady throttle ≥ 5 km/h — works even on EU-locked dashboards) |
| **Battery / BMS** | Fixed emulation or manual code switch | **1-click switch:** `VESC BMS Emulation` (custom packs) or `Original Ninebot BMS` (live `V / A / SoC / Clock` passthrough) |
| **Throttle & Brake** | CAN only or custom code | **CAN Throttle & Brake** by default, plus optional **External Hardware ADC** toggle |

---

## Key Features at a Glance

- **Direct X3 CAN Integration:** Connects straight to your VESC's 500 kbit/s CAN bus and automatically detects **G3**, **ZT3**, and **GT3** displays.
- **Always Safe on Boot:** Starts in **Police / Standard Mode** every time you power on or turn the display off. Instant exit from S-Mode by holding **Throttle + Brake** (default `0.50 s`).
- **Record Your Own Unlock Combo:** Press **Record** in VESC Tool and enter any 2–8 step combination on your scooter (Horn, Brake, Throttle, Turn L/R, Light, or Mode switches) — automatically distinguishing short taps from long holds.
- **Rolling-Window Speed Gate:** Optionally restrict S-Mode unlock so it *only* works while the wheel is rolling inside a custom window (e.g. `1–8 km/h`) — completely locked at standstill and at cruising speed.
- **Single & Dual-Motor Ready:** Defaults to Single Motor (`Slave CAN ID = 0`). Enable Dual Motor to control Master + CAN Slave speed limits, per-motor current split (`% R / % F · Σ A`), summed battery current, and hottest motor temperature.
- **Standalone Auto-Cruise:** Enjoy smooth VESC cruise control even when the Ninebot app hides the cruise toggle in your region.
- **Original Ninebot App Stays Usable:** Because Bluetooth lives inside the X3 display, you can keep using the official Ninebot app for display settings, lighting, clock sync, and AirLock / CodeLock.

---

## Quick Start

> [!IMPORTANT]
> **Requirements:** VESC Firmware **v7+**, CAN Baudrate **500 kbit/s**, App to Use set to **ADC** (*Current No Reverse Brake ADC2*), Single- or Dual-Motor VESC.

1. **Prepare VESC:** In VESC Tool, set **CAN Baudrate** to `500K` and **App to Use** to `ADC` (*Current No Reverse Brake ADC2*). If you plan to use Cruise Control, also enable **CC Button** under *App Settings → ADC*.
2. **Install Package:** Download **`SendWayX3.vescpkg`** from the **[Releases](https://github.com/s1m0n-x/x3_SendWay/releases)** page, open **VESC Packages → Load Custom** in VESC Tool, and click **Install**.
3. **Wire CAN:** Connect `CAN-H` and `CAN-L` from your X3 display (and optionally your original Ninebot battery) to the VESC CAN bus.
4. **Configure Live:** Open the **SendWay X3** tab in VESC Tool, adjust your profiles, unlock combo, and BMS mode in **1. LISP CONFIG**, and click **Save Live (EEPROM)** at standstill.

> [!NOTE]
> **Buttons vs. Physical Lights:** VESC reads all display button states (turn signals, light, horn, brake, throttle, modes) over CAN for live diagnostics and S-Mode unlock, but a VESC has no 12 V / LED power outputs to physically drive rear turn signals, brake light, or horn. To power those, attach any passive CAN light controller to the same 500 kbit/s bus.

> [!CAUTION]
> **Original Ninebot App:** Never start a **firmware update** from the Ninebot app while a VESC is installed — ESC updates will fail and dashboard updates could change the CAN protocol.

---

## Documentation & Wiki

For the complete user manual, all settings explained, model differences (`G3` / `ZT3` / `GT3`), BMS setup, and troubleshooting, see:

- **[Technical Reference & Wiki (`REFERENCE.md`)](REFERENCE.md)** — Full configuration guide, Key-Combo Recorder walkthrough, Cruise Control & BMS details, CAN bus notes, and FAQ.

---

## Safety Disclaimer

This project is intended for **experimental and private property use**. Always test new riding profiles, current limits, and cruise settings safely with the wheel lifted off the ground first. S-Mode is strictly for private property use only. You are solely responsible for complying with local road laws and vehicle regulations. Use at your own risk.

---

## Credits

- X3 CAN protocol & original bridge by **[Finn Tews](https://scooter-labs.com/)** (*VESC2X3Bridge*, GPLv3)
- Made with ❤️, 🧠 & **AI**, by **[s1m0n](https://t.me/s1m0n_x)**
