;;; v28.12.2026(SendWay-X3)
;;; ============================================================================
;;; sendway_x3.lisp - Standalone SendWay X3 (G3/GT3/ZT3) All-in-One VESC LispBM
;;;
;;; Runs directly on a VESC (STM32) motor controller (CAN @ 500 kbit/s):
;;;   - Listens to X3 Display/VCU CAN frames (0x100, 0x203, 0x20C)
;;;   - Emulates X3 MCU frames (0x211, 0x212, 0x341-0x344, 0x401)
;;;   - Optional VESC BMS emulation (0x310-0x311, 0x420-0x425, 0x500-0x502)
;;;     + J1939 BMS Time Sync & Parameter Requests (29-bit EID)
;;;   - Standard Mode (always active at boot) & S-Mode with configurable X3
;;;     mode sequence OR custom recorded key combo (Tap vs. Hold), configurable
;;;     speed window (standstill / rolling window / any) & throttle+brake exit
;;;   - Single- & Dual-Motor support (Master + CAN Slave speed, current split,
;;;     summed battery current & max motor temperature)
;;;   - Live Telemetry (0x11, 29 B), EEPROM Config (0x12/0x03/0x04, 48 B)
;;;     & Live Combo Recorder (0x05 -> 0x15, 11 B)
;;;
;;; State Array `st` (32 bytes, zero-waste):
;;;   0(u8): can-rx-ok        1(u8): x3-profile       2(u8): s-mode
;;;   3(u8): dash-mode        4(u8): last-dash-mode   5(u8): indicator
;;;   6(u8): rear-light       7(u8): horn             8(u8): last-horn
;;;   9(u8): throttle-raw    10(u8): brake-raw       11(u8): brake-active
;;;  12(u8): last-brake      13(u8): dash-lim-byte   14(u8): active-lim-kmh
;;;  15(u8): active-ra       16(u8): active-fa       17(u8): cruise-active
;;;  18(u8): hold-on         19(u8): exit-arm        20(u8): ext-adc-applied
;;;  21(u8): warn-cnt        22(u8): tp-seq          23(u8): last-gas-hi
;;;  24(u8): last-ind        25(u8): hold-fired      26(u8): rec-active
;;;  27(u8): rec-len         28(u8): last-light-on   29(u8): cc-auto
;;;  30(u8): cc-ref-gas      31(u8): cc-gas-rel
;;; ============================================================================

(import "x3_watchdog.bin" 'wd-lib)

@const-start

(define eep-magic 0x00583333)

;;; Default 48-Byte Config (matches QML 0x12/0x03 wire format 1:1)
;;; [0]=0x12 hdr, [1]=dual(0), [2]=slave-id(0)
;;; [3]=unlock-flags: bit0=trig(0=Brk,1=Hrn), bit1=precond, bits2..3=speed-gate(0=any,2=standstill,3=window), bit4=custom-combo
;;; [4]=seq-len(5), [5..6]=0x03B9 (E-D-S-D-S), [7..8]=50 (0.50s hold-exit)
;;; [9]=x3-flags(0x29 bypass-warn + ext-adc + cruise-enable), [10]=can-timeout-ds(5=500ms), [11]=hold-thresh-ds(5=500ms)
;;; [12..19]=kmh (Standard: W 6, E 15, D 20, S 22 | S-Mode: W 10, E 25, D 45, S 75)
;;; [20..27]=rear A (Standard: 25,40,60,75 | S-Mode: 35,65,90,120)
;;; [28..35]=front A (Standard: 20,35,50,65 | S-Mode: 30,55,80,100)
;;; [36]=unlock-min-kmh(1), [37]=unlock-max-kmh(8), [38]=combo-len(4)
;;; [39..46]=combo[0..7] (event 1..10, bit4 0x10 = HOLD; default: L, R, Horn-Hold, Brake)
;;; [47]=reserved(0)
(define cfg-def [
    0x12 0 0 8
    5 0x03 0xB9 0x00 0x32
    0x29 5 5
    6 15 20 22 10 25 45 75
    25 40 60 75 35 65 90 120
    20 35 50 65 30 55 80 100
    1 8 4 8 9 0x15 6 0 0 0 0 0
])

;;; 29-bit J1939 Extended CAN IDs (i32 suffix required: LispBM fixnums are 28-bit!)
(define eid-tp-cm-rx 0x18EC073Ei32)
(define eid-tp-dt-rx 0x18EB073Ei32)
(define eid-tp-cm-tx 0x1CEC3E07i32)
(define eid-param-rx 0x18EF073Ei32)
(define eid-param-tx 0x18EF3E07i32)

;;; Static CAN frame templates (Flash-resident, zero RAM)
(define tpl-310  [0xF1 0x0E 0x08 0x07 0x02 0x01 0x01 0xC8])
(define tpl-311  [0x39 0x1E 0x07 0x3F 0x90 0x01 0x00 0x00])
(define tpl-421  [0x39 0x39 0x39 0x39 0xFB 0x04 0x64 0x02])
(define tpl-422  [0x00 0x00 0x20 0x00 0x15 0x00 0x02 0x00])
(define tpl-423  [0x84 0x03 0x64 0x00 0x40 0x01 0x01 0x00])
(define tpl-425  [0x01 0x10 0x48 0x35 0x35 0x35 0x01 0xFF])
(define tpl-500  [0x47 0x47 0x48 0xFF 0x47 0x47 0x47 0xFF])
(define tpl-501  [0xB4 0xC1 0x83 0x58 0x31 0xE5 0xB2 0x6B])
(define tpl-502  [0x12 0xBC 0x86 0x0E 0x1B 0x36 0x00 0x00])
(define tpl-341  [0x00 0x00 0x00 0x00 0x02 0x00 0x00 0x00])
(define tpl-zero [0x00 0x00 0x00 0x00 0x00 0x00 0x00 0x00])

;;; Compact accessors
(defun c-u8 (i) (bufget-u8 cfg i))
(defun c-u16 (i) (bufget-u16 cfg i))
(defun x3-flg (m) (if (!= (bitwise-and (bufget-u8 cfg 9) m) 0) 1 0))
(defun cc-mode () (bitwise-and (shr (bufget-u8 cfg 9) 5) 3)) ; 0=off, 1=display, 2=auto (5s hold)
(defun su (i) (bufget-u8 st i))
(defun ssu (i v) (bufset-u8 st i v))
(defun has-slave () (and (= (c-u8 1) 1) (> (c-u8 2) 0)))
(defun is-moving () (or (> (get-speed) 0.28) (< (get-speed) -0.28)))

(defun send-rsp (b0 b1 b2) {
    (bufset-u8 rsp-buf 0 b0)
    (bufset-u8 rsp-buf 1 b1)
    (bufset-u8 rsp-buf 2 b2)
    (send-data rsp-buf)
})

;;; Total pack current & hottest motor temperature (Single or Dual Motor)
(defun total-curr-in () {
    (var c (get-current-in))
    (if (has-slave) (setq c (+ c (canget-current-in (c-u8 2)))))
    c
})

(defun max-mot-temp () {
    (var tm (get-temp-mot))
    (if (has-slave) {
        (var st-m (canget-temp-motor (c-u8 2)))
        (if (> st-m tm) (setq tm st-m))
    })
    tm
})

;;; EEPROM Save/Load (16 slots x 3 bytes = 48 bytes, 24-bit safe ints)
(defun eep-save () {
    (var i 0)
    (loopwhile (< i 16) {
        (var o (* i 3))
        (var v (bitwise-or (shl (bufget-u8 cfg o) 16)
               (bitwise-or (shl (bufget-u8 cfg (+ o 1)) 8) (bufget-u8 cfg (+ o 2)))))
        (eeprom-store-i (+ i 1) v)
        (setq i (+ i 1))
    })
    (eeprom-store-i 0 eep-magic)
})

(defun eep-load () {
    (bufcpy cfg 0 cfg-def 0 48)
    (var m (eeprom-read-i 0))
    (if (and (not (eq m nil)) (= m eep-magic)) {
        (var i 0)
        (loopwhile (< i 16) {
            (var v (eeprom-read-i (+ i 1)))
            (if (not (eq v nil)) {
                (var o (* i 3))
                (bufset-u8 cfg o (bitwise-and (shr v 16) 0xff))
                (bufset-u8 cfg (+ o 1) (bitwise-and (shr v 8) 0xff))
                (bufset-u8 cfg (+ o 2) (bitwise-and v 0xff))
            })
            (setq i (+ i 1))
        })
    })
    (bufset-u8 cfg 0 0x12)
})

;;; X3 Mode History Helpers (3..8 steps, 0=W, 1=E, 2=D, 3=S/Race)
(defun reset-mh () {
    (var i 0)
    (loopwhile (< i 8) { (bufset-u8 mode-hist i 255) (setq i (+ i 1)) })
})

(defun push-mh (m) {
    (var i 0)
    (loopwhile (< i 7) { (bufset-u8 mode-hist i (bufget-u8 mode-hist (+ i 1))) (setq i (+ i 1)) })
    (bufset-u8 mode-hist 7 m)
})

(defun match-mk () {
    (var n (c-u8 4))
    (if (or (< n 3) (> n 8)) 0 {
        (var pk (c-u16 5)) (var i 0) (var ok 1) (var base (- 8 n))
        (loopwhile (and (< i n) (= ok 1)) {
            (if (!= (bufget-u8 mode-hist (+ base i)) (bitwise-and (shr pk (* i 2)) 3)) (setq ok 0))
            (setq i (+ i 1))
        })
        ok
    })
})

;;; Map 0x203 profile byte -> 0..3 index (0=Walk, 1=Eco, 2=Drive, 3=Sport/Race)
(defun x3-prof-slot (p)
    (cond
        ((= p 0x01) 0)
        ((= p 0x02) 1)
        ((= p 0x05) 2)
        ((or (= p 0x03) (= p 0x04)) 3)
        (t 2)
    )
)

;;; Apply Speed Limit (max-speed m/s) & Motor Current (Master + Optional Slave)
;;; Dirty-checked unless force=1 to prevent redundant conf-set & CAN string allocations.
(defun apply-profile (force) {
    (var slot (x3-prof-slot (su 1)))
    (var idx (if (= (su 2) 1) (+ 4 slot) slot))
    (var kmh (c-u8 (+ 12 idx)))
    (if (< kmh 1) (setq kmh 1))
    (var ra (c-u8 (+ 20 idx)))
    (var fa (if (has-slave) (c-u8 (+ 28 idx)) 0))
    (if (or (= force 1) (!= kmh (su 14)) (!= ra (su 15)) (!= fa (su 16))) {
        (var ms (/ kmh 3.6))
        (ssu 14 kmh) (ssu 15 ra) (ssu 16 fa)
        (conf-set 'max-speed ms)
        (conf-set 'l-current-max (to-float ra))
        (if (has-slave)
            (can-cmd (c-u8 2) (str-merge "{(conf-set 'max-speed " (str-from-n ms) ")(conf-set 'l-current-max " (str-from-n (to-float fa)) ")}"))
        )
    })
})

;;; Stop active display/auto cruise cleanly
(defun stop-cruise () {
    (ssu 29 0) (ssu 30 0) (ssu 31 0)
    (if (= (su 17) 1) { (ssu 17 0) (app-adc-override 3 0.0) })
    (bufset-u8 buf-212 2 0x00)
})

;;; Zero all ADC overrides safely (dirty-checked via adc-zeroed)
(defun zero-adc () {
    (if (= adc-zeroed 0) {
        (app-adc-override 0 0.0)
        (app-adc-override 1 0.0)
        (stop-cruise)
        (setq adc-zeroed 1)
    })
})

;;; Apply External ADC vs. X3 Dashboard CAN Throttle Override
(defun sync-ext-adc () {
    (var want (x3-flg 8))
    (if (!= want (su 20)) {
        (ssu 20 want)
        (if (= want 1) {
            (setq adc-zeroed 0)
            (zero-adc)
            (app-adc-detach 3 0)
        } {
            (app-adc-detach 3 1)
            (setq adc-zeroed 0)
            (zero-adc)
        })
    })
})

;;; Speed Gate Check (shared by Mode-Sequence & Custom Combo unlock)
;;; bits 2..3 of cfg[3]: 0=any speed, 2=standstill (<1 km/h), 3=window [cfg[36]..cfg[37]]
(defun speed-gate-ok () {
    (var sg (bitwise-and (shr (c-u8 3) 2) 3))
    (var kmh (* (get-speed) 3.6))
    (if (< kmh 0.0) (setq kmh (- 0.0 kmh)))
    (cond
        ((= sg 0) 1)
        ((= sg 2) (if (< kmh 1.0) 1 0))
        ((= sg 3)
            (var lo (to-float (c-u8 36)))
            (var hi (to-float (c-u8 37)))
            (if (and (>= kmh lo) (<= kmh hi)) 1 0)
        )
        (t (if (< kmh 1.0) 1 0))
    )
})

;;; Hold threshold in seconds (cfg[11] in 100ms units, clamped 0.3..1.5s)
(defun hold-thresh-s () {
    (var ds (c-u8 11))
    (if (< ds 3) (setq ds 5))
    (if (> ds 15) (setq ds 15))
    (* ds 0.1)
})

;;; Custom Combo History & Recorder (events 1..10, bit4 0x10 = HOLD)
(defun reset-ch () {
    (var i 0)
    (loopwhile (< i 8) { (bufset-u8 combo-hist i 0) (setq i (+ i 1)) })
})

(defun send-rec-state () {
    (bufset-u8 rec-tx 0 0x15)
    (bufset-u8 rec-tx 1 (su 26))
    (bufset-u8 rec-tx 2 (su 27))
    (send-data rec-tx)
})

(defun match-combo () {
    (var n (c-u8 38))
    (if (or (< n 2) (> n 8)) 0 {
        (var base (- 8 n)) (var i 0) (var ok 1)
        (loopwhile (and (< i n) (= ok 1)) {
            (if (!= (bufget-u8 combo-hist (+ base i)) (c-u8 (+ 39 i))) (setq ok 0))
            (setq i (+ i 1))
        })
        ok
    })
})

(defun emit-combo-ev (ev) {
    (if (= (su 26) 1) {
        (var rl (su 27))
        (if (< rl 8) {
            (bufset-u8 rec-tx (+ 3 rl) ev)
            (setq rl (+ rl 1))
            (ssu 27 rl)
            (if (>= rl 8) (ssu 26 0))
            (send-rec-state)
        })
    } {
        (if (and (= (su 2) 0) (!= (bitwise-and (c-u8 3) 16) 0)) {
            (if (> (secs-since t-combo) 4.0) (reset-ch))
            (setq t-combo (systime))
            (var i 0)
            (loopwhile (< i 7) {
                (bufset-u8 combo-hist i (bufget-u8 combo-hist (+ i 1)))
                (setq i (+ i 1))
            })
            (bufset-u8 combo-hist 7 ev)
            (if (and (= (match-combo) 1) (= (speed-gate-ok) 1)) {
                (ssu 2 1)
                (reset-mh) (reset-ch) (ssu 18 0) (ssu 19 0)
                (apply-profile 1)
            })
        })
    })
})

;;; Try S-Mode Unlock (Mode-Sequence mode, called on Brake or Horn rising edge)
(defun try-unlock (trig) {
    (var uf (c-u8 3))
    (if (and (= (su 26) 0) (= (bitwise-and uf 16) 0)) {
        (var want-trig (bitwise-and uf 1)) ; 0=Brake, 1=Horn
        (if (and (= (su 2) 0) (= trig want-trig) (= (match-mk) 1)) {
            (var pre-ok 1)
            (if (!= (bitwise-and uf 2) 0) {
                (if (= want-trig 0)
                    ; Trigger=Brake -> Precondition: Light ON (not G3 0x10, GT3 0x50, or 0x00)
                    (if (or (= (su 6) 0x10) (= (su 6) 0x50) (= (su 6) 0)) (setq pre-ok 0))
                    ; Trigger=Horn -> Precondition: Brake held (> 50%)
                    (if (= (su 11) 0) (setq pre-ok 0))
                )
            })
            (if (and (= pre-ok 1) (= (speed-gate-ok) 1)) {
                (ssu 2 1)
                (reset-mh) (reset-ch) (ssu 18 0) (ssu 19 0)
                (apply-profile 1)
            })
        })
    })
})

;;; Convert raw 0..200 X3 throttle/brake to 0.0..3.3 V
(defun dash-to-v (raw) {
    (var c (if (> raw 200) 200.0 (to-float raw)))
    (* (/ c 200.0) 3.3)
})

;;; Handle CAN 0x100 (Throttle, Brake, Mode, Horn)
(defun handle-100 (d) {
    (if (>= (buflen d) 4) {
        ; Gap > 2.0s means dashboard rebooted / turned off -> force Standard Mode
        (if (and (= (su 0) 1) (> (secs-since last-100-t) 2.0)) {
            (if (= (su 2) 1) { (ssu 2 0) (reset-mh) (reset-ch) (apply-profile 1) })
        })
        (setq last-100-t (systime))
        (ssu 0 1)

        (var gas (bufget-u8 d 0))
        (var brk (bufget-u8 d 1))
        (var mb  (bufget-u8 d 2))
        (var hrn (if (= (bufget-u8 d 3) 0x42) 1 0))
        (var brk-hi (if (> brk 100) 1 0))
        (var gas-hi (if (> gas 100) 1 0))

        (ssu 9 gas) (ssu 10 brk) (ssu 3 mb) (ssu 7 hrn) (ssu 11 brk-hi)

        ; Rising/falling edge tracking (per-bit RMW avoids racing scheduler-thd on st[25])
        ; Brake (code 6, hold-bit 2)
        (if (and (= brk-hi 1) (= (su 12) 0)) {
            (setq t-brk (systime)) (ssu 25 (bitwise-and (su 25) 0xFD))
            (try-unlock 0)
        })
        (if (and (= brk-hi 0) (= (su 12) 1)) {
            (if (= (bitwise-and (su 25) 2) 0) (emit-combo-ev 6))
            (ssu 25 (bitwise-and (su 25) 0xFD))
        })
        ; Horn (code 5, hold-bit 1)
        (if (and (= hrn 1) (= (su 8) 0)) {
            (setq t-horn (systime)) (ssu 25 (bitwise-and (su 25) 0xFE))
            (try-unlock 1)
        })
        (if (and (= hrn 0) (= (su 8) 1)) {
            (if (= (bitwise-and (su 25) 1) 0) (emit-combo-ev 5))
            (ssu 25 (bitwise-and (su 25) 0xFE))
        })
        ; Gas (code 7, hold-bit 4)
        (if (and (= gas-hi 1) (= (su 23) 0)) {
            (setq t-gas (systime)) (ssu 25 (bitwise-and (su 25) 0xFB))
        })
        (if (and (= gas-hi 0) (= (su 23) 1)) {
            (if (= (bitwise-and (su 25) 4) 0) (emit-combo-ev 7))
            (ssu 25 (bitwise-and (su 25) 0xFB))
        })
        (ssu 12 brk-hi) (ssu 8 hrn) (ssu 23 gas-hi)

        ; Hold-Exit: Gas > 50% AND Brake > 50% for hold-exit time -> return to Standard Mode
        (if (= (su 2) 1)
            (if (or (= gas-hi 0) (= brk-hi 0)) { (ssu 19 1) (ssu 18 0) }
                (if (= (su 19) 1)
                    (if (= (su 18) 0) { (ssu 18 1) (setq hold-t (systime)) }
                        (if (>= (secs-since hold-t) (* (c-u16 7) 0.01)) {
                            (ssu 2 0) (ssu 18 0) (ssu 19 0) (reset-mh) (reset-ch) (apply-profile 1)
                        })
                    )
                )
            )
        )

        ; Cruise Control mode: 0=OFF, 1=Display Cruise (0x06), 2=Standalone Auto-Cruise (5s steady throttle > 5 km/h)
        (var ccm (cc-mode))

        ; Drive ADC override unless External ADC is enabled
        (if (= (x3-flg 8) 0) {
            (var lmb (su 4))

            ; Standalone Auto-Cruise state machine (mode 2; avoids get-speed float alloc when ccm != 2)
            (if (= ccm 2) {
                (if (= (su 29) 1) {
                    ; Active auto-cruise: exit on brake, park, or throttle re-press after release
                    (if (or (> brk 0) (and (!= mb 0x04) (!= mb 0x06))) {
                        (stop-cruise)
                    } {
                        (if (< gas 10) (ssu 31 1))
                        (if (and (= (su 31) 1) (> gas 25)) (stop-cruise))
                    })
                } {
                    ; Arming auto-cruise: Drive mode, > 5 km/h (1.39 m/s), no brake, steady throttle > 15 for 5.0s
                    (if (and (= mb 0x04) (= brk 0) (> gas 15) (or (>= (get-speed) 1.39) (<= (get-speed) -1.39))) {
                        (var diff (- gas (su 30)))
                        (if (< diff 0) (setq diff (- 0 diff)))
                        (if (or (= (su 30) 0) (> diff 8)) {
                            (ssu 30 gas) (setq t-cc-hold (systime))
                        } {
                            (if (>= (secs-since t-cc-hold) 5.0) {
                                (ssu 29 1) (ssu 31 0) (ssu 17 1)
                                (app-adc-override 3 1.0)
                            })
                        })
                    } {
                        (ssu 30 0)
                    })
                })
            } {
                (if (= (su 29) 1) { (ssu 29 0) (ssu 30 0) (ssu 31 0) })
            })

            ; Display-initiated Cruise (mode 1 or 2)
            (if (>= ccm 1) {
                (if (and (= lmb 0x04) (= mb 0x06)) { (ssu 17 1) (app-adc-override 3 1.0) })
                (if (and (= lmb 0x06) (!= mb 0x06) (= (su 29) 0)) { (ssu 17 0) (app-adc-override 3 0.0) })
            } {
                (if (= (su 17) 1) { (ssu 17 0) (app-adc-override 3 0.0) })
            })
            (ssu 4 mb)

            ; Cruise Ack in 0x212 byte 2 (0x05 when display or auto cruise is active)
            (var cc-act (or (= (su 29) 1) (and (>= ccm 1) (= mb 0x06))))
            (bufset-u8 buf-212 2 (if cc-act 0x05 0x00))

            (var gv (dash-to-v gas))
            (var bv (dash-to-v brk))
            (cond
                (cc-act
                    (setq adc-zeroed 0)
                    (if (> brk 0) {
                        (ssu 29 0) (ssu 30 0) (ssu 31 0)
                        (if (= (su 17) 1) { (ssu 17 0) (app-adc-override 3 0.0) })
                        (app-adc-override 0 0.0) (app-adc-override 1 bv)
                    } {
                        (app-adc-override 0 0.0) (app-adc-override 1 0.0)
                    })
                )
                ((or (= mb 0x04) (= mb 0x06))
                    (setq adc-zeroed 0)
                    (if (> brk 0)
                        { (app-adc-override 0 0.0) (app-adc-override 1 bv) }
                        { (app-adc-override 0 gv)  (app-adc-override 1 0.0) }
                    )
                )
                (t (zero-adc))
            )
        } {
            (bufset-u8 buf-212 2 0x00)
        })
    })
})

;;; Handle CAN 0x20C (Indicator, Rear Light, Dashboard Native Speed Limit)
(defun handle-20c (d) {
    (if (>= (buflen d) 3) {
        (var ind (bufget-u8 d 0))
        (var rl  (bufget-u8 d 1))
        (var lind (su 24))
        ; Indicator Left (bit 0, code 8, hold-bit 8)
        (var il (bitwise-and ind 1)) (var lil (bitwise-and lind 1))
        (if (and (= il 1) (= lil 0)) { (setq t-indl (systime)) (ssu 25 (bitwise-and (su 25) 0xF7)) })
        (if (and (= il 0) (= lil 1)) {
            (if (= (bitwise-and (su 25) 8) 0) (emit-combo-ev 8))
            (ssu 25 (bitwise-and (su 25) 0xF7))
        })
        ; Indicator Right (bit 1, code 9, hold-bit 16)
        (var ir (bitwise-and ind 2)) (var lir (bitwise-and lind 2))
        (if (and (!= ir 0) (= lir 0)) { (setq t-indr (systime)) (ssu 25 (bitwise-and (su 25) 0xEF)) })
        (if (and (= ir 0) (!= lir 0)) {
            (if (= (bitwise-and (su 25) 16) 0) (emit-combo-ev 9))
            (ssu 25 (bitwise-and (su 25) 0xEF))
        })
        (ssu 24 ind)

        ; Headlight toggle (code 10): ignore brake-light transient codes (0x16/0x56/0x18/0x48/0x58)
        (var lon 255)
        (if (or (= rl 0x10) (= rl 0x50)) (setq lon 0))
        (if (or (= rl 0x14) (= rl 0x44) (= rl 0x54) (= rl 0x64)) (setq lon 1))
        (if (!= lon 255) {
            (if (and (!= (su 28) 255) (!= lon (su 28))) (emit-combo-ev 10))
            (ssu 28 lon)
        })

        (ssu 5 ind)
        (ssu 6 rl)
        (ssu 13 (bufget-u8 d 2))
    })
})

;;; Handle CAN 0x203 (Drive Profile: 0x01 Walk, 0x02 Eco, 0x05 Drive, 0x03 Sport, 0x04 Race)
(defun handle-203 (d) {
    (if (>= (buflen d) 1) {
        (var p (bufget-u8 d 0))
        (if (and (> p 0) (!= p (su 1))) {
            (var prev-slot (x3-prof-slot (su 1)))
            (var new-slot (x3-prof-slot p))
            (ssu 1 p)
            (if (!= prev-slot new-slot) {
                (if (= (su 2) 0) (push-mh new-slot))
                (emit-combo-ev (+ new-slot 1))
            })
            (if (= (x3-flg 16) 0) (apply-profile 0))
        })
    })
})

;;; BMS Clock (packed bitfield: bits 0-5 s, 6-11 m, 12-16 h, 17+ d; to-u32 required!)
(defun packed-to-total (p)
    (+ (bitwise-and p 0x3F)
       (+ (* (bitwise-and (shr p 6) 0x3F) 60)
          (+ (* (bitwise-and (shr p 12) 0x1F) 3600)
             (* (shr p 17) 86400))))
)

(defun total-to-packed (tot) {
    (var days (/ tot 86400))
    (var rem (mod tot 86400))
    (var hrs (/ rem 3600))
    (var mins (mod (/ rem 60) 60))
    (var secs (mod rem 60))
    (bitwise-or (to-u32 secs)
        (bitwise-or (shl (to-u32 mins) 6)
            (bitwise-or (shl (to-u32 hrs) 12) (shl (to-u32 days) 17))))
})

(defun bms-clock-total ()
    (+ bms-clk-base (to-u32 (to-i (secs-since bms-clk-t))))
)

(defun bms-timer-patch () {
    (var pk (total-to-packed (bms-clock-total)))
    (bufset-u8 buf-424 0 (bitwise-and pk 255))
    (bufset-u8 buf-424 1 (bitwise-and (shr pk 8) 255))
    (bufset-u8 buf-424 2 (bitwise-and (shr pk 16) 255))
    (bufset-u8 buf-424 3 (bitwise-and (shr pk 24) 255))
})

;;; J1939 Time Sync & Parameter Requests (EID)
(defun tp-send-cts (d) {
    (bufset-u8 tp-tx 0 0x11) (bufset-u8 tp-tx 1 tp-pkts) (bufset-u8 tp-tx 2 0x01)
    (bufset-u8 tp-tx 3 0xFF) (bufset-u8 tp-tx 4 0xFF)
    (bufset-u8 tp-tx 5 (bufget-u8 d 5)) (bufset-u8 tp-tx 6 (bufget-u8 d 6)) (bufset-u8 tp-tx 7 (bufget-u8 d 7))
    (can-send-eid eid-tp-cm-tx tp-tx)
})

(defun tp-send-eom () {
    (bufset-u8 tp-tx 0 0x13)
    (bufset-u8 tp-tx 1 (bitwise-and tp-size 255))
    (bufset-u8 tp-tx 2 (bitwise-and (shr tp-size 8) 255))
    (bufset-u8 tp-tx 3 tp-pkts) (bufset-u8 tp-tx 4 0xFF)
    (bufset-u8 tp-tx 5 0x00) (bufset-u8 tp-tx 6 0xEF) (bufset-u8 tp-tx 7 0x00)
    (can-send-eid eid-tp-cm-tx tp-tx)
})

(defun handle-tp-cm (d) {
    (if (and (= (x3-flg 4) 0) (>= (buflen d) 8) (= (bufget-u8 d 0) 0x10)) {
        (setq tp-size (bitwise-or (bufget-u8 d 1) (shl (bufget-u8 d 2) 8)))
        (setq tp-pkts (bufget-u8 d 3))
        (ssu 22 1)
        (tp-send-cts d)
    })
})

(defun handle-tp-dt (d) {
    (if (and (= (x3-flg 4) 0) (>= (buflen d) 8)) {
        (var seq (bufget-u8 d 0))
        (cond
            ((and (= (su 22) 1) (= seq 1)) { (bufcpy tp-buf 0 d 1 7) (ssu 22 2) })
            ((and (= (su 22) 2) (= seq 2)) {
                (bufcpy tp-buf 7 d 1 5) (ssu 22 0) (tp-send-eom)
                (var pk (bitwise-or (to-u32 (bufget-u8 tp-buf 6))
                        (bitwise-or (shl (to-u32 (bufget-u8 tp-buf 7)) 8)
                        (bitwise-or (shl (to-u32 (bufget-u8 tp-buf 8)) 16)
                                    (shl (to-u32 (bufget-u8 tp-buf 9)) 24)))))
                (setq bms-clk-base (to-u32 (packed-to-total pk)))
                (setq bms-clk-t (systime))
                (bms-timer-patch)
            })
        )
    })
})

;;; Listen to Original Ninebot BMS CAN frames (0x420 Voltage/Current/SoC, 0x424 Clock)
(defun handle-420 (d) {
    (if (and (= (x3-flg 4) 1) (>= (buflen d) 6)) {
        (setq nb-v100 (bitwise-or (bufget-u8 d 0) (shl (bufget-u8 d 1) 8)))
        (var raw-c (bitwise-or (bufget-u8 d 2) (shl (bufget-u8 d 3) 8)))
        (setq nb-c100 (if (>= raw-c 32768) (- raw-c 65536) raw-c))
        (setq nb-s10 (bitwise-or (bufget-u8 d 4) (shl (bufget-u8 d 5) 8)))
        (setq nb-bms-ok 1)
        (setq nb-bms-t (systime))
    })
})

(defun handle-424 (d) {
    (if (and (= (x3-flg 4) 1) (>= (buflen d) 4)) {
        (var pk (bitwise-or (to-u32 (bufget-u8 d 0))
                (bitwise-or (shl (to-u32 (bufget-u8 d 1)) 8)
                (bitwise-or (shl (to-u32 (bufget-u8 d 2)) 16)
                            (shl (to-u32 (bufget-u8 d 3)) 24)))))
        (setq bms-clk-base (to-u32 (packed-to-total pk)))
        (setq bms-clk-t (systime))
    })
})

(defun handle-param-req (d) {
    (if (and (= (x3-flg 4) 0) (>= (buflen d) 4) (= (bufget-u8 d 0) 0x01) (= (bufget-u8 d 1) 0x01)) {
        (var p (bufget-u8 d 2))
        (if (or (= p 0x8C) (= p 0x8D)) {
            (var val (if (= p 0x8C) (to-i (* (get-vin) 100.0)) (to-i (* (total-curr-in) 100.0))))
            (bufset-u8 param-tx 0 0x01) (bufset-u8 param-tx 1 0x04) (bufset-u8 param-tx 2 p)
            (bufset-u8 param-tx 3 (bitwise-and val 255))
            (bufset-u8 param-tx 4 (bitwise-and (shr val 8) 255))
            (can-send-eid eid-param-tx param-tx)
        })
    })
})

;;; Patch Display Speed (0x211 bytes 6-7 & 0x212 bytes 4-5) with optional Overspeed Warning Bypass
(defun patch-display-speed () {
    (var kmh (* (get-speed) 3.6))
    (if (< kmh 0.0) (setq kmh (- 0.0 kmh)))
    (var real-01 (* (to-i (+ kmh 0.5)) 10))
    (var dash-lim-01 (* (su 13) 5))
    (var disp-01 real-01)
    (if (or (= (x3-flg 1) 0) (= dash-lim-01 0) (<= real-01 dash-lim-01))
        (ssu 21 0)
        {
            (var wc (mod (+ (su 21) 1) 9))
            (ssu 21 wc)
            (if (= wc 0) (setq disp-01 10))
        }
    )
    (bufset-u8 buf-211 6 (bitwise-and disp-01 255))
    (bufset-u8 buf-211 7 (bitwise-and (shr disp-01 8) 255))
    (bufset-u8 buf-212 4 (bitwise-and disp-01 255))
    (bufset-u8 buf-212 5 (bitwise-and (shr disp-01 8) 255))
    (var mt (to-i (+ (max-mot-temp) 20.0)))
    (bufset-u8 buf-212 7 (bitwise-and (if (< mt 0) 0 (if (> mt 255) 255 mt)) 255))
})

;;; Patch Battery Frame 0x420 (Voltage x100, Total Current x100, SoC x10)
(defun patch-battery () {
    (var v100 (to-i (* (get-vin) 100.0)))
    (var c100 (to-i (* (total-curr-in) 100.0)))
    (var pct (to-i (* (get-batt) 100.0)))
    (if (< pct 0) (setq pct 0)) (if (> pct 100) (setq pct 100))
    (if (and (= (x3-flg 2) 1) (< pct 11)) (setq pct 11))
    (var s10 (* pct 10))
    (bufset-u8 buf-420 0 (bitwise-and v100 255))
    (bufset-u8 buf-420 1 (bitwise-and (shr v100 8) 255))
    (bufset-u8 buf-420 2 (bitwise-and c100 255))
    (bufset-u8 buf-420 3 (bitwise-and (shr c100 8) 255))
    (bufset-u8 buf-420 4 (bitwise-and s10 255))
    (bufset-u8 buf-420 5 (bitwise-and (shr s10 8) 255))
})

;;; Live Telemetry (0x01 -> 0x11, 29 bytes, zero-alloc)
(defun send-live () {
    (var rxok (if (and (= (su 0) 1) (<= (secs-since last-100-t) 2.0)) 1 0))
    (bufset-u8 live-buf 0 0x11)
    (bufset-u8 live-buf 1 rxok)
    (bufset-u8 live-buf 2 (su 1))
    (bufset-u8 live-buf 3 (su 2))
    (bufset-u8 live-buf 4 (su 3))
    (bufset-u8 live-buf 5 (su 5))
    (bufset-u8 live-buf 6 (su 6))
    (bufset-u8 live-buf 7 (su 7))
    (bufset-u8 live-buf 8 (su 14))
    (bufset-u8 live-buf 9 (/ (su 13) 2))
    (var k10 (* (get-speed) 36.0))
    (if (< k10 0.0) (setq k10 (- 0.0 k10)))
    (if (> k10 65000.0) (setq k10 65000.0))
    (bufset-u16 live-buf 10 (to-i k10))
    (bufset-u8 live-buf 12 (su 9))
    (bufset-u8 live-buf 13 (su 10))
    (var use-nb (and (= (x3-flg 4) 1) (= nb-bms-ok 1) (<= (secs-since nb-bms-t) 3.0)))
    (var v10 (if use-nb (/ nb-v100 10) (to-i (* (get-vin) 10.0))))
    (bufset-u16 live-buf 14 (if (< v10 0) 0 v10))
    (var ci (if use-nb (/ nb-c100 10) (to-i (* (total-curr-in) 10.0))))
    (if (< ci -32000) (setq ci -32000)) (if (> ci 32000) (setq ci 32000))
    (bufset-i16 live-buf 16 ci)
    (var bp (if use-nb (/ nb-s10 10) (to-i (* (get-batt) 100.0))))
    (bufset-u8 live-buf 18 (if (< bp 0) 0 (if (> bp 100) 100 bp)))
    (var ft (to-i (get-temp-fet))) (var mt (to-i (get-temp-mot)))
    (bufset-u8 live-buf 19 (if (< ft 0) 0 (if (> ft 250) 250 ft)))
    (bufset-u8 live-buf 20 (if (< mt 0) 0 (if (> mt 250) 250 mt)))
    (var sft 0) (var smt 0)
    (if (has-slave) {
        (var sl (c-u8 2))
        (setq sft (to-i (canget-temp-fet sl)))
        (setq smt (to-i (canget-temp-motor sl)))
    })
    (bufset-u8 live-buf 21 (if (< sft 0) 0 (if (> sft 250) 250 sft)))
    (bufset-u8 live-buf 22 (if (< smt 0) 0 (if (> smt 250) 250 smt)))
    (bufset-u8 live-buf 23 (get-fault))
    (var tot (bms-clock-total))
    (bufset-u8 live-buf 24 (bitwise-and (/ (mod tot 86400) 3600) 255))
    (bufset-u8 live-buf 25 (bitwise-and (mod (/ tot 60) 60) 255))
    (bufset-u8 live-buf 26 (bitwise-and (mod tot 60) 255))
    (bufset-u8 live-buf 27 (su 15))
    (bufset-u8 live-buf 28 (su 16))
    (send-data live-buf)
})

;;; QML Command Dispatcher
(defun dispatch-qml (d) {
    (if (>= (buflen d) 1) {
        (var cmd (bufget-u8 d 0))
        (cond
            ((= cmd 0x01) (send-live))
            ((= cmd 0x02) { (bufset-u8 cfg 0 0x12) (send-data cfg) })
            ((= cmd 0x03)
                (if (is-moving) (send-rsp 0x13 0xfe 0)
                    (if (>= (buflen d) 48) {
                        (bufcpy cfg 0 d 0 48)
                        (bufset-u8 cfg 0 0x12)
                        (eep-save)
                        (if (= (cc-mode) 0) (stop-cruise) (if (!= (cc-mode) 2) { (ssu 29 0) (ssu 30 0) (ssu 31 0) }))
                        (sync-ext-adc)
                        (apply-profile 1)
                        (gc)
                        (send-rsp 0x13 1 0)
                    } (send-rsp 0x13 0 1))
                )
            )
            ((= cmd 0x04)
                (if (is-moving) (send-rsp 0x14 0xfe 0) {
                    (bufcpy cfg 0 cfg-def 0 48)
                    (eep-save)
                    (stop-cruise)
                    (sync-ext-adc)
                    (apply-profile 1)
                    (gc)
                    (send-rsp 0x14 1 0)
                })
            )
            ((= cmd 0x05)
                (var en (if (and (>= (buflen d) 2) (!= (bufget-u8 d 1) 0)) 1 0))
                (if (= en 1) {
                    (ssu 26 1) (ssu 27 0)
                    (var ri 0)
                    (loopwhile (< ri 8) { (bufset-u8 rec-tx (+ 3 ri) 0) (setq ri (+ ri 1)) })
                    (send-rec-state)
                } {
                    (ssu 26 0)
                    (send-rec-state)
                })
            )
        )
    })
})

;;; Unified Event Loop (CAN SID + CAN EID + QML Custom App Data)
(defun event-loop ()
    (loopwhile t
        (recv
            ((event-can-sid . ((? id) . (? d)))
                (cond
                    ((= id 0x100) (handle-100 d))
                    ((= id 0x20C) (handle-20c d))
                    ((= id 0x203) (handle-203 d))
                    ((= id 0x420) (handle-420 d))
                    ((= id 0x424) (handle-424 d))
                    (t nil)
                )
            )
            ((event-can-eid . ((? id) . (? d)))
                (cond
                    ((= id eid-tp-cm-rx) (handle-tp-cm d))
                    ((= id eid-tp-dt-rx) (handle-tp-dt d))
                    ((= id eid-param-rx) (handle-param-req d))
                    (t nil)
                )
            )
            ((event-data-rx . (? d))
                (match (trap (dispatch-qml d))
                    ((exit-ok _) nil)
                    ((exit-error (? err)) { (print (list "[SENDWAY-ERR]" err)) (send-rsp 0xbe 1 0) })
                )
            )
            (_ nil)
        )
    )
)

;;; Periodic CAN Scheduler & Watchdog Thread (20ms tick = 50Hz)
(defun scheduler-thd () {
    (var tick 0)
    (loopwhile t {
        ; 50 Hz Heartbeat to independent native C watchdog (300 ms fail-safe, mitigates vedderb/bldc#974)
        (if (= wd-ok 1)
            (wd-kick (if (= (x3-flg 8) 0) 1 0) (if (has-slave) (c-u8 2) 0) (if (= (su 9) 0) 1 0))
        )

        ; CAN 0x100 Safety Timeout -> zero throttle/brake/cruise overrides (dirty-only)
        (var tmo (* (c-u8 10) 0.1))
        (if (< tmo 0.2) (setq tmo 0.5))
        (if (and (= (x3-flg 8) 0) (or (= (su 0) 0) (> (secs-since last-100-t) tmo)))
            (zero-adc)
        )
        ; Dashboard power-off (>2s silence) -> automatically return to Standard Mode
        (if (and (= (su 0) 1) (= (su 2) 1) (> (secs-since last-100-t) 2.0)) {
            (ssu 2 0) (reset-mh) (reset-ch) (apply-profile 1)
        })

        ; Live Hold Detection (every 20ms) for Custom Combo & Recorder
        (if (or (= (su 26) 1) (and (= (su 2) 0) (!= (bitwise-and (c-u8 3) 16) 0))) {
            (var ht (hold-thresh-s))
            (var hf (su 25))
            (if (and (= (su 7) 1) (= (bitwise-and hf 1) 0) (>= (secs-since t-horn) ht)) {
                (ssu 25 (bitwise-or hf 1)) (setq hf (su 25)) (emit-combo-ev 0x15)
            })
            (if (and (= (su 11) 1) (= (bitwise-and hf 2) 0) (>= (secs-since t-brk) ht)) {
                (ssu 25 (bitwise-or hf 2)) (setq hf (su 25)) (emit-combo-ev 0x16)
            })
            (if (and (= (su 23) 1) (= (bitwise-and hf 4) 0) (>= (secs-since t-gas) ht)) {
                (ssu 25 (bitwise-or hf 4)) (setq hf (su 25)) (emit-combo-ev 0x17)
            })
            (if (and (!= (bitwise-and (su 24) 1) 0) (= (bitwise-and hf 8) 0) (>= (secs-since t-indl) ht)) {
                (ssu 25 (bitwise-or hf 8)) (setq hf (su 25)) (emit-combo-ev 0x18)
            })
            (if (and (!= (bitwise-and (su 24) 2) 0) (= (bitwise-and hf 16) 0) (>= (secs-since t-indr) ht)) {
                (ssu 25 (bitwise-or hf 16)) (setq hf (su 25)) (emit-combo-ev 0x19)
            })
        })

        ; 100ms frames (every 5 ticks): 0x211, 0x212, 0x343
        (if (= (mod tick 5) 0) {
            (patch-display-speed)
            (can-send-sid 0x211 buf-211)
            (can-send-sid 0x212 buf-212)
            (can-send-sid 0x343 tpl-zero)
        })

        ; 200ms frames (every 10 ticks): 0x341, 0x342, 0x344 + BMS 0x310, 0x311
        (if (= (mod tick 10) 0) {
            (can-send-sid 0x341 tpl-341)
            (can-send-sid 0x342 tpl-zero)
            (can-send-sid 0x344 tpl-zero)
            (if (= (x3-flg 4) 0) {
                (can-send-sid 0x310 tpl-310)
                (can-send-sid 0x311 tpl-311)
            })
        })

        ; 500ms frames (every 25 ticks): 0x401 + BMS 0x420-0x423, 0x425
        (if (= (mod tick 25) 0) {
            (can-send-sid 0x401 tpl-341)
            (if (= (x3-flg 4) 0) {
                (patch-battery)
                (can-send-sid 0x420 buf-420)
                (can-send-sid 0x421 tpl-421)
                (can-send-sid 0x422 tpl-422)
                (can-send-sid 0x423 tpl-423)
                (can-send-sid 0x425 tpl-425)
            })
        })

        ; 1000ms frames (every 50 ticks): BMS 0x424 clock
        (if (= (mod tick 50) 0) {
            (if (= (x3-flg 4) 0) {
                (bms-timer-patch)
                (can-send-sid 0x424 buf-424)
            })
        })

        ; 2000ms frames (every 100 ticks): BMS 0x500-0x502
        (if (= (mod tick 100) 0) {
            (if (= (x3-flg 4) 0) {
                (can-send-sid 0x500 tpl-500)
                (can-send-sid 0x501 tpl-501)
                (can-send-sid 0x502 tpl-502)
            })
        })

        (setq tick (mod (+ tick 1) 100))
        (sleep 0.02)
    })
})

;;; Entry point called on every boot from saved Flash image
(defun main () {
    (define cfg (bufcreate 48))
    (define st (bufcreate 32))
    (define mode-hist (bufcreate 8))
    (define combo-hist (bufcreate 8))
    (define rsp-buf (bufcreate 3))
    (define live-buf (bufcreate 29))
    (define rec-tx (bufcreate 11))

    ; Mutable TX buffers
    (define buf-211 (bufcreate 8))
    (bufset-u8 buf-211 0 0xE4) (bufset-u8 buf-211 1 0xE8) (bufset-u8 buf-211 2 0x2E)

    (define buf-212 (bufcreate 8))
    (bufset-u8 buf-212 0 0x48) (bufset-u8 buf-212 1 0x01) (bufset-u8 buf-212 7 0x59)

    (define buf-420 (bufcreate 8))
    (define buf-424 (bufcreate 8))
    (define tp-buf  (bufcreate 12))
    (define tp-tx   (bufcreate 8))
    (define param-tx (bufcreate 5))

    (define last-100-t (systime))
    (define hold-t (systime))
    (define t-horn (systime))
    (define t-brk  (systime))
    (define t-gas  (systime))
    (define t-indl (systime))
    (define t-indr (systime))
    (define t-combo (systime))
    (define t-cc-hold (systime))
    (define bms-clk-base 0u32)
    (define bms-clk-t (systime))
    (define nb-bms-ok 0)
    (define nb-bms-t (systime))
    (define nb-v100 0)
    (define nb-c100 0)
    (define nb-s10 0)
    (define tp-size 0)
    (define tp-pkts 0)
    (define adc-zeroed 0)
    (define wd-ok 0)

    (match (trap (load-native-lib wd-lib))
        ((exit-ok _) (setq wd-ok 1))
        (_ (setq wd-ok 0))
    )

    ; Default state: Drive profile (0x05), rear-light unknown (0x00), ext-adc-applied=255, light-on=255
    (ssu 1 0x05)
    (ssu 6 0x00)
    (ssu 20 255)
    (ssu 28 255)
    (reset-mh)
    (reset-ch)

    (eep-load)
    (sync-ext-adc)
    (apply-profile 1)
    (gc)

    (event-register-handler (spawn 140 event-loop))
    (event-enable 'event-can-sid)
    (event-enable 'event-can-eid)
    (event-enable 'event-data-rx)
    (spawn 120 scheduler-thd)
    (print (if (= wd-ok 1) "[SENDWAY-X3] Ready (C-WD)" "[SENDWAY-X3] Ready"))
})

@const-end

(image-save)
(main)
