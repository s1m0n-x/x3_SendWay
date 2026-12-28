<table cellspacing="0" cellpadding="0"><tr><td><font color="#f2741f" size="6"><b>SendWay X3</b></font></td><td valign="top" style="padding-left:6px; padding-top:2px;"><font color="#f59e3d" size="2"><b>v0.1-alpha</b></font> <font color="#ef4444" size="2"><b>(untested)</b></font></td></tr></table>

All-in-One VESC Package for **X3-Series (G3 / GT3 / ZT3)** displays directly on a VESC (STM32) over **CAN** — no ESP32 or VESC Express required:

* **<font color="#f2741f">Lisp Configurator:</font>** Live EEPROM config with <font color="#86efac">**Standard Mode**</font> (always active on boot / display off) & <font color="#fca5a5">**S-Mode**</font> riding profiles for all 4 X3 modes (`Walk`/`Eco`/`Drive`/`Sport`), customizable unlock via mode sequence or live-recorded **Key Combo** (Tap vs. Hold) + configurable speed gate (standstill / rolling window / any) & Throttle+Brake hold-exit, Single/Dual-Motor support (Master + CAN Slave speed & current split), standalone **Auto-Cruise** (independent of app region locks), Overspeed-Warning bypass, Battery ≥ 11 % freeze, and **VESC BMS Emulation** vs. **Original Ninebot BMS**.
* **<font color="#f2741f">Live Diagnostics:</font>** Live X3 CAN Link status (`ONLINE` / `OFFLINE` + auto model detection `G3` / `ZT3` / `GT3`), active X3 profile (`Walk`/`Eco`/`Drive`/`Sport`/`Race`), indicator/rear-light/horn state, CAN throttle & brake bars, total battery telemetry, Master/Slave temperatures, and BMS clock.

<font color="#f59e3d"><b>Note:</b></font> VESC reads all display button states (indicators, rear light, horn, brake, modes) over CAN for live diagnostics and S-Mode unlock, but cannot physically drive rear turn signals, brake light, or horn without an external CAN light controller.<br>
<font color="#38bdf8"><b>Original Ninebot App:</b></font> Remains usable via the display's BLE for display settings, lighting, clock sync, and AirLock/CodeLock (do <b>not</b> run firmware updates from the Ninebot app).<br>
<font color="#38bdf8"><b>Requirements:</b></font> VESC Firmware <b>v7+</b>, CAN Baudrate <b>500 kbit/s</b>, App to Use: <b>ADC</b> (<i>Current No Reverse Brake ADC2</i>), Single- or Dual-Motor VESC.<br>
<font color="#ef4444"><b>Spintend Ubox / Watchdog:</b></font> Includes an independent <b>300 ms Native C Watchdog</b> (outside LispBM, mitigates <a href="https://github.com/vedderb/bldc/issues/974" style="color:#fca5a5;">vedderb/bldc#974</a> on FW 7.00 Ubox targets). Still <b>untested</b> — bench-test with wheel lifted or use <b>External ADC (Hardware)</b>.<br>
<font color="#fca5a5"><b>Safety Notice:</b></font> Config writes &amp; factory reset are standstill-protected (<code>&lt; 1 km/h</code>). Always test riding profiles safely off public roads; S-Mode is for private property use only.

<hr/>

<p><font color="#8b8b94">Credits: X3 CAN protocol &amp; original bridge by</font> <a href="https://scooter-labs.com/"><b><font color="#ff4d6d">Fi</font><font color="#f59e0b">nn</font> <font color="#22c55e">Te</font><font color="#38bdf8">w</font><font color="#a855f7">s</font></b></a> <font color="#8b8b94">(VESC2X3Bridge, GPLv3)</font></p>

<p><font color="#8b8b94">Made with</font> <font color="#ef4444">❤</font><font color="#8b8b94">, 🧠 &amp;</font> <font color="#f3f3f5"><b>AI</b></font><font color="#8b8b94">, by:</font> <a href="https://t.me/s1m0n_x"><b><font color="#ff4d6d">s</font><font color="#f59e0b">1</font><font color="#22c55e">m</font><font color="#38bdf8">0</font><font color="#a855f7">n</font></b></a></p>
