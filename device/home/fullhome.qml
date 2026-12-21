import QtQuick 2.6
import QtGraphicalEffects 1.0

FocusScope {
    id: rootWindow
    width: 1920
    height: 1080
    visible: true
    focus: true

    // ---- contract expected by /usr/bin/com.webos.app.fullhome ----
    property var systemProperties
    property var stringSheet
    property string appId: "com.webos.app.fullhome"
    property var launchParams
    property bool active: false
    property bool cursorVisible: false
    property var videoSize
    property bool isAppRunning: false
    property var windowId
    property bool isHD: false
    property var utils
    property var homeLaunchParam

    signal printLog(var value)
    signal printLS(var value)
    signal showWindow()
    signal hideWindow()
    signal invokeExit()
    signal setDebugLevel(string debugLevel)
    signal appClosing()
    signal enableLog()
    signal activateWindow(variant activateParam)
    signal setWindowProperty(variant propertyName, variant value)
    signal registerWindowId()
    signal changeWindowPosition(variant x, variant y, variant width, variant height)
    signal setVideoMute(bool mute)
    signal createCache()
    signal clearCache()
    signal changeCacheDirectory(variant url)
    signal saveCache(variant result, variant folderName, variant fileName)
    signal sendKeyEvent(int key)
    signal fivewayKeyEvent(var keyCode)

    // ---- key codes seen from the remote ----
    property int keyEsc: 0x01000000
    property int keyBackspace: 0x01000003
    property int keyReturn: 0x01000004
    property int keyEnter: 0x01000005
    property int keyLeft: 0x01000012
    property int keyUp: 0x01000013
    property int keyRight: 0x01000014
    property int keyDown: 0x01000015
    property int keyBack: 0x0100001B
    property int keyLgBack: 0x01200003
    property int keySpace: 0x20

    // ---- geometry (1920x1080) ----
    property int tileW: 392
    property int tileH: 222
    property int gapX: 26
    property int gapY: 26
    property int rowStep: tileH + gapY          // 248
    property int bandPad: 22
    property int columns: 4
    property int bandW: columns * tileW + (columns - 1) * gapX + 2 * bandPad
    property int bandH: tileH + 2 * bandPad
    property int bandX: (1920 - bandW) / 2
    property int bandY: 690

    // ---- state ----
    property var appsData: []
    property var tiles: []            // whole home in display order: first 4 = dock row, rest = grid
    property var inputsData: []
    property bool loaded: false
    property string area: "home"          // home | pills | panel
    property int rowIndex: 0              // 0 = dock row, 1.. = grid rows
    property int colIndex: 0
    property int pillIndex: 0
    property string panel: ""             // "" | inputs | network
    property int panelIndex: 0
    property bool editMode: false
    property bool picked: false
    property var dockBackup: []
    property bool ambient: false
    property double lastKeyAt: 0
    property string netType: ""
    property string netSsid: ""
    property string netIp: ""
    property string greetingText: "GOOD EVENING"
    property string clockText: "00:00"
    property string dateText: ""
    property string glowColor: "#4a1414"
    property real glowR: 0.48
    property real glowG: 0.12
    property real glowB: 0.12
    property color currentTileColor: "#232028"

    property int rowsCount: tiles.length <= 4 ? 1 : 1 + Math.ceil((tiles.length - 4) / columns)

    function appLaunched(a, b, c) { active = true; visible = true; }
    function focusIn(x) { forceActiveFocus(); }
    function focusOut(x) {}
    function remoteCursorOn(x) { cursorVisible = true; }
    function remoteCursorOff(x) { cursorVisible = false; }
    function windowIsVisible(x) { visible = true; }
    function windowIsInvisible(x) { visible = false; }

    // ---- helpers ----
    function iconUrl(id) { return "http://127.0.0.1:8765/icon?id=" + encodeURIComponent(id); }

    function hexRgb(h) {
        if (!h || typeof h !== "string" || h.length !== 7 || h.charAt(0) !== "#") return null;
        var r = parseInt(h.substr(1, 2), 16);
        var g = parseInt(h.substr(3, 2), 16);
        var b = parseInt(h.substr(5, 2), 16);
        if (isNaN(r) || isNaN(g) || isNaN(b)) return null;
        return [r, g, b];
    }
    function tileColorOf(app) {
        if (!app) return "#232028";
        var c = hexRgb(app.accent);
        if (!c) return "#232028";
        return app.accent;
    }
    function glowColorOf(app) {
        var c = hexRgb(app ? app.accent : null);
        if (!c) return "#4a1414";
        var mx = Math.max(c[0], c[1], c[2]), mn = Math.min(c[0], c[1], c[2]);
        var sat = mx === 0 ? 0 : (mx - mn) / mx;
        if (sat < 0.35 || mx > 235) return "#4a1414";
        return app.accent;
    }

    function rowCount(r) {
        if (r === 0) return Math.min(columns, tiles.length);
        var start = columns + (r - 1) * columns;
        var n = tiles.length - start;
        return n < 0 ? 0 : Math.min(columns, n);
    }
    function itemAt(r, c) {
        if (r === 0) return tiles[c] || null;
        return tiles[columns + (r - 1) * columns + c] || null;
    }
    function tileIndex(r, c) { return r === 0 ? c : columns + (r - 1) * columns + c; }
    function tileCol(i) { return i < columns ? i : (i - columns) % columns; }
    function currentItem() { return itemAt(rowIndex, colIndex); }

    function panelCount() {
        if (panel === "inputs") return inputsData.length + 1; // + Live TV
        return 2;
    }
    function inputAt(i) {
        return (panel === "inputs" && i < inputsData.length) ? inputsData[i] : null;
    }

    // ---- data ----
    function loadApps() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "http://127.0.0.1:8765/apps");
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== 4 || xhr.status !== 200) return;
            try {
                var d = JSON.parse(xhr.responseText);
                var all = d.apps || [];
                var dockIds = d.dock || [];
                var byId = {};
                for (var i = 0; i < all.length; i++) byId[all[i].id] = all[i];
                var dock = [];
                for (var j = 0; j < dockIds.length; j++) {
                    var a = byId[dockIds[j]];
                    if (a) dock.push(a);
                }
                if (dock.length === 0) {
                    for (var q = 0; q < all.length && dock.length < columns; q++) {
                        var qid = all[q].id;
                        if (/^com\.webos\.app\.hdmi/.test(qid) || qid === "com.webos.app.livetv") continue;
                        dock.push(all[q]);
                    }
                }
                var dockSet = {};
                for (var k = 0; k < dock.length; k++) dockSet[dock[k].id] = 1;
                var list = dock.slice(0, columns);
                for (var m = 0; m < all.length; m++) {
                    var id = all[m].id;
                    if (dockSet[id]) continue;
                    if (/^com\.webos\.app\.hdmi/.test(id) || id === "com.webos.app.livetv") continue;
                    list.push(all[m]);
                }
                appsData = all; tiles = list;
                if (rowIndex >= rowsCount) rowIndex = Math.max(0, rowsCount - 1);
                if (colIndex >= rowCount(rowIndex)) colIndex = Math.max(0, rowCount(rowIndex) - 1);
                loaded = true;
            } catch (e) {}
        };
        xhr.send();
    }

    function loadInputs() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "http://127.0.0.1:8765/inputs");
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== 4 || xhr.status !== 200) return;
            try { inputsData = JSON.parse(xhr.responseText) || []; } catch (e) {}
        };
        xhr.send();
    }

    function loadNav() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "http://127.0.0.1:8765/nav");
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== 4 || xhr.status !== 200) return;
            try {
                var d = JSON.parse(xhr.responseText);
                netType = d.type; netSsid = d.ssid; netIp = d.ip;
            } catch (e) {}
        };
        xhr.send();
    }

    function saveLayout() {
        var dockIds = [], order = [];
        for (var i = 0; i < tiles.length; i++) {
            order.push(tiles[i].id);
            if (i < columns) dockIds.push(tiles[i].id);
        }
        var xhr = new XMLHttpRequest();
        xhr.open("POST", "http://127.0.0.1:8765/config");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(JSON.stringify({ dock: dockIds, order: order }));
    }

    function launch(target) {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "http://127.0.0.1:8765/launch?id=" + encodeURIComponent(target));
        xhr.send();
    }

    function reportKey(code) {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "http://127.0.0.1:8765/key?c=" + code);
        xhr.send();
    }

    function enterEdit() {
        dockBackup = tiles.slice(0);
        editMode = true;
        picked = false;
        area = "home";
        if (rowIndex >= rowsCount) rowIndex = Math.max(0, rowsCount - 1);
        if (colIndex >= rowCount(rowIndex)) colIndex = Math.max(0, rowCount(rowIndex) - 1);
    }

    function leaveEdit(save) {
        if (!save && dockBackup.length) { tiles = dockBackup.slice(0); }
        editMode = false;
        picked = false;
        dockBackup = [];
        if (rowIndex >= rowsCount) rowIndex = Math.max(0, rowsCount - 1);
        if (colIndex >= rowCount(rowIndex)) colIndex = Math.max(0, rowCount(rowIndex) - 1);
        if (save) { saveLayout(); }
    }

    // swap two tiles in the home order (dock <-> grid as well)
    function swapTiles(a, b) {
        if (a === b || a < 0 || b < 0 || a >= tiles.length || b >= tiles.length) return;
        var arr = tiles.slice(0);
        var t = arr[a]; arr[a] = arr[b]; arr[b] = t;
        tiles = arr;
    }

    function closePanel() { panel = ""; area = "home"; }

    function isBackKey(k) { return k === keyEsc || k === keyBack || k === keyLgBack || k === keyBackspace; }
    function isOkKey(k) { return k === keyReturn || k === keyEnter || k === keySpace; }

    function tickClock() {
        var d = new Date();
        var h = d.getHours();
        greetingText = h < 5 ? "GOOD NIGHT" : h < 12 ? "GOOD MORNING" : h < 17 ? "GOOD AFTERNOON" : h < 23 ? "GOOD EVENING" : "GOOD NIGHT";
        var hh = d.getHours(), mm = d.getMinutes();
        clockText = (hh < 10 ? "0" : "") + hh + ":" + (mm < 10 ? "0" : "") + mm;
        dateText = Qt.formatDate(d, "dddd, d MMMM").toUpperCase();
    }

    // D-pad, OK and Back arrive from the native side as Qt key codes
    function keyPressEvent(keyCode) {
        lastKeyAt = Date.now();
        if (ambient) { ambient = false; return; }

        if (panel !== "") {
            var n = panelCount();
            if (keyCode === keyUp) { if (panelIndex > 0) panelIndex--; }
            else if (keyCode === keyDown) { if (panelIndex < n - 1) panelIndex++; }
            else if (isOkKey(keyCode)) {
                if (panel === "inputs") {
                    if (panelIndex < inputsData.length) {
                        var inp = inputsData[panelIndex];
                        if (inp && inp.connected) launch(inp.appId);
                    } else {
                        launch("com.webos.app.livetv");
                    }
                } else if (panelIndex === 1) {
                    launch("com.palm.app.settings");
                }
                closePanel();
            }
            else {
                reportKey(keyCode);
                closePanel();
            }
            return;
        }

        if (keyCode >= 0x31 && keyCode <= 0x39) {
            var idx = keyCode - 0x31;
            if (idx < Math.min(columns, tiles.length)) launch(tiles[idx].id);
            return;
        }

        if (area === "pills") {
            if (keyCode === keyLeft) { if (pillIndex > 0) pillIndex--; }
            else if (keyCode === keyRight) { if (pillIndex < 3) pillIndex++; }
            else if (keyCode === keyDown) { area = "home"; }
            else if (isOkKey(keyCode)) {
                if (pillIndex === 0) { loadInputs(); panel = "inputs"; panelIndex = 0; }
                else if (pillIndex === 1) { loadNav(); panel = "network"; panelIndex = 0; }
                else if (pillIndex === 2) { if (rootWindow.editMode) { rootWindow.leaveEdit(true); rootWindow.area = "home"; } else enterEdit(); }
                else launch("com.palm.app.settings");
            }
            return;
        }

        // area === "home"
        if (editMode) {
            if (picked) {
                var ti = tileIndex(rowIndex, colIndex);
                if (keyCode === keyLeft) {
                    if (tileCol(ti) > 0) { swapTiles(ti, ti - 1); colIndex--; }
                }
                else if (keyCode === keyRight) {
                    if (tileCol(ti) < rowCount(rowIndex) - 1) { swapTiles(ti, ti + 1); colIndex++; }
                }
                else if (keyCode === keyDown) {
                    // into the next row: dock -> first grid row, grid row -> row below
                    if (ti + columns < tiles.length) { swapTiles(ti, ti + columns); rowIndex++; }
                }
                else if (keyCode === keyUp) {
                    // up a row: grid row -> row above, first grid row -> dock
                    if (rowIndex > 0) { swapTiles(ti, ti - columns); rowIndex--; }
                }
                else if (isOkKey(keyCode) || isBackKey(keyCode)) picked = false;
            } else {
                if (keyCode === keyLeft) { if (colIndex > 0) colIndex--; }
                else if (keyCode === keyRight) { if (colIndex < rowCount(rowIndex) - 1) colIndex++; }
                else if (keyCode === keyUp) {
                    if (rowIndex > 0) {
                        rowIndex--;
                        colIndex = Math.min(colIndex, Math.max(0, rowCount(rowIndex) - 1));
                    } else { leaveEdit(true); area = "pills"; pillIndex = 2; }
                }
                else if (keyCode === keyDown) {
                    if (rowIndex + 1 < rowsCount) {
                        rowIndex++;
                        colIndex = Math.min(colIndex, Math.max(0, rowCount(rowIndex) - 1));
                    }
                }
                else if (isOkKey(keyCode)) picked = true;
                else if (isBackKey(keyCode)) leaveEdit(true);
            }
            return;
        }

        if (keyCode === keyLeft) {
            if (colIndex > 0) colIndex--;
        }
        else if (keyCode === keyRight) {
            if (colIndex < rowCount(rowIndex) - 1) colIndex++;
        }
        else if (keyCode === keyUp) {
            if (rowIndex > 0) {
                rowIndex--;
                colIndex = Math.min(colIndex, Math.max(0, rowCount(rowIndex) - 1));
            } else {
                area = "pills";
            }
        }
        else if (keyCode === keyDown) {
            if (rowIndex + 1 < rowsCount) {
                rowIndex++;
                colIndex = Math.min(colIndex, Math.max(0, rowCount(rowIndex) - 1));
            }
        }
        else if (isOkKey(keyCode)) {
            var app = currentItem();
            if (app) launch(app.id);
        }
        else if (isBackKey(keyCode)) {
            area = "pills";
        }
        else {
            reportKey(keyCode);
        }
    }

    Timer { interval: 1500; running: !rootWindow.loaded; repeat: true; onTriggered: rootWindow.loadApps() }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: { rootWindow.loadNav(); rootWindow.loadInputs(); } }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: rootWindow.tickClock() }
    Timer {
        interval: 15000; running: true; repeat: true
        onTriggered: { if (Date.now() - rootWindow.lastKeyAt > 180000) rootWindow.ambient = true; }
    }
    Component.onCompleted: {
        lastKeyAt = Date.now();
        tickClock();
        loadApps(); loadNav(); loadInputs();
    }

    // auto-refresh icons of focused app color
    onRowIndexChanged: updateFocusLook()
    onColIndexChanged: updateFocusLook()
    onTilesChanged: updateFocusLook()
    function updateFocusLook() {
        var app = currentItem();
        currentTileColor = tileColorOf(app);
        glowColor = glowColorOf(app);
        var c = hexRgb(glowColor) || [74, 20, 20];
        glowR = c[0] / 255; glowG = c[1] / 255; glowB = c[2] / 255;
    }

    Rectangle {
        anchors.fill: parent
        color: "#07070a"

        // warm ambient wash behind the header, tinted by the focused app
        RadialGradient {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(rootWindow.glowR, rootWindow.glowG, rootWindow.glowB, 0.34) }
                GradientStop { position: 0.40; color: Qt.rgba(rootWindow.glowR, rootWindow.glowG, rootWindow.glowB, 0.14) }
                GradientStop { position: 0.80; color: Qt.rgba(0.02, 0.02, 0.03, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0.01, 0.01, 0.015, 0.0) }
            }
            horizontalOffset: -700
            verticalOffset: -420
        }

        // ---- header: greeting / clock / date ----
        Column {
            x: 120
            y: 56
            spacing: 2

            Text {
                color: "#c9b8b8"
                font.pixelSize: 24
                text: rootWindow.greetingText
            }

            Row {
                spacing: 26

                Text {
                    color: "#ffffff"
                    font.pixelSize: 118
                    font.weight: Font.Light
                    text: rootWindow.clockText
                }

                Rectangle {
                    width: 2
                    height: 72
                    color: "#44ffffff"
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    color: "#d9d2d2"
                    font.pixelSize: 27
                    anchors.verticalCenter: parent.verticalCenter
                    text: rootWindow.dateText
                }
            }
        }

        // ---- pills: Inputs / Wi-Fi / Dock / Settings ----
        Row {
            id: pills
            anchors.right: parent.right
            anchors.rightMargin: 120
            y: 66
            spacing: 18

            Repeater {
                model: 4
                delegate: Rectangle {
                    property bool focused: rootWindow.area === "pills" && rootWindow.pillIndex === index
                    width: index === 3 ? 300 : 232
                    height: 78
                    radius: 39
                    color: focused ? "#ffffff" : "#1b181c"
                    opacity: focused ? 1.0 : 0.82
                    border.width: focused ? 0 : 1
                    border.color: "#33ffffff"

                    Row {
                        anchors.centerIn: parent
                        spacing: 12

                        Canvas {
                            width: 34
                            height: 34
                            anchors.verticalCenter: parent.verticalCenter
                            property color ink: parent.parent.focused ? "#101013" : "#ffffff"
                            property int kind: index
                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                ctx.strokeStyle = ink; ctx.fillStyle = ink; ctx.lineWidth = 4; ctx.lineCap = "round";
                                var w = 34, h = 34, cx = w / 2, cy = h / 2;
                                if (kind === 0) {
                                    // plug / input
                                    ctx.beginPath();
                                    ctx.rect(8, 4, 18, 26);
                                    ctx.stroke();
                                    ctx.beginPath();
                                    ctx.arc(17, 23, 2.5, 0, 6.283);
                                    ctx.fill();
                                } else if (kind === 1) {
                                    // wi-fi arcs
                                    for (var r = 5; r <= 15; r += 5) {
                                        ctx.beginPath();
                                        ctx.arc(17, 22, r, -Math.PI * 0.78, -Math.PI * 0.22);
                                        ctx.stroke();
                                    }
                                    ctx.beginPath();
                                    ctx.arc(17, 24, 2.2, 0, 6.283);
                                    ctx.fill();
                                } else if (kind === 2) {
                                    // dock bars
                                    ctx.fillRect(5, 8, 10, 6);
                                    ctx.fillRect(19, 8, 10, 6);
                                    ctx.fillRect(5, 20, 10, 6);
                                    ctx.fillRect(19, 20, 10, 6);
                                } else {
                                    // gear
                                    ctx.beginPath();
                                    ctx.arc(17, 17, 7, 0, 6.283);
                                    ctx.stroke();
                                    for (var i = 0; i < 8; i++) {
                                        var a = i * Math.PI / 4;
                                        var x1 = 17 + Math.cos(a) * 9, y1 = 17 + Math.sin(a) * 9;
                                        var x2 = 17 + Math.cos(a) * 13, y2 = 17 + Math.sin(a) * 13;
                                        ctx.beginPath();
                                        ctx.moveTo(x1, y1);
                                        ctx.lineTo(x2, y2);
                                        ctx.stroke();
                                    }
                                }
                            }
                            onInkChanged: requestPaint()
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            color: parent.parent.focused ? "#101013" : "#ffffff"
                            font.pixelSize: 29
                            text: index === 0 ? "Inputs"
                                  : index === 1 ? "Wi-Fi"
                                  : index === 2 ? (rootWindow.editMode ? "Done" : "Dock")
                                  : "Settings"
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            rootWindow.area = "pills";
                            rootWindow.pillIndex = index;
                            rootWindow.keyPressEvent(rootWindow.keyEnter);
                        }
                    }
                }
            }
        }

        // ---- big focused app name above the focused row ----
        Text {
            id: focusTitle
            x: 142
            y: rootWindow.bandY - rootWindow.rowIndex * rootWindow.rowStep - 128
            color: "#ffffff"
            font.pixelSize: 80
            font.weight: Font.Light
            text: currentItem() ? currentItem().title : ""
            opacity: (rootWindow.area === "home" && !rootWindow.editMode) ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        Text {
            id: editHint
            x: 142
            y: rootWindow.bandY - 86
            color: "#ffd24d"
            font.pixelSize: 32
            visible: rootWindow.editMode
            text: rootWindow.picked
                  ? "← → ↑ ↓  move tile   ·   OK — put down   ·   Back — put down"
                  : "← → ↑ ↓  select tile   ·   OK — pick up   ·   Back — done"
        }

        // ---- scrolling home: row 0 = dock band, rows 1.. = grid ----
        Item {
            id: homeContent
            x: 0
            y: rootWindow.bandY - rootWindow.rowIndex * rootWindow.rowStep
            width: rootWindow.width
            height: 4000
            Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            // dock band
            Rectangle {
                id: dockBand
                x: rootWindow.bandX
                y: 0
                width: rootWindow.bandW
                height: rootWindow.bandH
                radius: 42
                color: "#1c1a1d"
                opacity: 0.78
                border.width: 1.5
                border.color: "#2effffff"

                Row {
                    anchors.centerIn: parent
                    spacing: rootWindow.gapX

                    Repeater {
                        model: Math.min(rootWindow.columns, rootWindow.tiles.length)
                        delegate: Item {
                            property var app: rootWindow.tiles[index]
                            property bool focused: rootWindow.area === "home" && rootWindow.rowIndex === 0 && rootWindow.colIndex === index
                            width: rootWindow.tileW
                            height: rootWindow.tileH

                            Rectangle {
                                anchors.fill: parent
                                radius: 28
                                color: rootWindow.tileColorOf(app)
                                border.width: focused ? 5 : (rootWindow.editMode ? 1 : 0)
                                border.color: focused && rootWindow.picked ? "#ffd24d" : (focused ? "#ffffff" : "#55ffd24d")
                                scale: focused && rootWindow.picked ? 1.075 : (focused ? 1.05 : 1.0)
                                Behavior on scale { NumberAnimation { duration: 150 } }

                                Image {
                                    anchors.centerIn: parent
                                    source: app ? rootWindow.iconUrl(app.id) : ""
                                    width: parent.width - 40
                                    height: parent.height - 40
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    asynchronous: true
                                    cache: true
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (rootWindow.editMode) {
                                        rootWindow.area = "home"; rootWindow.rowIndex = 0; rootWindow.colIndex = index;
                                        if (rootWindow.picked) rootWindow.picked = false; else rootWindow.picked = true;
                                        return;
                                    }
                                    rootWindow.area = "home";
                                    rootWindow.rowIndex = 0;
                                    rootWindow.colIndex = index;
                                    rootWindow.keyPressEvent(rootWindow.keyEnter);
                                }
                            }
                        }
                    }
                }
            }

            // grid below dock: 4 columns, same tile size
            Grid {
                id: grid
                columns: rootWindow.columns
                columnSpacing: rootWindow.gapX
                rowSpacing: rootWindow.gapY
                x: rootWindow.bandX + rootWindow.bandPad
                y: rootWindow.bandH + rootWindow.gapY

                Repeater {
                    model: Math.max(0, rootWindow.tiles.length - rootWindow.columns)
                    delegate: Item {
                        property var app: rootWindow.tiles[index + rootWindow.columns]
                        property int gridRow: Math.floor(index / rootWindow.columns)
                        property int gridCol: index % rootWindow.columns
                        property bool focused: rootWindow.area === "home" && rootWindow.rowIndex === gridRow + 1 && rootWindow.colIndex === gridCol
                        property bool pickedHere: focused && rootWindow.editMode && rootWindow.picked
                        width: rootWindow.tileW
                        height: rootWindow.tileH

                        Rectangle {
                            anchors.fill: parent
                            radius: 28
                            color: rootWindow.tileColorOf(app)
                            border.width: focused ? 5 : (rootWindow.editMode ? 1 : 0)
                            border.color: focused ? (pickedHere ? "#ffd24d" : "#ffffff") : "#55ffd24d"
                            scale: pickedHere ? 1.075 : (focused ? 1.05 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150 } }

                            Image {
                                anchors.centerIn: parent
                                source: app ? rootWindow.iconUrl(app.id) : ""
                                width: parent.width - 40
                                height: parent.height - 40
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                asynchronous: true
                                cache: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                rootWindow.area = "home";
                                rootWindow.rowIndex = gridRow + 1;
                                rootWindow.colIndex = gridCol;
                                if (rootWindow.editMode) { if (rootWindow.picked) rootWindow.picked = false; else rootWindow.picked = true; return; }
                                rootWindow.keyPressEvent(rootWindow.keyEnter);
                            }
                        }
                    }
                }
            }
        }

        // ---- panel (inputs / network), top-right under the pills ----
        Rectangle {
            id: panelBox
            visible: rootWindow.panel !== ""
            x: rootWindow.width - 120 - 560
            y: 170
            width: 560
            height: rootWindow.panel === "inputs"
                    ? 32 + rootWindow.panelCount() * 78
                    : 32 + 78 * 2
            radius: 40
            color: "#1b181b"
            opacity: 0.94
            border.width: 1
            border.color: "#22ffffff"

            Rectangle {
                id: panelClip
                anchors.fill: parent
                anchors.margins: 4
                radius: 36
                color: "transparent"
                clip: true

                Column {
                    x: 12
                    y: 16
                    spacing: 0

                    Repeater {
                        model: rootWindow.panel === "inputs" ? rootWindow.panelCount() : 2
                        delegate: Item {
                            property bool isLive: rootWindow.panel === "inputs" && index === rootWindow.inputsData.length
                            property bool isInput: rootWindow.panel === "inputs" && index < rootWindow.inputsData.length
                            property var inp: isInput ? rootWindow.inputsData[index] : null
                            property bool selected: rootWindow.panelIndex === index
                            width: 536
                            height: 78

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 4
                                radius: 30
                                color: selected ? "#ffffff" : "transparent"

                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 26
                                    spacing: 16

                                    Canvas {
                                        width: 30
                                        height: 30
                                        anchors.verticalCenter: parent.verticalCenter
                                        property color ink: selected ? "#101013" : "#ffffff"
                                        onPaint: {
                                            var ctx = getContext("2d");
                                            ctx.clearRect(0, 0, width, height);
                                            ctx.strokeStyle = ink; ctx.fillStyle = ink; ctx.lineWidth = 3;
                                            if (isLive) {
                                                ctx.beginPath();
                                                ctx.rect(3, 7, 24, 17);
                                                ctx.stroke();
                                                ctx.beginPath();
                                                ctx.moveTo(11, 27); ctx.lineTo(19, 27);
                                                ctx.stroke();
                                            } else {
                                                ctx.beginPath();
                                                ctx.rect(7, 2, 16, 24);
                                                ctx.stroke();
                                                ctx.beginPath();
                                                ctx.arc(15, 21, 2, 0, 6.283);
                                                ctx.fill();
                                            }
                                        }
                                        onInkChanged: requestPaint()
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: selected ? "#101013" : "#ffffff"
                                        font.pixelSize: 27
                                        text: {
                                            if (rootWindow.panel === "network") {
                                                return index === 0
                                                    ? (rootWindow.netType === "wifi" ? "Wi-Fi · " + rootWindow.netSsid
                                                       : rootWindow.netType === "wired" ? "Ethernet · " + rootWindow.netIp
                                                       : "No network")
                                                    : "Network settings";
                                            }
                                            if (isLive) return "Live TV";
                                            var i = rootWindow.inputAt(index);
                                            if (!i) return "";
                                            var label = i.label || i.id || "";
                                            if (i.cec) label = label + " " + i.cec;
                                            return label;
                                        }
                                    }
                                }

                                Item {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 26
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 150
                                    height: 30
                                    visible: isInput && inp && inp.connected

                                    Rectangle {
                                        width: 12; height: 12; radius: 6
                                        color: "#4cd964"
                                        anchors.right: parent.right
                                        anchors.rightMargin: 112
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: selected ? "#5b6b5b" : "#8a9a8a"
                                        font.pixelSize: 22
                                        text: "Connected"
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: { rootWindow.panelIndex = index; rootWindow.keyPressEvent(rootWindow.keyEnter); }
                            }
                        }
                    }
                }
            }
        }

        // ---- ambient clock ----
        Rectangle {
            id: ambientLayer
            anchors.fill: parent
            color: "#050508"
            opacity: rootWindow.ambient ? 0.96 : 0
            Behavior on opacity { NumberAnimation { duration: 500 } }

            Text {
                anchors.centerIn: parent
                color: "#ffffff"
                font.pixelSize: 210
                font.weight: Font.Thin
                text: rootWindow.clockText
            }
        }
    }
}
