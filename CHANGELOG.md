# Changelog — SendWay X3 (`SendWayX3.vescpkg`)

## [2027-01-02] — Native C Watchdog & FW v7.00 Fixes

### Verbesserungen & Bugfixes
- **Native C-Watchdog (`x3_watchdog.c` → `qml/x3_watchdog.bin`, `652 B`):**
  - Klemmt bei `tripped` (`> 300 ms` ohne Kick) und `stop()` (Lisp Erase) `CFG_PARAM_l_current_max` im RAM auf `0.0f` (`saved_imax` wird bei Neutral/Disarm wiederhergestellt), damit `app_adc` (Cruise Control `app-adc-override 3 1.0`) den Motor nach einem Lisp-Stopp/Erase nicht wieder anregelt.
  - Extension-Name auf **`ext-wd-kick`** umgestellt (erforderlich unter VESC FW v7.00, aktualisiert in `qml/sendway_x3.lisp`).
  - `-fvisibility=hidden` in `native/sdk/rules.mk` ergänzt (verhindert GOT-Lookups bei `ARG` unter GCC 16).
