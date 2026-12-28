import QtQuick 2.7
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

import Vedder.vesc.vescinterface 1.0
import Vedder.vesc.commands 1.0
import Vedder.vesc.utility 1.0

Rectangle {
    id: root
    anchors.fill: parent
    color: cBg
    clip: true

    // =========================================================================
    // Design Tokens
    // =========================================================================
    readonly property string pkgVer:      "v0.1-alpha"
    readonly property color cBg:          "#0a0a0b"
    readonly property color cCard:        "#121214"
    readonly property color cElev:        "#1a1a1d"
    readonly property color cBorder:      "#252529"
    readonly property color cBorderStr:   "#36363d"
    readonly property color cText:        "#f3f3f5"
    readonly property color cMuted:       "#8b8b94"
    readonly property color cAccent:      "#f2741f"
    readonly property color cAccentSoft:  "#24f2741f"
    readonly property color cAccentText:  "#0a0a0b"
    readonly property color cOk:          "#22c55e"
    readonly property color cOkText:      "#86efac"
    readonly property color cWarn:        "#f59e3d"
    readonly property color cDanger:      "#ef4444"
    readonly property color cDangerText:  "#fca5a5"
    readonly property color cInfo:        "#38bdf8"

    property Commands mCommands: VescIf.commands()
    property bool isWide: width >= 760
    property int activeTab: 0
    property string lang: (Qt.locale().name.toLowerCase().indexOf("de") === 0) ? "de" : "en"
    property bool lispLoaded: false
    property bool lispDirty: false
    property bool vescConnected: VescIf.isPortConnected()
    property bool cfgAutoRequested: false
    readonly property bool isMoving: liveKmh >= 1.0

    function tr(de, en) { return lang === "de" ? de : en; }
    function clampInt(t, lo, hi, fb) {
        var n = parseInt(String(t).trim(), 10);
        if (isNaN(n)) return fb;
        return Math.max(lo, Math.min(hi, n));
    }
    function clampFloat(t, lo, hi, fb) {
        var n = parseFloat(String(t).replace(",", ".").trim());
        if (isNaN(n)) return fb;
        return Math.max(lo, Math.min(hi, n));
    }
    function two(n) { return (n < 10 ? "0" : "") + n; }

    // Toast notification
    property string toastMsg: ""
    property color toastColor: cAccent
    function showToast(msg, col) {
        toastMsg = msg;
        toastColor = col || cAccent;
        toastTimer.restart();
    }
    Timer { id: toastTimer; interval: 3200; onTriggered: toastMsg = "" }

    // =========================================================================
    // TAB 1: Live Telemetry State (0x11, 29 bytes)
    // =========================================================================
    property int    liveRxOk: 0
    property int    liveX3Prof: 0
    property int    liveSMode: 0
    property int    liveIndicator: 0
    property int    liveRearLight: 0x00
    property int    liveHorn: 0
    property int    liveActLimKmh: 0
    property int    liveDashLimKmh: 0
    property real   liveKmh: 0.0
    property int    liveThrottle: 0
    property int    liveBrake: 0
    property real   liveVin: 0.0
    property real   liveCurr: 0.0
    property int    liveBattPct: 0
    property int    liveFetT: 0
    property int    liveMotT: 0
    property int    liveSlvFetT: 0
    property int    liveSlvMotT: 0
    property int    liveClkH: 0
    property int    liveClkM: 0
    property int    liveClkS: 0
    property int    liveActRearA: 0
    property int    liveActFrontA: 0

    function x3ProfileName(p) {
        if (p === 0x01) return "WALK";
        if (p === 0x02) return "ECO";
        if (p === 0x05) return "DRIVE";
        if (p === 0x03) return "SPORT";
        if (p === 0x04) return "RACE";
        return "—";
    }
    function indicatorName(b) {
        var l = (b & 0x01) !== 0, r = (b & 0x02) !== 0;
        if (l && r) return tr("WARNBLINKER", "HAZARD");
        if (l) return tr("LINKS", "LEFT");
        if (r) return tr("RECHTS", "RIGHT");
        return tr("AUS", "OFF");
    }
    function rearLightName(b) {
        if (b === 0x12) return tr("LADEN", "CHARGING");
        if (b === 0x14 || b === 0x44 || b === 0x54) return tr("AN", "ON");
        if (b === 0x16 || b === 0x56) return tr("BREMSE", "BRAKE");
        if (b === 0x18 || b === 0x48 || b === 0x58) return tr("BREMS-BLINKEN", "FLASH BRAKE");
        if (b === 0x64) return "XLIGHT";
        if (b === 0x50) return "DRL / " + tr("AUS", "OFF");
        return tr("AUS", "OFF");
    }
    function detectedModel() {
        if (!liveRxOk) return "";
        var hi = liveRearLight & 0xF0;
        if (liveX3Prof === 0x04 || hi === 0x50) return "GT3";
        if (hi === 0x40 || liveRearLight === 0x64) return "ZT3";
        if (hi === 0x10) return "G3";
        return "X3";
    }
    function adcStr(raw) {
        var v = (Math.min(200, raw) / 200.0 * 3.3);
        return raw + "  (" + v.toFixed(2) + " V)";
    }

    // =========================================================================
    // TAB 2: LispBM Config State (0x12/0x03, 48 bytes)
    // =========================================================================
    property bool   cfgDualEnable: false
    property int    cfgSlaveId: 0
    property int    savedSlaveId: 0
    property var    savedProfFront: [20, 35, 50, 65, 30, 55, 80, 100]
    property int    cfgUnlockFlags: 8
    property string cfgModeSeq: "E-D-S-D-S"
    property real   cfgHoldExit: 0.50
    property real   cfgHoldThresh: 0.5
    property int    cfgUnlockMinKmh: 1
    property int    cfgUnlockMaxKmh: 8
    property var    cfgCombo: [8, 9, 0x15, 6]
    property bool   recActive: false
    property int    manualEvIdx: 4
    property bool   manualEvHold: false
    property bool   cfgBypassWarn: true
    property bool   cfgFreezeBatt: false
    property int    cfgBmsMode: 0
    property bool   cfgExtAdc: true
    property bool   cfgDisableProfSw: false
    property int    cfgCruiseMode: 0
    property real   cfgCanTimeout: 0.5

    readonly property bool isCustomCombo: (cfgUnlockFlags & 16) !== 0
    readonly property int  speedGateMode: (cfgUnlockFlags >> 2) & 3 // 0=any, 2=standstill, 3=window

    function comboEvSupportsHold(code) {
        return code >= 5 && code <= 9; // Horn, Brake, Gas, Turn L, Turn R
    }
    function comboEvLabel(ev) {
        var code = ev & 0x0F;
        var hold = (ev & 0x10) !== 0;
        var base = "?";
        if (code === 1) base = "WALK";
        else if (code === 2) base = "ECO";
        else if (code === 3) base = "DRIVE";
        else if (code === 4) base = "SPORT";
        else if (code === 5) base = tr("HUPE", "HORN");
        else if (code === 6) base = tr("BREMSE", "BRAKE");
        else if (code === 7) base = tr("GAS", "GAS");
        else if (code === 8) base = tr("BLINK L", "TURN L");
        else if (code === 9) base = tr("BLINK R", "TURN R");
        else if (code === 10) base = tr("LICHT", "LIGHT");
        return hold ? (base + " · HOLD") : base;
    }
    function comboEvColor(ev) {
        var code = ev & 0x0F;
        if (code >= 1 && code <= 4) return "#38bdf8";
        if (code === 5) return cWarn;
        if (code === 6) return cDanger;
        if (code === 7) return cOk;
        if (code === 8 || code === 9) return "#eab308";
        if (code === 10) return "#a78bfa";
        return cMuted;
    }
    function startComboRec() {
        if (!VescIf.isPortConnected()) { showToast(tr("VESC nicht verbunden — Aufnahme nur mit aktivem Display möglich.", "VESC not connected — recording requires live display."), cWarn); return; }
        cfgCombo = [];
        recActive = true;
        cfgRev++;
        mCommands.sendCustomAppData(makeCmd([0x05, 1]));
    }
    function stopComboRec() {
        recActive = false;
        if (VescIf.isPortConnected()) mCommands.sendCustomAppData(makeCmd([0x05, 0]));
    }
    function comboError() {
        if (!isCustomCombo) return "";
        if (!cfgCombo || cfgCombo.length < 2) return tr("Mindestens 2 Schritte erforderlich (2–8).", "Minimum 2 steps required (2–8).");
        if (cfgCombo.length > 8) return tr("Maximal 8 Schritte erlaubt.", "Maximum 8 steps allowed.");
        for (var i = 1; i < cfgCombo.length; i++) {
            var a = cfgCombo[i - 1] & 0x0F, b = cfgCombo[i] & 0x0F;
            if (a >= 1 && a <= 4 && a === b) {
                return tr("Zwei identische Modi hintereinander (" + comboEvLabel(a) + " → " + comboEvLabel(b) + ") nicht möglich!", "Two identical modes in a row (" + comboEvLabel(a) + " → " + comboEvLabel(b) + ") are not possible!");
            }
        }
        return "";
    }
    function comboValid() {
        return comboError() === "";
    }
    function speedGateValid() {
        return speedGateMode !== 3 || (cfgUnlockMinKmh >= 0 && cfgUnlockMaxKmh >= cfgUnlockMinKmh && cfgUnlockMaxKmh >= 1);
    }

    // 8 slots: [0..3] Standard (W, E, D, S), [4..7] S-Mode (W, E, D, S)
    property var cfgProfKmh:   [6, 15, 20, 22, 10, 25, 45, 75]
    property var cfgProfRear:  [25, 40, 60, 75, 35, 65, 90, 120]
    property var cfgProfFront: [0, 0, 0, 0, 0, 0, 0, 0]
    property int cfgRev: 0

    // =========================================================================
    // Helpers & Binary Protocol
    // =========================================================================
    function makeCmd(arr) {
        var ab = new ArrayBuffer(arr.length);
        var v = new Uint8Array(ab);
        for (var i = 0; i < arr.length; i++) v[i] = arr[i] & 0xFF;
        return ab;
    }

    function requestLispConfig() {
        if (!VescIf.isPortConnected()) return;
        mCommands.sendCustomAppData(makeCmd([0x02]));
    }

    // Mode sequence: 3..8 steps of W(0), E(1), D(2), S(3)
    function validateModeSeq(str) {
        var cleaned = String(str || "").trim().toUpperCase();
        if (!cleaned) return { ok: false, steps: [], err: tr("Bitte eine Modus-Folge (W/E/D/S) angeben.", "Enter a mode sequence (W/E/D/S).") };
        var tokens = cleaned.split(/[\s,;.\-]+/).filter(function(t) { return t.length > 0; });
        var steps = [];
        var map = { "W": 0, "E": 1, "D": 2, "S": 3, "0": 0, "1": 1, "2": 2, "3": 3 };
        var names = ["W", "E", "D", "S"];
        for (var i = 0; i < tokens.length; i++) {
            var tok = tokens[i];
            for (var c = 0; c < tok.length; c++) {
                var ch = tok.charAt(c);
                if (!(ch in map)) {
                    return { ok: false, steps: [], err: tr("Nur W (Walk), E (Eco), D (Drive), S (Sport) erlaubt.", "Only W (Walk), E (Eco), D (Drive), S (Sport) allowed.") };
                }
                steps.push(map[ch]);
            }
        }
        if (steps.length < 3) return { ok: false, steps: steps, err: tr("Mindestens 3 Schritte erforderlich (3–8).", "Minimum 3 steps required (3–8).") };
        if (steps.length > 8) return { ok: false, steps: steps, err: tr("Maximal 8 Schritte erlaubt (aktuell " + steps.length + ").", "Maximum 8 steps allowed (currently " + steps.length + ").") };
        for (var j = 1; j < steps.length; j++) {
            if (steps[j] === steps[j - 1]) {
                return { ok: false, steps: steps, err: tr("Keine gleichen Modi hintereinander (" + names[steps[j-1]] + " → " + names[steps[j]] + ")!", "No identical consecutive modes (" + names[steps[j-1]] + " → " + names[steps[j]] + ")!") };
            }
        }
        var pk = 0, labels = [];
        for (var k = 0; k < steps.length; k++) {
            pk |= (steps[k] & 3) << (k * 2);
            labels.push(names[steps[k]]);
        }
        return { ok: true, steps: steps, len: steps.length, packed: pk, text: labels.join("-"), err: "" };
    }

    function unpackModeSeq(len, pk) {
        var names = ["W", "E", "D", "S"];
        if (len < 3 || len > 8) return "E-D-S-D-S";
        var arr = [];
        for (var i = 0; i < len; i++) arr.push(names[(pk >> (i * 2)) & 3]);
        return arr.join("-");
    }

    function saveLispConfig() {
        if (!VescIf.isPortConnected()) return;
        if (recActive) stopComboRec();
        if (isMoving) { showToast(tr("Gesperrt: Nur im Stillstand (< 1 km/h) speicherbar!", "Blocked: Save only at standstill (< 1 km/h)!"), cDanger); return; }
        if (cfgDualEnable && cfgSlaveId <= 0) { showToast(tr("Bitte gültige Slave CAN ID (> 0) eintragen oder Single-Motor wählen!", "Enter a valid Slave CAN ID (> 0) or switch to Single Motor!"), cDanger); return; }
        if (cfgHoldExit < 0.10) { showToast(tr("Exit-Haltezeit muss mindestens 0.10 s betragen!", "Exit Hold Time must be at least 0.10 s!"), cDanger); return; }
        var mv = validateModeSeq(cfgModeSeq);
        if (!isCustomCombo && !mv.ok) { showToast("Unlock-Sequenz: " + mv.err, cDanger); return; }
        if (isCustomCombo && !comboValid()) { showToast(tr("Key-Combo braucht 2–8 Schritte!", "Key Combo requires 2–8 steps!"), cDanger); return; }
        if (!speedGateValid()) { showToast(tr("Geschwindigkeitsfenster ungültig (Max ≥ Min)!", "Invalid speed window (Max ≥ Min)!"), cDanger); return; }
        if (mv.ok) cfgModeSeq = mv.text;

        var a = new Array(48);
        a[0] = 0x03;
        a[1] = cfgDualEnable ? 1 : 0;
        a[2] = Math.max(0, Math.min(254, cfgSlaveId));
        a[3] = cfgUnlockFlags & 0x1F;
        a[4] = mv.ok ? mv.len : 5;
        var pk = mv.ok ? mv.packed : 0x03B9;
        a[5] = (pk >> 8) & 0xFF;
        a[6] = pk & 0xFF;
        var he = Math.round(cfgHoldExit * 100);
        a[7] = (he >> 8) & 0xFF;
        a[8] = he & 0xFF;
        a[9] = (cfgBypassWarn ? 1 : 0) | (cfgFreezeBatt ? 2 : 0) | (cfgBmsMode === 1 ? 4 : 0)
             | (cfgExtAdc ? 8 : 0) | (cfgDisableProfSw ? 16 : 0) | ((cfgCruiseMode & 3) << 5);
        a[10] = Math.max(2, Math.min(50, Math.round(cfgCanTimeout * 10)));
        a[11] = Math.max(3, Math.min(15, Math.round(cfgHoldThresh * 10)));
        for (var i = 0; i < 8; i++) {
            a[12 + i] = Math.max(1, Math.min(255, cfgProfKmh[i]));
            a[20 + i] = Math.max(0, Math.min(255, cfgProfRear[i]));
            a[28 + i] = Math.max(0, Math.min(255, cfgProfFront[i]));
        }
        a[36] = Math.max(0, Math.min(50, cfgUnlockMinKmh));
        a[37] = Math.max(1, Math.min(80, cfgUnlockMaxKmh));
        var cl = cfgCombo ? Math.min(8, cfgCombo.length) : 0;
        a[38] = cl;
        for (var j = 0; j < 8; j++) a[39 + j] = (j < cl) ? (cfgCombo[j] & 0x1F) : 0;
        a[47] = 0;
        mCommands.sendCustomAppData(makeCmd(a));
    }

    function parseLispConfig(rx) {
        if (rx.length < 36) return;
        cfgDualEnable    = rx[1] !== 0;
        cfgSlaveId       = cfgDualEnable ? rx[2] : 0;
        savedSlaveId     = rx[2] > 0 ? rx[2] : 0;
        cfgUnlockFlags   = rx[3] & 0x1F;
        cfgModeSeq       = unpackModeSeq(rx[4], (rx[5] << 8) | rx[6]);
        cfgHoldExit      = ((rx[7] << 8) | rx[8]) / 100.0;
        var xf           = rx[9];
        cfgBypassWarn    = (xf & 1) !== 0;
        cfgFreezeBatt    = (xf & 2) !== 0;
        cfgBmsMode       = (xf & 4) !== 0 ? 1 : 0;
        cfgExtAdc        = (xf & 8) !== 0;
        cfgDisableProfSw = (xf & 16) !== 0;
        cfgCruiseMode    = Math.min(2, (xf >> 5) & 3);
        cfgCanTimeout    = Math.max(0.2, rx[10] / 10.0);
        cfgHoldThresh    = (rx[11] >= 3 && rx[11] <= 15) ? (rx[11] / 10.0) : 0.5;

        var kmh = [], rear = [], front = [];
        for (var i = 0; i < 8; i++) {
            kmh.push(rx[12 + i]);
            rear.push(rx[20 + i]);
            front.push(rx[28 + i]);
        }
        cfgProfKmh = kmh;
        cfgProfRear = rear;
        if (cfgDualEnable) {
            cfgProfFront = front;
            if (front.some(function(v) { return v > 0; })) savedProfFront = front.slice();
        } else {
            cfgProfFront = [0, 0, 0, 0, 0, 0, 0, 0];
        }
        if (rx.length >= 48) {
            cfgUnlockMinKmh = rx[36];
            cfgUnlockMaxKmh = Math.max(1, rx[37]);
            var cl = Math.min(8, rx[38]);
            var cb = [];
            for (var j = 0; j < cl; j++) {
                if ((rx[39 + j] & 0x0F) > 0) cb.push(rx[39 + j] & 0x1F);
            }
            cfgCombo = cb;
        }
        lispLoaded = true;
        lispDirty = false;
        cfgRev++;
    }

    // Adaptive live polling timer (500 ms on Tab 2 Diagnostics, 2000 ms on Tab 1 Config)
    Timer {
        id: pollTimer
        interval: activeTab === 1 ? 500 : 2000
        running: root.visible
        repeat: true
        onTriggered: {
            vescConnected = VescIf.isPortConnected();
            if (!vescConnected) {
                liveRxOk = 0; liveX3Prof = 0; liveSMode = 0;
                liveRearLight = 0x00; liveKmh = 0.0; liveThrottle = 0; liveBrake = 0;
                lispLoaded = false; cfgAutoRequested = false; recActive = false;
                return;
            }
            if (mCommands.getSendCan()) return;
            if (!lispLoaded && !cfgAutoRequested) {
                cfgAutoRequested = true;
                requestLispConfig();
            }
            mCommands.sendCustomAppData(makeCmd([0x01]));
        }
    }

    // Unified COMM_CUSTOM_APP_DATA Dispatcher
    Connections {
        target: mCommands
        function onCustomAppDataReceived(data) {
            if (!root.visible) return;
            var rx = new Uint8Array(data);
            if (rx.length < 2) return;
            var rsp = rx[0], st = rx[1];

            if (rsp === 0x11 && rx.length >= 29) {
                liveRxOk       = rx[1];
                liveX3Prof     = rx[2];
                liveSMode      = rx[3];
                liveIndicator  = rx[5];
                liveRearLight  = rx[6];
                liveHorn       = rx[7];
                liveActLimKmh  = rx[8];
                liveDashLimKmh = rx[9];
                liveKmh        = ((rx[10] << 8) | rx[11]) / 10.0;
                liveThrottle   = rx[12];
                liveBrake      = rx[13];
                liveVin        = ((rx[14] << 8) | rx[15]) / 10.0;
                var rawCurr    = (rx[16] << 8) | rx[17];
                if (rawCurr >= 0x8000) rawCurr -= 0x10000;
                liveCurr       = rawCurr / 10.0;
                liveBattPct    = rx[18];
                liveFetT       = rx[19];
                liveMotT       = rx[20];
                liveSlvFetT    = rx[21];
                liveSlvMotT    = rx[22];
                liveClkH       = rx[24];
                liveClkM       = rx[25];
                liveClkS       = rx[26];
                liveActRearA   = rx[27];
                liveActFrontA  = rx[28];
            } else if (rsp === 0x12) {
                var wasLoaded = lispLoaded;
                parseLispConfig(rx);
                if (wasLoaded || activeTab === 0) showToast(tr("X3-Konfiguration geladen", "X3 config loaded"), cOk);
            } else if (rsp === 0x13) {
                if (st === 0x01) { lispDirty = false; showToast(tr("Live übernommen & im EEPROM gespeichert!", "Applied live & saved to EEPROM!"), cOk); }
                else if (st === 0xFE) showToast(tr("Gesperrt: Nur im Stillstand (< 1 km/h) speicherbar!", "Blocked: Save only at standstill (< 1 km/h)!"), cDanger);
                else showToast(tr("EEPROM-Speicherfehler", "EEPROM save error"), cDanger);
            } else if (rsp === 0x14) {
                if (st === 0x01) { showToast(tr("Werkseinstellungen geladen", "Factory defaults restored"), cOk); requestLispConfig(); }
                else if (st === 0xFE) showToast(tr("Gesperrt: Nur im Stillstand (< 1 km/h) möglich!", "Blocked: Only allowed at standstill (< 1 km/h)!"), cDanger);
            } else if (rsp === 0x15 && rx.length >= 11) {
                var wasRec = recActive;
                recActive = rx[1] !== 0;
                var rl = Math.min(8, rx[2]);
                var recArr = [];
                for (var ri = 0; ri < rl; ri++) {
                    if ((rx[3 + ri] & 0x0F) > 0) recArr.push(rx[3 + ri] & 0x1F);
                }
                cfgCombo = recArr;
                if (rl > 0) lispDirty = true;
                cfgRev++;
                if (wasRec && !recActive && rl >= 8) {
                    showToast(tr("Aufnahme beendet (8/8 Schritte) — jetzt speichern!", "Recording complete (8/8 steps) — save now!"), cOk);
                }
            } else if (rsp === 0xBE) {
                showToast("LispBM Runtime Trap (0x" + st.toString(16) + ")", cDanger);
            }
        }
    }

    // Reusable Info Modal State
    property bool   infoOpen: false
    property string infoTitle: ""
    property string infoBody: ""
    function showInfo(t, b) { infoTitle = t; infoBody = b; infoOpen = true; }

    // =========================================================================
    // MAIN LAYOUT (Topbar + Slanted Racing Tabs + Content Stack)
    // =========================================================================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: isWide ? 14 : 8
        spacing: isWide ? 10 : 8

        // --- TOPBAR ---
        RowLayout {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            spacing: isWide ? 10 : 6

            // Slanted Orange Brand Bar
            Canvas {
                width: 16; height: 24
                onPaint: {
                    var ctx = getContext("2d"); ctx.clearRect(0, 0, width, height);
                    ctx.fillStyle = cAccent;
                    ctx.beginPath(); ctx.moveTo(5, 1); ctx.lineTo(15, 1); ctx.lineTo(11, 23); ctx.lineTo(1, 23); ctx.closePath(); ctx.fill();
                }
            }

            ColumnLayout {
                spacing: 1
                Layout.fillWidth: true; Layout.minimumWidth: 0
                Row {
                    spacing: 6
                    Layout.fillWidth: true
                    Text {
                        id: titleLbl
                        text: "SENDWAY X3"
                        color: cText; font.pixelSize: isWide ? 19 : 14; font.bold: true; font.italic: true
                    }
                    Text {
                        text: pkgVer
                        color: cAccent; font.pixelSize: isWide ? 10 : 9; font.bold: true
                        anchors.top: titleLbl.top; anchors.topMargin: 1
                    }
                }
                Text {
                    visible: isWide
                    text: tr("All-in-One VESC CAN Display & Lisp Konfigurator (G3 / GT3 / ZT3)", "All-in-One VESC CAN Display & Lisp Configurator (G3 / GT3 / ZT3)")
                    color: cMuted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true; Layout.minimumWidth: 0
                }
            }

            // Model / X3 Display Link Pill (gray badge with red dot/text when offline, green with G3/GT3/ZT3/X3 when online)
            Rectangle {
                property bool x3On: liveRxOk === 1
                height: 26; radius: 6; implicitWidth: mdlTopRow.implicitWidth + 16
                color: x3On ? "#1f22c55e" : cElev
                border.color: x3On ? "#7322c55e" : cBorder
                Row {
                    id: mdlTopRow; anchors.centerIn: parent; spacing: 6
                    Rectangle { width: 7; height: 7; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: parent.parent.x3On ? cOk : cDanger }
                    Text {
                        text: parent.parent.x3On ? (detectedModel() || "X3") : tr("X3 Getrennt", "X3 Offline")
                        color: parent.parent.x3On ? cOkText : cDangerText
                        font.pixelSize: 11; font.bold: true
                    }
                }
            }

            // Connection Pill
            Rectangle {
                property bool vOn: vescConnected
                height: 26; radius: 6; implicitWidth: connRow.implicitWidth + 16
                color: vOn ? "#1f22c55e" : cElev
                border.color: vOn ? "#7322c55e" : cBorder
                Row {
                    id: connRow; anchors.centerIn: parent; spacing: 6
                    Rectangle { width: 7; height: 7; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: parent.parent.vOn ? cOk : cMuted }
                    Text { text: parent.parent.vOn ? "VESC" : tr("Getrennt", "Offline"); color: parent.parent.vOn ? cOkText : cMuted; font.pixelSize: 11; font.bold: true }
                }
            }

            // Unsaved Pill
            Rectangle {
                visible: lispDirty
                height: 26; radius: 6; implicitWidth: dirtyLbl.implicitWidth + 14
                color: cAccentSoft; border.color: cAccent
                Text { id: dirtyLbl; anchors.centerIn: parent; text: tr("Ungespeichert", "Unsaved"); color: cWarn; font.pixelSize: 11; font.bold: true }
            }

            // DE / EN Button
            Rectangle {
                width: 54; height: 26; radius: 6; color: cElev; border.color: cBorderStr
                Text { anchors.centerIn: parent; text: lang.toUpperCase(); color: cText; font.pixelSize: 11; font.bold: true }
                MouseArea { anchors.fill: parent; onClicked: lang = (lang === "de" ? "en" : "de") }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: cBorder }

        // --- SLANTED RACING TABS ---
        Flickable {
            Layout.fillWidth: true
            height: 36
            contentWidth: tabRow.implicitWidth
            contentHeight: 36
            clip: true
            Row {
                id: tabRow
                spacing: 6
                Repeater {
                    model: [
                        { idx: 0, de: "1. LISP CONFIG", en: "1. LISP CONFIG" },
                        { idx: 1, de: "2. DIAGNOSE",    en: "2. DIAGNOSTICS" }
                    ]
                    delegate: Item {
                        width: tabTxt.implicitWidth + 32; height: 34
                        property bool isAct: activeTab === modelData.idx
                        Canvas {
                            anchors.fill: parent
                            property bool act: isAct
                            onActChanged: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d"); ctx.clearRect(0, 0, width, height);
                                ctx.beginPath();
                                ctx.moveTo(8, 1); ctx.lineTo(width - 1, 1); ctx.lineTo(width - 9, height - 1); ctx.lineTo(1, height - 1);
                                ctx.closePath();
                                ctx.fillStyle = act ? cAccent : cElev;
                                ctx.fill();
                                ctx.strokeStyle = act ? cAccent : cBorder;
                                ctx.lineWidth = 1; ctx.stroke();
                            }
                        }
                        Text {
                            id: tabTxt; anchors.centerIn: parent
                            text: lang === "de" ? modelData.de : modelData.en
                            color: isAct ? cAccentText : cMuted
                            font.pixelSize: 12; font.bold: true; font.italic: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                activeTab = modelData.idx;
                                if (!vescConnected) return;
                                if (activeTab === 0 && (!lispLoaded || !lispDirty)) requestLispConfig();
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB CONTENT STACK
        // =====================================================================
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            clip: true
            currentIndex: activeTab === 0 ? 1 : 0

            // -----------------------------------------------------------------
            // TAB 1: LIVE COCKPIT & DIAGNOSTICS
            // -----------------------------------------------------------------
            Flickable {
                id: t1Flick
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0
                contentWidth: width; contentHeight: t1Col.height + 20; clip: true
                ColumnLayout {
                    id: t1Col; width: t1Flick.width; spacing: 10

                    // Diagnostics Grid (2 columns desktop, 1 column mobile)
                    GridLayout {
                        Layout.fillWidth: true; columns: isWide ? 2 : 1; columnSpacing: 10; rowSpacing: 10

                        // Card 1: Gas, Bremse, Akku & Temperaturen
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; color: cCard; border.color: cBorder; radius: 8
                            implicitHeight: ioGrid.implicitHeight + 28
                            ColumnLayout {
                                id: ioGrid; anchors.fill: parent; anchors.margins: 12; spacing: 8
                                Text { text: tr("Gas, Bremse, Akku & Temperaturen", "Throttle, Brake, Battery & Temps"); color: cText; font.pixelSize: 14; font.bold: true }
                                GridLayout {
                                    Layout.fillWidth: true; columns: 2; rowSpacing: 7; columnSpacing: 10

                                    Text { text: cfgExtAdc ? tr("CAN Gas (EXT ADC):", "CAN Throttle (EXT ADC):") : tr("CAN Gas:", "CAN Throttle:"); color: cMuted; font.pixelSize: 12 }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 3
                                        Text { text: adcStr(liveThrottle); color: cText; font.pixelSize: 12; font.bold: true }
                                        Rectangle {
                                            Layout.fillWidth: true; height: 5; radius: 3; color: cElev
                                            Rectangle { width: parent.width * Math.min(1.0, liveThrottle / 200.0); height: parent.height; radius: 3; color: cOk }
                                        }
                                    }

                                    Text { text: cfgExtAdc ? tr("CAN Bremse (EXT ADC):", "CAN Brake (EXT ADC):") : tr("CAN Bremse:", "CAN Brake:"); color: cMuted; font.pixelSize: 12 }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 3
                                        Text { text: adcStr(liveBrake); color: cText; font.pixelSize: 12; font.bold: true }
                                        Rectangle {
                                            Layout.fillWidth: true; height: 5; radius: 3; color: cElev
                                            Rectangle { width: parent.width * Math.min(1.0, liveBrake / 200.0); height: parent.height; radius: 3; color: cDanger }
                                        }
                                    }

                                    Text { text: tr("Akku (V / A / %):", "Battery (V / A / %):"); color: cMuted; font.pixelSize: 12 }
                                    Text { text: liveVin.toFixed(1) + " V · " + liveCurr.toFixed(1) + " A · " + liveBattPct + " %"; color: cText; font.pixelSize: 12; font.bold: true }

                                    Text { text: "Master FET / Motor:"; color: cMuted; font.pixelSize: 12 }
                                    Text { text: liveFetT + " °C / " + liveMotT + " °C"; color: cText; font.pixelSize: 12; font.bold: true }

                                    Text { visible: cfgDualEnable; text: "Slave FET / Motor:"; color: cMuted; font.pixelSize: 12 }
                                    Text { visible: cfgDualEnable; text: liveSlvFetT + " °C / " + liveSlvMotT + " °C"; color: cText; font.pixelSize: 12; font.bold: true }
                                }
                            }
                        }

                        // Card 2: X3 Display & Signale
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; color: cCard; border.color: cBorder; radius: 8
                            implicitHeight: sigGrid.implicitHeight + 28
                            ColumnLayout {
                                id: sigGrid; anchors.fill: parent; anchors.margins: 12; spacing: 8
                                Text { text: tr("X3 Display & Signale", "X3 Display & Signals"); color: cText; font.pixelSize: 14; font.bold: true }
                                GridLayout {
                                    Layout.fillWidth: true; columns: 2; rowSpacing: 7; columnSpacing: 10
                                    Text { text: tr("Aktives Profil:", "Active Profile:"); color: cMuted; font.pixelSize: 12 }
                                    Text {
                                        text: (liveRxOk ? (liveSMode ? "S-MODE · " : "POLICE · ") : "")
                                            + x3ProfileName(liveX3Prof) + " (" + liveActLimKmh + " km/h · "
                                            + (cfgDualEnable ? (liveActRearA + " / " + liveActFrontA + " A") : (liveActRearA + " A")) + ")"
                                        color: !liveRxOk ? cText : (liveSMode ? cDangerText : cOkText); font.pixelSize: 12; font.bold: true
                                    }

                                    Text { text: tr("Dashboard-Limit:", "Dashboard Limit:"); color: cMuted; font.pixelSize: 12 }
                                    Text { text: liveDashLimKmh > 0 ? (liveDashLimKmh + " km/h") : "—"; color: cText; font.pixelSize: 12; font.bold: true }

                                    Text { text: tr("Blinker:", "Indicator:"); color: cMuted; font.pixelSize: 12 }
                                    Rectangle {
                                        property bool indOn: (liveIndicator & 0x03) !== 0
                                        height: 20; width: indLbl.implicitWidth + 12; radius: 4
                                        color: indOn ? cAccentSoft : cElev
                                        border.color: indOn ? cAccent : cBorder
                                        Text { id: indLbl; anchors.centerIn: parent; text: indicatorName(liveIndicator); color: parent.indOn ? cWarn : cMuted; font.pixelSize: 10; font.bold: true }
                                    }

                                    Text { text: tr("Licht:", "Light:"); color: cMuted; font.pixelSize: 12 }
                                    Rectangle {
                                        property bool isBrk: liveRearLight === 0x16 || liveRearLight === 0x56 || liveRearLight === 0x18 || liveRearLight === 0x48 || liveRearLight === 0x58
                                        property bool isOn: liveRearLight !== 0x10 && liveRearLight !== 0x50 && liveRearLight !== 0
                                        height: 20; width: rlLbl.implicitWidth + 12; radius: 4
                                        color: isBrk ? "#33ef4444" : (isOn ? "#2438bdf8" : cElev)
                                        border.color: isBrk ? cDanger : (isOn ? "#8038bdf8" : cBorder)
                                        Text { id: rlLbl; anchors.centerIn: parent; text: rearLightName(liveRearLight); color: parent.isBrk ? cDangerText : (parent.isOn ? "#7dd3fc" : cMuted); font.pixelSize: 10; font.bold: true }
                                    }

                                    Text { text: tr("Hupe:", "Horn:"); color: cMuted; font.pixelSize: 12 }
                                    Rectangle {
                                        property bool hornOn: liveHorn !== 0
                                        height: 20; width: hrnLbl.implicitWidth + 12; radius: 4
                                        color: hornOn ? cAccentSoft : cElev
                                        border.color: hornOn ? cAccent : cBorder
                                        Text { id: hrnLbl; anchors.centerIn: parent; text: parent.hornOn ? tr("AKTIV", "ACTIVE") : tr("AUS", "OFF"); color: parent.hornOn ? cWarn : cMuted; font.pixelSize: 10; font.bold: true }
                                    }

                                    Text { text: tr("Gas:", "Throttle:"); color: cMuted; font.pixelSize: 12 }
                                    Rectangle {
                                        property bool gasOn: liveThrottle > 10
                                        height: 20; width: gasLbl.implicitWidth + 12; radius: 4
                                        color: gasOn ? "#1f22c55e" : cElev
                                        border.color: gasOn ? "#7322c55e" : cBorder
                                        Text { id: gasLbl; anchors.centerIn: parent; text: parent.gasOn ? tr("AKTIV", "ACTIVE") : tr("AUS", "OFF"); color: parent.gasOn ? cOkText : cMuted; font.pixelSize: 10; font.bold: true }
                                    }

                                    Text { text: tr("Bremse:", "Brake:"); color: cMuted; font.pixelSize: 12 }
                                    Rectangle {
                                        property bool brkOn: liveBrake > 10
                                        height: 20; width: brkLbl.implicitWidth + 12; radius: 4
                                        color: brkOn ? "#33ef4444" : cElev
                                        border.color: brkOn ? cDanger : cBorder
                                        Text { id: brkLbl; anchors.centerIn: parent; text: parent.brkOn ? tr("AKTIV", "ACTIVE") : tr("AUS", "OFF"); color: parent.brkOn ? cDangerText : cMuted; font.pixelSize: 10; font.bold: true }
                                    }

                                    Text { text: tr("BMS Uhr:", "BMS Clock:"); color: cMuted; font.pixelSize: 12 }
                                    Text { text: two(liveClkH) + ":" + two(liveClkM) + ":" + two(liveClkS); color: cText; font.pixelSize: 12; font.family: "monospace"; font.bold: true }
                                }
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // TAB 2: LISP CONFIGURATOR (EEPROM Live)
            // -----------------------------------------------------------------
            Flickable {
                id: t2Flick
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0
                contentWidth: width; contentHeight: t2Col.height + 24; clip: true
                ColumnLayout {
                    id: t2Col; width: t2Flick.width; spacing: 10

                    // Toolbar
                    GridLayout {
                        Layout.fillWidth: true; columns: isWide ? 2 : 1; columnSpacing: 8; rowSpacing: 6
                        Flow {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: isWide ? 8 : 6
                            Button {
                                text: tr("Aus VESC laden", "Load from VESC")
                                enabled: vescConnected
                                implicitHeight: isWide ? 38 : 34; leftPadding: isWide ? 16 : 10; rightPadding: isWide ? 16 : 10
                                background: Rectangle { radius: 4; color: parent.down ? "#15803d" : "#16a34a"; opacity: parent.enabled ? 1.0 : 0.38 }
                                contentItem: Text { text: parent.text.toUpperCase(); color: "#ffffff"; font.pixelSize: isWide ? 13 : 11; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; opacity: parent.enabled ? 1.0 : 0.6 }
                                onClicked: requestLispConfig()
                            }
                            Button {
                                text: tr("Live speichern (EEPROM)", "Save Live (EEPROM)")
                                enabled: vescConnected && lispLoaded && !isMoving && (!cfgDualEnable || cfgSlaveId > 0) && cfgHoldExit >= 0.10 && (isCustomCombo ? comboValid() : validateModeSeq(cfgModeSeq).ok) && speedGateValid()
                                implicitHeight: isWide ? 38 : 34; leftPadding: isWide ? 16 : 10; rightPadding: isWide ? 16 : 10
                                background: Rectangle { radius: 4; color: parent.down ? "#d96518" : cAccent; opacity: parent.enabled ? 1.0 : 0.38 }
                                contentItem: Text { text: parent.text.toUpperCase(); color: "#ffffff"; font.pixelSize: isWide ? 13 : 11; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; opacity: parent.enabled ? 1.0 : 0.6 }
                                onClicked: { root.forceActiveFocus(); Qt.callLater(saveLispConfig); }
                            }
                            Rectangle {
                                visible: !lispLoaded
                                height: 32; radius: 6; implicitWidth: lispLoadLbl.implicitWidth + 16
                                color: cElev; border.color: cBorderStr
                                Text { id: lispLoadLbl; anchors.centerIn: parent; text: vescConnected ? tr("Lade aus VESC...", "Loading from VESC...") : tr("Nicht verbunden", "Disconnected"); color: cWarn; font.pixelSize: 11; font.bold: true }
                            }
                        }
                        Button {
                            text: tr("Werkseinstellungen", "Factory Reset")
                            enabled: vescConnected && !isMoving
                            Layout.alignment: isWide ? Qt.AlignRight : Qt.AlignLeft
                            implicitHeight: isWide ? 38 : 34; leftPadding: isWide ? 16 : 10; rightPadding: isWide ? 16 : 10
                            background: Rectangle { radius: 4; color: parent.down ? "#b91c1c" : "#dc2626"; opacity: parent.enabled ? 1.0 : 0.38 }
                            contentItem: Text { text: parent.text.toUpperCase(); color: "#ffffff"; font.pixelSize: isWide ? 13 : 11; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; opacity: parent.enabled ? 1.0 : 0.6 }
                            onClicked: mCommands.sendCustomAppData(makeCmd([0x04]))
                        }
                    }

                    // Top Settings Grid (Motor/CAN + Unlock)
                    GridLayout {
                        enabled: lispLoaded; opacity: lispLoaded ? 1.0 : 0.45
                        Layout.fillWidth: true; columns: isWide ? 2 : 1; columnSpacing: 10; rowSpacing: 10

                        // Card 1: Motor & CAN
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0; clip: true; color: cCard; border.color: cBorder; radius: 8
                            implicitHeight: cMotCol.implicitHeight + 24
                            ColumnLayout {
                                id: cMotCol; anchors.fill: parent; anchors.margins: 12; spacing: 8
                                Text { text: tr("Motor & CAN", "Motor & CAN"); color: cText; font.pixelSize: 14; font.bold: true }

                                Switch {
                                    text: tr("Dual-Motor (Slave)", "Dual Motor (Slave)")
                                    checked: cfgDualEnable
                                    onToggled: {
                                        cfgDualEnable = checked;
                                        if (!checked) {
                                            if (cfgSlaveId > 0) savedSlaveId = cfgSlaveId;
                                            if (cfgProfFront.some(function(v) { return v > 0; })) savedProfFront = cfgProfFront.slice();
                                            cfgSlaveId = 0;
                                            cfgProfFront = [0, 0, 0, 0, 0, 0, 0, 0];
                                        } else {
                                            cfgSlaveId = savedSlaveId > 0 ? savedSlaveId : 0;
                                            cfgProfFront = savedProfFront.slice();
                                        }
                                        lispDirty = true;
                                        cfgRev++;
                                    }
                                }

                                RowLayout {
                                    Text { text: "Slave CAN ID:"; color: cMuted; font.pixelSize: 12; Layout.fillWidth: true }
                                    TextField {
                                        Layout.preferredWidth: 82; implicitHeight: 30; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 24
                                        selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly; enabled: cfgDualEnable
                                        color: (cfgDualEnable && cfgSlaveId <= 0) ? cDangerText : (cfgDualEnable ? cText : cMuted); font.pixelSize: 12
                                        property int rev: cfgRev; onRevChanged: text = String(cfgSlaveId)
                                        text: String(cfgSlaveId)
                                        background: Rectangle {
                                            color: cElev
                                            border.color: (cfgDualEnable && cfgSlaveId <= 0) ? cDanger : (parent.activeFocus ? cAccent : cBorderStr)
                                            border.width: ((cfgDualEnable && cfgSlaveId <= 0) || parent.activeFocus) ? 1.5 : 1
                                            radius: 6
                                        }
                                        Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "ID"; color: cMuted; font.pixelSize: 10 }
                                        onEditingFinished: { cfgSlaveId = clampInt(text, 0, 254, cfgSlaveId); if (cfgSlaveId > 0) savedSlaveId = cfgSlaveId; text = String(cfgSlaveId); lispDirty = true; }
                                    }
                                    Rectangle {
                                        width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                        Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                        MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Slave CAN ID", "Slave CAN ID"), tr("CAN-ID des Front-VESC im Dual-Motor-Betrieb. Bei 0 ist der Slave deaktiviert — im Dual-Modus muss die eigene CAN-ID (> 0) eingetragen werden.", "CAN ID of the front VESC in Dual-Motor mode. 0 disables the slave — in Dual mode you must enter your own slave CAN ID (> 0).")) }
                                    }
                                }
                                Text {
                                    visible: cfgDualEnable && cfgSlaveId <= 0
                                    text: tr("Bitte Slave CAN ID (> 0) eintragen oder Dual-Motor deaktivieren.", "Enter Slave CAN ID (> 0) or disable Dual Motor.")
                                    color: cDangerText; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                }

                                RowLayout {
                                    Text { text: tr("CAN Watchdog:", "CAN Watchdog:"); color: cMuted; font.pixelSize: 12; Layout.fillWidth: true }
                                    TextField {
                                        Layout.preferredWidth: 82; implicitHeight: 30; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 20
                                        selectByMouse: true; inputMethodHints: Qt.ImhFormattedNumbersOnly; color: cText; font.pixelSize: 12
                                        property int rev: cfgRev; onRevChanged: text = cfgCanTimeout.toFixed(1)
                                        text: cfgCanTimeout.toFixed(1)
                                        background: Rectangle { color: cElev; border.color: parent.activeFocus ? cAccent : cBorderStr; border.width: parent.activeFocus ? 1.5 : 1; radius: 6 }
                                        Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "s"; color: cMuted; font.pixelSize: 10 }
                                        onEditingFinished: { cfgCanTimeout = clampFloat(text, 0.2, 5.0, cfgCanTimeout); text = cfgCanTimeout.toFixed(1); lispDirty = true; }
                                    }
                                    Rectangle {
                                        width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                        Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                        MouseArea { anchors.fill: parent; onClicked: showInfo(tr("CAN Watchdog", "CAN Watchdog"), tr("Sicherheits-Timeout für das X3-Display. Bleiben die Signale länger aus, werden Gas, Bremse und Tempomat sofort auf 0 gesetzt.", "Safety timeout for the X3 display. If frames stop arriving, throttle, brake, and cruise overrides immediately zero out.")) }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: cBorder; Layout.topMargin: 2; Layout.bottomMargin: 2 }

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Switch {
                                        text: tr("Externer ADC (Hardware)", "External ADC (Hardware)")
                                        checked: cfgExtAdc; Layout.fillWidth: true
                                        onToggled: {
                                            cfgExtAdc = checked;
                                            lispDirty = true;
                                            if (!checked) {
                                                showInfo(
                                                    tr("⚠ Warnung: CAN-Gas (Software-ADC)", "⚠ Warning: CAN Throttle (Software ADC)"),
                                                    tr("Du wechselst von Hardware-ADC auf CAN-Gas (Software-ADC).\n\nAuf Spintend Ubox (FW 7.00) greift bei einem LispBM-Absturz der reguläre VESC-Motor-Timeout nicht (vedderb/bldc#974).\n\nSendWay X3 enthält zwar einen unabhängigen 300-ms-Native-C-Watchdog (bremst mit 10 A bei Absturz), dieser ist aber noch nicht auf echter Hardware getestet.\n\nBitte immer zuerst mit angehobenem Rad testen (leicht Gas → LispBM stoppen → Bremsreaktion prüfen) oder Hardware-ADC aktiviert lassen.",
                                                       "You are switching from Hardware ADC to CAN Throttle (Software ADC).\n\nOn Spintend Ubox (FW 7.00), the stock VESC motor timeout does not trigger if LispBM crashes (vedderb/bldc#974).\n\nSendWay X3 embeds an independent 300 ms Native C Watchdog (commands 10 A braking on crash), but it is still pending live hardware verification.\n\nAlways test with lifted wheels first (light throttle → stop LispBM → verify braking) or keep Hardware ADC enabled.")
                                                );
                                            }
                                        }
                                    }
                                    Rectangle {
                                        width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                        Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                        MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Externer ADC", "External ADC"), tr("EIN (Standard): Nutzt die physischen VESC ADC1/ADC2-Eingänge (empfohlen, nicht von vedderb/bldc#974 betroffen) und ignoriert CAN Gas/Bremse.\n\nAUS (CAN-Gas): Gas & Bremse kommen per CAN direkt vom X3-Display (Software-ADC mit eingebettetem 300-ms-C-Watchdog).", "ON (default): Uses physical VESC ADC1/ADC2 inputs (recommended, unaffected by vedderb/bldc#974) and ignores CAN throttle/brake.\n\nOFF (CAN Throttle): Throttle & brake come from the X3 display over CAN (Software ADC with embedded 300 ms C watchdog).")) }
                                    }
                                }

                                Rectangle {
                                    visible: !cfgExtAdc
                                    Layout.fillWidth: true; radius: 5; clip: true
                                    color: "#22ef4444"; border.color: "#66ef4444"
                                    implicitHeight: hCanAdcWarn.implicitHeight + 10
                                    Rectangle { width: 3; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; color: cDanger }
                                    Text {
                                        id: hCanAdcWarn; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 9; anchors.rightMargin: 7
                                        wrapMode: Text.WordWrap; font.pixelSize: 11; color: cDangerText
                                        text: tr("⚠ CAN-Gas (Software-ADC) aktiv: Bei Spintend Ubox (FW 7.00, vedderb/bldc#974) greift der reguläre VESC-Timeout bei Lisp-Absturz nicht. Der integrierte 300-ms-C-Watchdog schützt davor — bitte zuerst mit angehobenem Rad testen!",
                                                 "⚠ CAN Throttle (Software ADC) active: On Spintend Ubox (FW 7.00, vedderb/bldc#974) the stock VESC timeout does not trigger on a Lisp crash. The embedded 300 ms C watchdog mitigates this — always test with lifted wheels first!")
                                    }
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }

                        // Card 2: Police Mode & S-Mode Unlock (UI label retained by user request)
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0; clip: true; color: cCard; border.color: cBorder; radius: 8
                            implicitHeight: cUnlockCol.implicitHeight + 24
                            ColumnLayout {
                                id: cUnlockCol; anchors.fill: parent; anchors.margins: 12; spacing: 8
                                Text { text: tr("Police Mode & S-Mode Unlock", "Police Mode & S-Mode Unlock"); color: cText; font.pixelSize: 14; font.bold: true }

                                Rectangle {
                                    Layout.fillWidth: true; radius: 5; clip: true
                                    color: "#1a22c55e"; border.color: "#4722c55e"
                                    implicitHeight: hPmBoot.implicitHeight + 10
                                    Rectangle { width: 3; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; color: cOk }
                                    Text {
                                        id: hPmBoot; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 9; anchors.rightMargin: 7
                                        wrapMode: Text.WordWrap; font.pixelSize: 11; color: "#e4e4e7"
                                        text: tr("Startet immer im Police Mode: Nach jedem Einschalten oder Display-Aus ist S-Mode gesperrt.",
                                                 "Always boots in Police Mode: S-Mode is locked on every power-up or display off.")
                                    }
                                }

                                // Unlock Method Switcher: Mode Sequence vs. Recorded Key Combo
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Button {
                                        Layout.fillWidth: true; implicitHeight: 30
                                        text: tr("Modus-Sequenz", "Mode Sequence")
                                        background: Rectangle {
                                            radius: 5
                                            color: !isCustomCombo ? cAccentSoft : cElev
                                            border.color: !isCustomCombo ? cAccent : cBorderStr
                                        }
                                        contentItem: Text { text: parent.text; color: !isCustomCombo ? cAccent : cMuted; font.pixelSize: 11; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                        onClicked: { if (recActive) stopComboRec(); cfgUnlockFlags = cfgUnlockFlags & ~16; lispDirty = true; cfgRev++; }
                                    }
                                    Button {
                                        Layout.fillWidth: true; implicitHeight: 30
                                        text: tr("Key-Combo (Aufnahme)", "Key Combo (Record)")
                                        background: Rectangle {
                                            radius: 5
                                            color: isCustomCombo ? cAccentSoft : cElev
                                            border.color: isCustomCombo ? cAccent : cBorderStr
                                        }
                                        contentItem: Text { text: parent.text; color: isCustomCombo ? cAccent : cMuted; font.pixelSize: 11; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                        onClicked: { cfgUnlockFlags = cfgUnlockFlags | 16; lispDirty = true; cfgRev++; }
                                    }
                                }

                                // --- METHOD A: Mode Sequence (W/E/D/S + Trigger) ---
                                ColumnLayout {
                                    visible: !isCustomCombo
                                    Layout.fillWidth: true; spacing: 8

                                    RowLayout {
                                        spacing: 6
                                        Text { text: tr("Sequenz:", "Sequence:"); color: cMuted; font.pixelSize: 12; Layout.preferredWidth: 64 }
                                        TextField {
                                            id: modeSeqField
                                            property bool hasPre: (cfgUnlockFlags & 2) !== 0
                                            Layout.fillWidth: true; Layout.minimumWidth: 156; implicitHeight: 30
                                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2
                                            leftPadding: hasPre ? 46 : 10; rightPadding: 46
                                            selectByMouse: true; color: validateModeSeq(text).ok ? cText : cDangerText; font.pixelSize: 12; font.family: "monospace"
                                            property int rev: cfgRev; onRevChanged: text = cfgModeSeq
                                            text: cfgModeSeq
                                            background: Rectangle {
                                                color: cElev
                                                border.color: !validateModeSeq(parent.text).ok ? cDanger : (parent.activeFocus ? cAccent : cBorderStr)
                                                border.width: (!validateModeSeq(parent.text).ok || parent.activeFocus) ? 1.5 : 1
                                                radius: 6
                                            }
                                            Text {
                                                visible: modeSeqField.hasPre
                                                anchors.left: parent.left; anchors.leftMargin: 7; anchors.verticalCenter: parent.verticalCenter
                                                text: (cfgUnlockFlags & 1) ? tr("Bremse+", "Brake+") : tr("Licht+", "Light+")
                                                color: (cfgUnlockFlags & 1) ? cDanger : cInfo
                                                font.pixelSize: 10; font.bold: true
                                            }
                                            Text {
                                                anchors.right: parent.right; anchors.rightMargin: 7; anchors.verticalCenter: parent.verticalCenter
                                                text: (cfgUnlockFlags & 1) ? tr("+Hupe", "+Horn") : tr("+Bremse", "+Brake")
                                                color: (cfgUnlockFlags & 1) ? cWarn : cDanger
                                                font.pixelSize: 10; font.bold: true
                                            }
                                            onTextEdited: { cfgModeSeq = text; lispDirty = true; }
                                            onEditingFinished: {
                                                var v = validateModeSeq(text);
                                                if (v.ok) { cfgModeSeq = v.text; text = v.text; }
                                                else cfgModeSeq = text;
                                                lispDirty = true;
                                            }
                                        }
                                        Rectangle {
                                            width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                            Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Unlock-Sequenz (X3 Modi)", "Unlock Sequence (X3 Modes)"), tr("Frei wählbare Modus-Folge (3–8 Schritte aus W=Walk, E=Eco, D=Drive, S=Sport) zum Entsperren des S-Modes.\n\nBeispiel: E-D-S-D-S", "Configurable mode sequence (3–8 steps using W=Walk, E=Eco, D=Drive, S=Sport) to unlock S-Mode.\n\nExample: E-D-S-D-S")) }
                                        }
                                    }
                                    Text {
                                        visible: !validateModeSeq(cfgModeSeq).ok
                                        text: validateModeSeq(cfgModeSeq).err
                                        color: cDangerText; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                    }

                                    RowLayout {
                                        spacing: 6
                                        Text { text: tr("Auslöser:", "Trigger:"); color: cMuted; font.pixelSize: 12; Layout.preferredWidth: 64 }
                                        ComboBox {
                                            Layout.fillWidth: true; implicitHeight: 30; font.pixelSize: 12
                                            model: [tr("Bremse (CAN)", "Brake (CAN)"), tr("Hupe (CAN)", "Horn (CAN)")]
                                            currentIndex: (cfgRev >= 0 && (cfgUnlockFlags & 1)) ? 1 : 0
                                            onActivated: {
                                                cfgUnlockFlags = (cfgUnlockFlags & 0x1C) | (currentIndex === 1 ? 1 : 0);
                                                lispDirty = true; cfgRev++;
                                            }
                                        }
                                        Rectangle {
                                            width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                            Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Auslöser", "Trigger"), tr("Bestätigung nach Eingabe der Modus-Sequenz:\n• Bremse (CAN): Bremshebel über 50 % ziehen.\n• Hupe (CAN): Hupentaste am Display drücken.", "Confirmation after entering the mode sequence:\n• Brake (CAN): Pull brake lever past 50%.\n• Horn (CAN): Press horn button on dashboard.")) }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Switch {
                                            text: (cfgUnlockFlags & 1) ? tr("Bremse muss gehalten sein", "Brake must be held") : tr("Licht muss AN sein", "Light must be ON")
                                            checked: (cfgUnlockFlags & 2) !== 0; Layout.fillWidth: true
                                            onToggled: { cfgUnlockFlags = checked ? (cfgUnlockFlags | 2) : (cfgUnlockFlags & ~2); lispDirty = true; }
                                        }
                                    }
                                }

                                // --- METHOD B: Custom Recorded Key Combo (Tap vs. Hold) ---
                                ColumnLayout {
                                    visible: isCustomCombo
                                    Layout.fillWidth: true; spacing: 8

                                    // Recorded Combo Chips Display
                                    Rectangle {
                                        Layout.fillWidth: true; radius: 6; color: cElev
                                        border.color: recActive ? cDanger : (!comboValid() ? cDanger : cBorderStr)
                                        border.width: (recActive || !comboValid()) ? 1.5 : 1
                                        implicitHeight: Math.max(38, comboFlow.implicitHeight + 14)
                                        Flow {
                                            id: comboFlow
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                            anchors.margins: 7; spacing: 5
                                            Repeater {
                                                model: cfgRev >= 0 ? cfgCombo : []
                                                delegate: Rectangle {
                                                    property int evVal: modelData
                                                    property bool isH: (evVal & 0x10) !== 0
                                                    property color evCol: comboEvColor(evVal)
                                                    height: 24; width: chipRow.implicitWidth + 12; radius: 5
                                                    color: isH ? "#30f2741f" : "#222228"
                                                    border.color: evCol; border.width: isH ? 1.5 : 1
                                                    Row {
                                                        id: chipRow; anchors.centerIn: parent; spacing: 4
                                                        Text { text: (index + 1) + "."; color: cMuted; font.pixelSize: 10; font.bold: true }
                                                        Text { text: comboEvLabel(evVal); color: evCol; font.pixelSize: 10; font.bold: true }
                                                        Text {
                                                            visible: !recActive
                                                            text: "×"; color: cMuted; font.pixelSize: 11; font.bold: true
                                                            MouseArea {
                                                                anchors.fill: parent; anchors.margins: -3
                                                                onClicked: {
                                                                    var arr = cfgCombo.slice();
                                                                    arr.splice(index, 1);
                                                                    cfgCombo = arr; lispDirty = true; cfgRev++;
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            Text {
                                                visible: !cfgCombo || cfgCombo.length === 0
                                                text: recActive
                                                      ? tr("Warte auf Tasten am Scooter (kurz oder halten)...", "Waiting for scooter inputs (tap or hold)...")
                                                      : tr("Keine Combo — auf Aufnehmen drücken oder unten hinzufügen.", "No combo — press Record or add steps below.")
                                                color: recActive ? cDangerText : cMuted; font.pixelSize: 11; font.italic: true
                                            }
                                        }
                                    }

                                    // Record / Stop / Clear Buttons
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Button {
                                            Layout.fillWidth: true; implicitHeight: 30
                                            text: recActive
                                                  ? (tr("■ Stopp", "■ Stop") + " (" + cfgCombo.length + "/8)")
                                                  : tr("● Aufnehmen", "● Record")
                                            background: Rectangle {
                                                radius: 5
                                                color: recActive ? "#dc2626" : (parent.down ? "#1d4ed8" : "#2563eb")
                                            }
                                            contentItem: Text { text: parent.text.toUpperCase(); color: "#ffffff"; font.pixelSize: 11; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                            onClicked: recActive ? stopComboRec() : startComboRec()
                                        }
                                        Button {
                                            implicitHeight: 30; leftPadding: 10; rightPadding: 10
                                            enabled: !recActive && cfgCombo.length > 0
                                            text: tr("Leeren", "Clear")
                                            background: Rectangle { radius: 5; color: cElev; border.color: cBorderStr; opacity: parent.enabled ? 1.0 : 0.4 }
                                            contentItem: Text { text: parent.text; color: cText; font.pixelSize: 11; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                            onClicked: { cfgCombo = []; lispDirty = true; cfgRev++; }
                                        }
                                        Rectangle {
                                            width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                            Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Key-Combo Aufnahme", "Key Combo Recording"), tr("Drücke „Aufnehmen“ und gib deine Wunsch-Kombi (2–8 Schritte) direkt am Scooter ein.\n\n• Kurz vs. Gehalten (Hold): Hupe, Bremse, Gas und Blinker L/R unterscheiden automatisch zwischen kurzem Druck und Gedrückthalten (≥ Hold-Schwelle).\n• Moduswechsel (W/E/D/S) & Licht werden als Einzelschritt erkannt.\n• Auch Kombis wie „Bremse halten + Hupe“ funktionieren direkt.", "Press Record and perform your custom combo (2–8 steps) directly on the scooter.\n\n• Tap vs. Hold: Horn, Brake, Gas, and Turn L/R automatically distinguish short tap vs. held input (≥ Hold Threshold).\n• Mode switches (W/E/D/S) & Light toggle record as single steps.\n• Combinations like 'Hold Brake + Horn' work naturally.")) }
                                        }
                                    }

                                    // Manual Step Adder (clearly labeled alternative to live recording)
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 4
                                        Text {
                                            text: tr("Manuell hinzufügen (Schritt + Kurz/Hold):", "Add step manually (Action + Tap/Hold):")
                                            color: cMuted; font.pixelSize: 11; font.bold: true
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 5
                                            ComboBox {
                                                Layout.fillWidth: true; implicitHeight: 28; font.pixelSize: 11
                                                enabled: !recActive && cfgCombo.length < 8
                                                model: [
                                                    "WALK", "ECO", "DRIVE", "SPORT",
                                                    tr("Hupe", "Horn"), tr("Bremse", "Brake"), tr("Gas", "Gas"),
                                                    tr("Blinker L", "Turn L"), tr("Blinker R", "Turn R"), tr("Licht", "Light")
                                                ]
                                                currentIndex: manualEvIdx
                                                onActivated: {
                                                    manualEvIdx = currentIndex;
                                                    if (!comboEvSupportsHold(currentIndex + 1)) manualEvHold = false;
                                                }
                                            }
                                            Button {
                                                implicitHeight: 28; leftPadding: 8; rightPadding: 8
                                                enabled: !recActive && comboEvSupportsHold(manualEvIdx + 1)
                                                text: manualEvHold ? "HOLD" : tr("KURZ", "TAP")
                                                background: Rectangle {
                                                    radius: 5
                                                    color: (manualEvHold && parent.enabled) ? "#30f2741f" : cElev
                                                    border.color: (manualEvHold && parent.enabled) ? cAccent : cBorderStr
                                                    opacity: parent.enabled ? 1.0 : 0.4
                                                }
                                                contentItem: Text { text: parent.text; color: (manualEvHold && parent.enabled) ? cAccent : cText; font.pixelSize: 10; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                                onClicked: manualEvHold = !manualEvHold
                                            }
                                            Button {
                                                implicitHeight: 28; implicitWidth: 30
                                                enabled: !recActive && cfgCombo.length < 8
                                                text: "+"
                                                background: Rectangle { radius: 5; color: cElev; border.color: cAccent; opacity: parent.enabled ? 1.0 : 0.4 }
                                                contentItem: Text { text: "+"; color: cAccent; font.pixelSize: 13; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                                onClicked: {
                                                    var code = manualEvIdx + 1;
                                                    var ev = code | ((manualEvHold && comboEvSupportsHold(code)) ? 0x10 : 0);
                                                    var arr = cfgCombo.slice();
                                                    arr.push(ev);
                                                    cfgCombo = arr; lispDirty = true; cfgRev++;
                                                }
                                            }
                                        }
                                    }

                                    // Hold Threshold (0.3 .. 1.5 s)
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Text { text: tr("Hold-Schwelle:", "Hold Threshold:"); color: cMuted; font.pixelSize: 12; Layout.fillWidth: true }
                                        TextField {
                                            Layout.preferredWidth: 82; implicitHeight: 30; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 18
                                            selectByMouse: true; inputMethodHints: Qt.ImhFormattedNumbersOnly
                                            color: cText; font.pixelSize: 12
                                            property int rev: cfgRev; onRevChanged: text = cfgHoldThresh.toFixed(1)
                                            text: cfgHoldThresh.toFixed(1)
                                            background: Rectangle { color: cElev; border.color: parent.activeFocus ? cAccent : cBorderStr; border.width: parent.activeFocus ? 1.5 : 1; radius: 6 }
                                            Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "s"; color: cMuted; font.pixelSize: 10 }
                                            onEditingFinished: { cfgHoldThresh = clampFloat(text, 0.3, 1.5, 0.5); text = cfgHoldThresh.toFixed(1); lispDirty = true; }
                                        }
                                        Rectangle {
                                            width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                            Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Hold-Schwelle", "Hold Threshold"), tr("Ab dieser Haltedauer (0.3–1.5 s) wird ein Tastendruck (Hupe, Bremse, Gas, Blinker) als HOLD statt KURZ erkannt.", "Duration (0.3–1.5 s) above which an input (horn, brake, throttle, indicator) is recognized as HOLD instead of TAP.")) }
                                        }
                                    }
                                    Text {
                                        visible: !comboValid()
                                        text: comboError()
                                        color: cDangerText; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                    }
                                }

                                // --- SHARED: Speed Condition (Standstill / Rolling Window / Any) ---
                                Rectangle { Layout.fillWidth: true; height: 1; color: cBorder }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Text { text: tr("Speed-Sperre:", "Speed Gate:"); color: cMuted; font.pixelSize: 12; Layout.preferredWidth: 80 }
                                    ComboBox {
                                        Layout.fillWidth: true; implicitHeight: 30; font.pixelSize: 12
                                        model: [
                                            tr("Stillstand (< 1 km/h)", "Standstill (< 1 km/h)"),
                                            tr("Roll-Fenster", "Rolling Window"),
                                            tr("Immer erlaubt", "Always allowed")
                                        ]
                                        currentIndex: cfgRev >= 0 ? (speedGateMode === 3 ? 1 : (speedGateMode === 0 ? 2 : 0)) : 0
                                        onActivated: {
                                            var sg = currentIndex === 1 ? 3 : (currentIndex === 2 ? 0 : 2);
                                            cfgUnlockFlags = (cfgUnlockFlags & ~0x0C) | (sg << 2);
                                            lispDirty = true; cfgRev++;
                                        }
                                    }
                                    Rectangle {
                                        width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                        Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                        MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Geschwindigkeits-Sperre", "Speed Gate"), tr("Steuert, bei welcher Geschwindigkeit der S-Mode-Unlock akzeptiert wird:\n• Nur Stillstand: < 1 km/h (Standard).\n• Roll-Fenster: Nur wenn das Rad sich im gewählten Bereich bewegt (z.B. 1–8 km/h beim Anschieben) — im Stand und bei voller Fahrt gesperrt.\n• Immer erlaubt: Keine Geschwindigkeitsprüfung.", "Controls at which speed S-Mode unlock is accepted:\n• Standstill only: < 1 km/h (default).\n• Rolling Window: Only while the wheel is moving within min–max km/h (e.g. 1–8 km/h when pushing) — locked at standstill and full speed.\n• Always allowed: No speed check.")) }
                                    }
                                }
                                RowLayout {
                                    visible: speedGateMode === 3
                                    Layout.fillWidth: true; spacing: 6
                                    Text { text: tr("Bereich:", "Range:"); color: cMuted; font.pixelSize: 12; Layout.preferredWidth: 80 }
                                    TextField {
                                        Layout.preferredWidth: 58; implicitHeight: 30; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 6
                                        selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly
                                        color: speedGateValid() ? cText : cDangerText; font.pixelSize: 12
                                        property int rev: cfgRev; onRevChanged: text = String(cfgUnlockMinKmh)
                                        text: String(cfgUnlockMinKmh)
                                        background: Rectangle { color: cElev; border.color: !speedGateValid() ? cDanger : (parent.activeFocus ? cAccent : cBorderStr); border.width: (!speedGateValid() || parent.activeFocus) ? 1.5 : 1; radius: 6 }
                                        onEditingFinished: { cfgUnlockMinKmh = clampInt(text, 0, 50, 1); text = String(cfgUnlockMinKmh); lispDirty = true; cfgRev++; }
                                    }
                                    Text { text: "–"; color: cMuted; font.pixelSize: 12; font.bold: true }
                                    TextField {
                                        Layout.preferredWidth: 58; implicitHeight: 30; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 6
                                        selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly
                                        color: speedGateValid() ? cText : cDangerText; font.pixelSize: 12
                                        property int rev: cfgRev; onRevChanged: text = String(cfgUnlockMaxKmh)
                                        text: String(cfgUnlockMaxKmh)
                                        background: Rectangle { color: cElev; border.color: !speedGateValid() ? cDanger : (parent.activeFocus ? cAccent : cBorderStr); border.width: (!speedGateValid() || parent.activeFocus) ? 1.5 : 1; radius: 6 }
                                        onEditingFinished: { cfgUnlockMaxKmh = clampInt(text, 1, 80, 8); text = String(cfgUnlockMaxKmh); lispDirty = true; cfgRev++; }
                                    }
                                    Text { text: "km/h"; color: cMuted; font.pixelSize: 11; Layout.fillWidth: true }
                                }
                                Text {
                                    visible: !speedGateValid()
                                    text: tr("Maximalgeschwindigkeit muss ≥ Minimalgeschwindigkeit sein!", "Max speed must be ≥ Min speed!")
                                    color: cDangerText; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                }

                                RowLayout {
                                    Text { text: tr("Exit-Haltezeit:", "Exit Hold Time:"); color: cMuted; font.pixelSize: 12; Layout.fillWidth: true }
                                    TextField {
                                        Layout.preferredWidth: 82; implicitHeight: 30; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 18
                                        selectByMouse: true; inputMethodHints: Qt.ImhFormattedNumbersOnly
                                        color: cfgHoldExit < 0.10 ? cDangerText : cText; font.pixelSize: 12
                                        property int rev: cfgRev; onRevChanged: text = cfgHoldExit.toFixed(2)
                                        text: cfgHoldExit.toFixed(2)
                                        background: Rectangle {
                                            color: cElev
                                            border.color: cfgHoldExit < 0.10 ? cDanger : (parent.activeFocus ? cAccent : cBorderStr)
                                            border.width: (cfgHoldExit < 0.10 || parent.activeFocus) ? 1.5 : 1
                                            radius: 6
                                        }
                                        Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "s"; color: cMuted; font.pixelSize: 10 }
                                        onEditingFinished: { cfgHoldExit = clampFloat(text, 0.0, 5.0, cfgHoldExit); text = cfgHoldExit.toFixed(2); lispDirty = true; }
                                    }
                                    Rectangle {
                                        width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                        Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                        MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Exit-Haltezeit", "Exit Hold Time"), tr("Dauer (Sekunden), die Gas + Bremse gleichzeitig > 50 % gehalten werden müssen, um S-Mode sofort zu verlassen.", "Duration (seconds) holding throttle + brake past 50% together to exit S-Mode immediately.")) }
                                    }
                                }
                                Text {
                                    visible: cfgHoldExit < 0.10
                                    text: tr("Exit-Haltezeit muss mindestens 0.10 s betragen.", "Exit Hold Time must be at least 0.10 s.")
                                    color: cDangerText; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }
                    }

                    // Card 3: Riding Profiles (Police Mode & S-Mode for Walk / Eco / Drive / Sport)
                    Rectangle {
                        enabled: lispLoaded; opacity: lispLoaded ? 1.0 : 0.45
                        Layout.fillWidth: true; color: cCard; border.color: cBorder; radius: 8; clip: true
                        implicitHeight: profCol.implicitHeight + 24
                        ColumnLayout {
                            id: profCol; anchors.fill: parent; anchors.margins: 12; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: tr("Fahrprofile", "Riding Profiles"); color: cText; font.pixelSize: 14; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true; Layout.minimumWidth: 0 }
                                Rectangle { radius: 4; color: "#1a22c55e"; border.color: "#5522c55e"; width: pmBdg.implicitWidth + 14; height: 20; Text { id: pmBdg; anchors.centerIn: parent; text: "POLICE MODE"; color: cOkText; font.pixelSize: 10; font.bold: true } }
                                Rectangle { radius: 4; color: "#1aef4444"; border.color: "#55ef4444"; width: smBdg.implicitWidth + 14; height: 20; Text { id: smBdg; anchors.centerIn: parent; text: "S-MODE"; color: cDangerText; font.pixelSize: 10; font.bold: true } }
                                Rectangle {
                                    width: 20; height: 20; radius: 10; color: cElev; border.color: cBorderStr
                                    Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Fahrprofile & Motor-Split", "Riding Profiles & Split"), tr("• POLICE MODE (grün): Straßenbetrieb für Walk, Eco, Drive & Sport/Race (immer beim Start aktiv).\n• S-MODE (rot): Entsperrte Profile nach Unlock-Sequenz (sperrt automatisch bei Neustart oder Gas+Bremse Exit).\n• Split (R/F % · Σ A): Zeigt die Phasenstrom-Verteilung zwischen Heck- (Master) und Front-Motor (Slave) sowie den Gesamtstrom.", "• POLICE MODE (green): Street profiles for Walk, Eco, Drive & Sport/Race (always active at boot).\n• S-MODE (red): Unlocked profiles after entering the unlock sequence (re-locks on reboot or throttle+brake exit).\n• Split (R/F % · Σ A): Shows motor current distribution between Rear (Master) and Front (Slave) plus total current.")) }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 8
                                // Header Row
                                RowLayout {
                                    Layout.fillWidth: true; Layout.leftMargin: isWide ? 12 : 8; Layout.rightMargin: isWide ? 10 : 6; spacing: isWide ? 10 : 5
                                    Text { Layout.preferredWidth: isWide ? 136 : 86; text: tr("Modus", "Mode"); color: cMuted; font.pixelSize: 11; font.bold: true }
                                    Text { Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: isWide ? 92 : 60; text: tr("Max Speed", "Max Speed"); color: cMuted; font.pixelSize: 11; font.bold: true; horizontalAlignment: Text.AlignRight }
                                    Text { Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: isWide ? 80 : 54; text: tr("Heck", "Rear"); color: cMuted; font.pixelSize: 11; font.bold: true; horizontalAlignment: Text.AlignRight }
                                    Text { Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: isWide ? 80 : 54; text: "Front"; color: cMuted; font.pixelSize: 11; font.bold: true; horizontalAlignment: Text.AlignRight }
                                }

                                // 2 Groups: 0 = Standard (green), 1 = S-Mode (red)
                                Repeater {
                                    model: 2
                                    delegate: Rectangle {
                                        property bool isSm: index === 1
                                        Layout.fillWidth: true; radius: 6; clip: true
                                        color: isSm ? "#11ef4444" : "#1122c55e"
                                        border.color: isSm ? "#3def4444" : "#3d22c55e"
                                        implicitHeight: grpCol.implicitHeight + 16
                                        Rectangle { width: 3; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; color: isSm ? cDanger : cOk }
                                        ColumnLayout {
                                            id: grpCol
                                            anchors.fill: parent; anchors.leftMargin: isWide ? 12 : 8; anchors.rightMargin: isWide ? 10 : 6; anchors.topMargin: 8; anchors.bottomMargin: 8
                                            spacing: 6
                                            Repeater {
                                                model: ["Walk", "Eco", "Drive", "Sport"]
                                                delegate: RowLayout {
                                                    Layout.fillWidth: true; spacing: isWide ? 10 : 5
                                                    property int pIdx: (isSm ? 4 : 0) + index
                                                    property int rVal: cfgRev >= 0 ? cfgProfRear[pIdx] : 0
                                                    property int fVal: cfgRev >= 0 ? (cfgDualEnable ? cfgProfFront[pIdx] : 0) : 0
                                                    property int totA: rVal + fVal
                                                    property int rPct: totA > 0 ? Math.round((rVal * 100.0) / totA) : 0
                                                    property int fPct: totA > 0 ? (100 - rPct) : 0

                                                    ColumnLayout {
                                                        Layout.preferredWidth: isWide ? 136 : 86; spacing: 1
                                                        Text {
                                                            text: (isSm ? "S-" : "") + (index === 3 && detectedModel() === "GT3" ? "Race" : modelData)
                                                            color: isSm ? cDangerText : cOkText
                                                            font.pixelSize: isWide ? 13 : 12; font.bold: true
                                                        }
                                                        Text {
                                                            text: !cfgDualEnable
                                                                ? ("100% R · Σ " + rVal + " A")
                                                                : (totA > 0 ? (rPct + "% R / " + fPct + "% F · Σ " + totA + " A") : "Σ 0 A")
                                                            color: cMuted; font.pixelSize: isWide ? 10 : 9; elide: Text.ElideRight; Layout.fillWidth: true
                                                        }
                                                    }

                                                    // Max km/h
                                                    TextField {
                                                        Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: isWide ? 92 : 60; implicitHeight: 30
                                                        horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                                                        topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: isWide ? 34 : 26
                                                        selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly; color: cText; font.pixelSize: 12
                                                        property int rev: cfgRev; onRevChanged: text = String(cfgProfKmh[pIdx])
                                                        text: String(cfgProfKmh[pIdx])
                                                        background: Rectangle { color: cElev; border.color: parent.activeFocus ? cAccent : cBorderStr; border.width: parent.activeFocus ? 1.5 : 1; radius: 6 }
                                                        Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "km/h"; color: cMuted; font.pixelSize: 9 }
                                                        onEditingFinished: {
                                                            var arr = cfgProfKmh.slice();
                                                            arr[pIdx] = clampInt(text, 1, 255, arr[pIdx]);
                                                            cfgProfKmh = arr; text = String(arr[pIdx]); lispDirty = true;
                                                        }
                                                    }

                                                    // Rear A
                                                    TextField {
                                                        Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: isWide ? 80 : 54; implicitHeight: 30
                                                        horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                                                        topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 20
                                                        selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly; color: cText; font.pixelSize: 12
                                                        property int rev: cfgRev; onRevChanged: text = String(cfgProfRear[pIdx])
                                                        text: String(cfgProfRear[pIdx])
                                                        background: Rectangle { color: cElev; border.color: parent.activeFocus ? cAccent : cBorderStr; border.width: parent.activeFocus ? 1.5 : 1; radius: 6 }
                                                        Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "A"; color: cMuted; font.pixelSize: 10 }
                                                        onEditingFinished: {
                                                            var arr = cfgProfRear.slice();
                                                            arr[pIdx] = clampInt(text, 0, 255, arr[pIdx]);
                                                            cfgProfRear = arr; text = String(arr[pIdx]); lispDirty = true; cfgRev++;
                                                        }
                                                    }

                                                    // Front A
                                                    TextField {
                                                        Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: isWide ? 80 : 54; implicitHeight: 30
                                                        horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                                                        topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 20
                                                        selectByMouse: true; inputMethodHints: Qt.ImhDigitsOnly; enabled: cfgDualEnable
                                                        color: cfgDualEnable ? cText : cMuted; font.pixelSize: 12
                                                        property int rev: cfgRev; onRevChanged: text = String(cfgProfFront[pIdx])
                                                        text: String(cfgProfFront[pIdx])
                                                        background: Rectangle { color: cElev; border.color: parent.activeFocus ? cAccent : cBorderStr; border.width: parent.activeFocus ? 1.5 : 1; radius: 6 }
                                                        Text { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; text: "A"; color: cMuted; font.pixelSize: 10 }
                                                        onEditingFinished: {
                                                            var arr = cfgProfFront.slice();
                                                            arr[pIdx] = clampInt(text, 0, 255, arr[pIdx]);
                                                            cfgProfFront = arr; savedProfFront = arr.slice(); text = String(arr[pIdx]); lispDirty = true; cfgRev++;
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Card 4: Display & BMS Optionen
                    Rectangle {
                        enabled: lispLoaded; opacity: lispLoaded ? 1.0 : 0.45
                        Layout.fillWidth: true; Layout.minimumWidth: 0; clip: true; color: cCard; border.color: cBorder; radius: 8
                        implicitHeight: cX3Col.implicitHeight + 24
                        ColumnLayout {
                            id: cX3Col; anchors.fill: parent; anchors.margins: 12; spacing: 8
                            Text { text: tr("Display & BMS", "Display & BMS"); color: cText; font.pixelSize: 14; font.bold: true }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Switch {
                                    text: tr("Overspeed-Warnung umgehen", "Bypass Overspeed Warning")
                                    checked: cfgBypassWarn; Layout.fillWidth: true
                                    onToggled: { cfgBypassWarn = checked; lispDirty = true; }
                                }
                                Rectangle {
                                    width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                    Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Overspeed-Warnung umgehen", "Bypass Overspeed Warning"), tr("Sendet bei Überschreiten des nativen Display-Limits periodisch einen kurzen 1 km/h Frame, damit das X3-Display nicht piept/warnt. Rein kosmetisch.", "Periodically inserts a brief 1 km/h frame when exceeding the dashboard's native limit so its built-in overspeed alarm never triggers. Purely cosmetic.")) }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Switch {
                                    text: tr("Akku-Anzeige ≥ 11 % halten", "Freeze Battery ≥ 11%")
                                    checked: cfgFreezeBatt; Layout.fillWidth: true
                                    onToggled: { cfgFreezeBatt = checked; lispDirty = true; }
                                }
                                Rectangle {
                                    width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                    Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Akku-Anzeige ≥ 11 %", "Freeze Battery ≥ 11%"), tr("Begrenzt den an das Display gemeldeten Akkustand nach unten auf 11 %, um die Display-eigene Low-Battery-Drosselung zu umgehen.", "Floors the battery percentage reported to the dashboard at 11% to avoid the dashboard's own low-battery throttling.")) }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Switch {
                                    text: tr("Profilwechsel sperren", "Disable Profile Switching")
                                    checked: cfgDisableProfSw; Layout.fillWidth: true
                                    onToggled: { cfgDisableProfSw = checked; lispDirty = true; }
                                }
                                Rectangle {
                                    width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                    Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Profilwechsel sperren", "Disable Profile Switching"), tr("Verhindert, dass Moduswechsel am X3-Display die VESC Speed-/Strom-Limits verändern.", "Prevents dashboard ride-mode changes from updating VESC speed and current limits.")) }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { text: tr("Tempomat:", "Cruise:"); color: cMuted; font.pixelSize: 12; Layout.preferredWidth: 74 }
                                ComboBox {
                                    Layout.fillWidth: true; implicitHeight: 30; font.pixelSize: 12
                                    model: [
                                        tr("Aus (Ignorieren)", "Off (Ignore)"),
                                        tr("Über Display / App", "Via Display / App"),
                                        tr("Auto (5s Gas halten)", "Auto (5s steady gas)")
                                    ]
                                    currentIndex: cfgRev >= 0 ? cfgCruiseMode : 0
                                    onActivated: {
                                        var wasOff = (cfgCruiseMode === 0);
                                        cfgCruiseMode = currentIndex;
                                        lispDirty = true;
                                        if (wasOff && currentIndex > 0) {
                                            showInfo(
                                                tr("⚠ Warnung: Tempomat aktivieren", "⚠ Warning: Enabling Cruise Control"),
                                                tr("Der Tempomat (über Display/App oder Auto) ist experimentell und noch nicht vollständig auf echter Hardware getestet.\n\n• Erfordert aktiven „CC Button“ unter App Settings → ADC.\n• Nur aktivieren, wenn die sofortige Brems-Abschaltung zuverlässig geprüft wurde.\n• Bitte immer zuerst mit angehobenem Rad testen!",
                                                   "Cruise Control (Via Display/App or Auto) is experimental and pending full live hardware verification.\n\n• Requires 'CC Button' enabled under App Settings → ADC.\n• Only enable after verifying immediate brake cutoff works reliably.\n• Always test with lifted wheels first!")
                                            );
                                        }
                                    }
                                }
                                Rectangle {
                                    width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                    Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: showInfo(tr("Tempomat (Cruise Control)", "Cruise Control"), tr("• Aus (Standard): Ignoriert Tempomat komplett — egal was das Display/App sendet.\n• Über Display / App: Akzeptiert Tempomat-Signale vom X3-Display (falls in der Ninebot-App aktiv).\n• Auto (5s Gas halten): Unabhängiger VESC-Tempomat — auch wenn die Ninebot-App keinen Tempomat anbietet! Bei ≥ 5 km/h Gas 5 Sekunden konstant halten aktiviert Tempomat + Icon; Bremse oder erneutes Gas antippen beendet ihn sofort.\n\nHinweis: Im VESC Tool unter App Settings → ADC muss „CC Button“ aktiv sein.", "• Off (default): Completely ignores cruise control regardless of display/app signals.\n• Via Display / App: Accepts cruise requests from the X3 display (if enabled in the Ninebot app).\n• Auto (5s steady gas): Standalone VESC cruise control — works even if the Ninebot app hides cruise! Holding throttle steady for 5s above 5 km/h engages cruise + icon; brake or tapping throttle again disengages immediately.\n\nNote: Requires 'CC Button' enabled in VESC Tool → App Settings → ADC.")) }
                                }
                            }

                            Rectangle {
                                visible: cfgCruiseMode > 0
                                Layout.fillWidth: true; radius: 5; clip: true
                                color: "#22ef4444"; border.color: "#66ef4444"
                                implicitHeight: hCruiseWarn.implicitHeight + 10
                                Rectangle { width: 3; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; color: cDanger }
                                Text {
                                    id: hCruiseWarn; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 9; anchors.rightMargin: 7
                                    wrapMode: Text.WordWrap; font.pixelSize: 11; color: cDangerText
                                    text: tr("⚠ Tempomat aktiv (experimentell): Vor der Fahrt mit angehobenem Rad testen und sofortige Brems-Abschaltung prüfen!",
                                             "⚠ Cruise Control enabled (experimental): Test with lifted wheels first and verify immediate brake cutoff before riding!")
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: cBorder; Layout.topMargin: 2; Layout.bottomMargin: 2 }

                            RowLayout {
                                spacing: 6
                                Text { text: "BMS:"; color: cMuted; font.pixelSize: 12; Layout.preferredWidth: 74 }
                                ComboBox {
                                    Layout.fillWidth: true; implicitHeight: 30; font.pixelSize: 12
                                    model: [tr("VESC BMS Emulation", "VESC BMS Emulation"), tr("Original Ninebot BMS", "Original Ninebot BMS")]
                                    currentIndex: cfgRev >= 0 ? cfgBmsMode : 0
                                    onActivated: { cfgBmsMode = currentIndex; lispDirty = true; }
                                }
                                Rectangle {
                                    width: 17; height: 17; radius: 9; color: cElev; border.color: cBorderStr
                                    Text { anchors.centerIn: parent; text: "?"; color: cAccent; font.pixelSize: 10; font.bold: true }
                                    MouseArea { anchors.fill: parent; onClicked: showInfo(tr("BMS-Modus", "BMS Mode"), tr("• VESC BMS Emulation (Standard): VESC emuliert das Ninebot-BMS für Custom-Akkus.\n• Original Ninebot BMS: VESC schweigt auf den BMS-IDs, damit der originale Ninebot-Akku direkt mit dem Display kommuniziert, und liest Spannung, Strom, SoC & Uhr live mit.", "• VESC BMS Emulation (default): VESC emulates the Ninebot BMS for custom packs.\n• Original Ninebot BMS: VESC stays quiet on BMS IDs so the original Ninebot battery talks directly to the display, while listening to live voltage, current, SoC & clock.")) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Native Info Modal Overlay
    Rectangle {
        visible: infoOpen; anchors.fill: parent; z: 50; color: "#aa000000"
        MouseArea { anchors.fill: parent; onClicked: infoOpen = false }
        Rectangle {
            anchors.centerIn: parent; width: Math.min(360, parent.width - 36)
            height: infoModalCol.implicitHeight + 24; radius: 8; color: cCard; border.color: cAccent; border.width: 1.5
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: infoModalCol; anchors.fill: parent; anchors.margins: 14; spacing: 10
                Text { text: infoTitle; color: cAccent; font.pixelSize: 14; font.bold: true; Layout.fillWidth: true }
                Text { text: infoBody; color: cText; font.pixelSize: 12; lineHeight: 1.35; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    Button { text: "OK"; highlighted: true; onClicked: infoOpen = false }
                }
            }
        }
    }

    // Toast Overlay
    Rectangle {
        visible: toastMsg !== ""
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottomMargin: 16
        height: 34; radius: 6; width: Math.min(parent.width - 32, toastLbl.implicitWidth + 28)
        color: cElev; border.color: toastColor; border.width: 1.5
        Text { id: toastLbl; anchors.centerIn: parent; text: toastMsg; color: cText; font.pixelSize: 12; font.bold: true; elide: Text.ElideRight; width: parent.width - 16; horizontalAlignment: Text.AlignHCenter }
    }
}
