// SPDX-License-Identifier: GPL-3.0-or-later
// techtok-compositor.qml - Dedicated Qt 5.15 Wayland XdgShell host for Tech-Tok on Sailfish OS
import QtQuick 2.12
import QtQuick.Window 2.12
import QtWayland.Compositor 1.3

WaylandCompositor {
    id: compositor

    // Immutable Tech Suite package identifier — DO NOT CHANGE across releases
    readonly property string techAppId: "tech.tok.com.pl"
    socketName: "wayland-techtok"
    property int uiScale: 3
    property int renderScale: 2
    property int bridgePort: 19451
    property string uiLang: "en"
    property string initialUrl: "https://www.tiktok.com/foryou"

    function t(plStr, enStr, deStr, frStr, esStr) {
        var lang = String(uiLang || Qt.locale().name || "en").slice(0, 2).toLowerCase()
        if (lang === "pl") return plStr
        if (lang === "de" && deStr) return deStr
        if (lang === "fr" && frStr) return frStr
        if (lang === "es" && esStr) return esStr
        return enStr
    }

    property string currentUrl: initialUrl
    property string currentTitle: "Tech-Tok"
    property bool canGoBack: false
    property var activeToplevel: null
    property var activeShellItem: null
    property int openPopupCount: 0
    property int lastRaiseSeq: 0
    property int lastUiVer: 0

    // Native search overlay & menu state
    property bool searchSheetOpen: false
    property string searchQueryText: ""
    property bool menuSheetOpen: false
    property bool webInputOpen: false
    property bool lastWebInputFocused: false
    property string activeFieldPlaceholder: ""
    property bool activeFieldIsPassword: false
    property string toastText: ""

    // Native Sailfish OS Maliit keyboard bridge state
    property bool nativeImAvailable: true
    property bool nativeImVisible: false
    property int nativeImHeight: 0
    property int lastImEventSeq: 0

    readonly property string activeTab: {
        var u = String(currentUrl || "").toLowerCase()
        if (u.indexOf("/following") !== -1) return "following"
        if (u.indexOf("/search") !== -1) return "search"
        if (u.indexOf("/profile") !== -1 || u.indexOf("/login") !== -1 || u.indexOf("/@") !== -1) return "profile"
        return "foryou"
    }

    onSearchSheetOpenChanged: syncNativeKeyboard()
    onWebInputOpenChanged: syncNativeKeyboard()

    function showToast(msg) {
        toastText = String(msg || "")
        if (toastText.length > 0) toastTimer.restart()
    }

    function bridgeRequest(method, path, payload, cb) {
        if (bridgePort <= 0) return
        var xhr = new XMLHttpRequest()
        xhr.open(method, "http://127.0.0.1:" + bridgePort + path, true)
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && cb) {
                try {
                    cb(JSON.parse(xhr.responseText || "{}"))
                } catch (e) {
                    cb({ "ok": false })
                }
            }
        }
        xhr.send(payload ? JSON.stringify(payload) : null)
    }

    function navigateTo(url) {
        if (!url) return
        searchSheetOpen = false
        menuSheetOpen = false
        webInputOpen = false
        lastWebInputFocused = false
        bridgeRequest("POST", "/navigate", { "url": url }, null)
    }

    function submitSearch() {
        var q = String(searchQueryText || "").trim()
        if (!q) return
        searchSheetOpen = false
        menuSheetOpen = false
        webInputOpen = false
        bridgeRequest("POST", "/search", { "query": q }, null)
    }

    function showNativeIm(target, mode, text) {
        bridgeRequest("POST", "/im/show", {
            "target": target || "qml",
            "mode": mode || "text",
            "text": String(text || "")
        }, function(res) {
            if (res && res.available !== undefined) {
                compositor.nativeImAvailable = !!res.available
            }
        })
    }

    function hideNativeIm() {
        bridgeRequest("POST", "/im/hide", {}, null)
    }

    function syncNativeKeyboard() {
        if (searchSheetOpen) {
            showNativeIm("qml", "text", searchQueryText)
        } else if (webInputOpen) {
            showNativeIm("web", activeFieldIsPassword ? "password" : "web", "")
        } else {
            hideNativeIm()
        }
    }

    function applyNativeImEvent(ev) {
        if (!ev || !ev.op) return
        if (ev.op === "hide") {
            if (webInputOpen) {
                webInputOpen = false
                lastWebInputFocused = false
                bridgeRequest("POST", "/blur", {}, null)
            }
            return
        }
        if (ev.op === "text" && searchSheetOpen) {
            var bs = Number(ev.backspaces || 0)
            var ins = String(ev.text || "")
            if (bs > 0) {
                searchQueryText = searchQueryText.slice(0, Math.max(0, searchQueryText.length - bs))
            }
            if (ins.length > 0) {
                searchQueryText = searchQueryText + ins
            }
            return
        }
        if (ev.op === "key" && searchSheetOpen) {
            if (ev.key === "Backspace" && searchQueryText.length > 0) {
                searchQueryText = searchQueryText.slice(0, searchQueryText.length - 1)
            } else if (ev.key === "Enter") {
                submitSearch()
            }
        }
    }

    function applySnapshot(snap) {
        if (!snap || !snap.ok) return
        if (snap.ver) compositor.lastUiVer = snap.ver
        var st = snap.state
        if (st && st.ok) {
            if (st.url) compositor.currentUrl = st.url
            if (st.title) compositor.currentTitle = st.title
            compositor.canGoBack = !!st.canGoBack
            if (st.raiseSeq && st.raiseSeq > compositor.lastRaiseSeq) {
                compositor.lastRaiseSeq = st.raiseSeq
                hostWin.visible = false
                raiseShowTimer.restart()
            }
        }
        var fc = snap.focus
        if (fc && fc.ok && !searchSheetOpen && !menuSheetOpen) {
            var nowFocused = !!fc.focused
            if (nowFocused && !compositor.lastWebInputFocused && !compositor.webInputOpen) {
                compositor.activeFieldPlaceholder = fc.placeholder || ""
                compositor.activeFieldIsPassword = !!fc.isPassword
                compositor.webInputOpen = true
            } else if (!nowFocused && compositor.lastWebInputFocused && compositor.webInputOpen) {
                compositor.webInputOpen = false
            }
            compositor.lastWebInputFocused = nowFocused
        }
        var im = snap.im
        if (im && im.ok) {
            compositor.nativeImAvailable = !!im.available
            compositor.nativeImVisible = !!im.visible
            compositor.nativeImHeight = Number(im.height || 0)
            if (im.events && im.events.length > 0) {
                for (var i = 0; i < im.events.length; i++) {
                    var ev = im.events[i]
                    if (ev && ev.seq && ev.seq > compositor.lastImEventSeq) {
                        compositor.lastImEventSeq = ev.seq
                        compositor.applyNativeImEvent(ev)
                    }
                }
            }
        }
    }

    function startUiEventLongPoll() {
        if (bridgePort <= 0) return
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "http://127.0.0.1:" + bridgePort + "/ui/events?since=" + compositor.lastUiVer, true)
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    try {
                        compositor.applySnapshot(JSON.parse(xhr.responseText || "{}"))
                    } catch (e) {}
                    uiRetryTimer.interval = 30
                } else {
                    uiRetryTimer.interval = 700
                }
                uiRetryTimer.restart()
            }
        }
        xhr.send(null)
    }

    function syncToplevelSize() {
        if (!activeToplevel || !activeShellItem || !activeShellItem.surface) return
        var s = Math.max(1, compositor.uiScale)
        var r = Math.max(1, compositor.renderScale)
        var baseW = Math.max(320, Math.round(hostWin.width / s))
        var maxW = Math.max(baseW, Math.round(hostWin.width / r))
        var w = Math.min(maxW, Math.max(500, baseW))
        var h = Math.max(240, Math.round(hostWin.viewportHeight * (w / Math.max(1, hostWin.width))))
        try {
            activeToplevel.sendFullscreen(Qt.size(w, h))
        } catch (e) {}
    }

    Timer {
        id: raiseShowTimer
        interval: 80
        repeat: false
        onTriggered: {
            hostWin.visible = true
            compositor.syncToplevelSize()
        }
    }

    Timer {
        id: toastTimer
        interval: 2200
        repeat: false
        onTriggered: compositor.toastText = ""
    }

    Timer {
        id: uiRetryTimer
        interval: 300
        repeat: false
        running: true
        onTriggered: compositor.startUiEventLongPoll()
    }

    WaylandOutput {
        id: output
        compositor: compositor
        sizeFollowsWindow: true
        scaleFactor: compositor.renderScale

        window: Window {
            id: hostWin
            width: Screen.width > 0 ? Screen.width : 1080
            height: Screen.height > 0 ? Screen.height : 2340
            visible: true
            color: "#08080c"
            title: "Tech-Tok"

            onClosing: {
                close.accepted = true
                if (compositor.activeToplevel) {
                    try { compositor.activeToplevel.sendClose() } catch (e) {}
                }
                Qt.quit()
            }

            readonly property int s: Math.max(1, compositor.uiScale)
            readonly property int navBarHeight: Math.round(56 * s)
            readonly property int activeKbHeight: compositor.nativeImVisible
                ? Math.max(0, Math.min(Math.round(height * 0.48), compositor.nativeImHeight))
                : 0
            readonly property int viewportHeight: Math.max(
                Math.round(240 * s),
                height - navBarHeight - (compositor.webInputOpen ? activeKbHeight : 0)
            )

            readonly property real baseLogicalW: Math.min(
                Math.max(320, hostWin.width / Math.max(1, compositor.renderScale)),
                Math.max(500, hostWin.width / hostWin.s)
            )
            readonly property real baseLogicalH: Math.max(
                240,
                hostWin.viewportHeight * (baseLogicalW / Math.max(1, hostWin.width))
            )
            readonly property real activeSurfW: (compositor.activeShellItem && compositor.activeShellItem.surfW >= 320 && compositor.activeShellItem.surfW <= hostWin.width)
                ? compositor.activeShellItem.surfW : baseLogicalW
            readonly property real activeSurfH: (compositor.activeShellItem && compositor.activeShellItem.surfH >= 240 && compositor.activeShellItem.surfH <= hostWin.height)
                ? compositor.activeShellItem.surfH : baseLogicalH

            onViewportHeightChanged: resizeDebounce.restart()
            onWidthChanged: resizeDebounce.restart()

            Timer {
                id: resizeDebounce
                interval: 80
                repeat: false
                onTriggered: compositor.syncToplevelSize()
            }

            // 1. Main TikTok viewport
            Item {
                id: viewportClip
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: hostWin.viewportHeight
                clip: true

                Item {
                    id: surfaceContainer
                    width: hostWin.activeSurfW
                    height: hostWin.activeSurfH
                    transform: Scale {
                        origin.x: 0
                        origin.y: 0
                        xScale: hostWin.width / Math.max(1, surfaceContainer.width)
                        yScale: hostWin.viewportHeight / Math.max(1, surfaceContainer.height)
                    }
                }

                Item {
                    id: popupContainer
                    width: surfaceContainer.width
                    height: surfaceContainer.height
                    transform: Scale {
                        origin.x: 0
                        origin.y: 0
                        xScale: hostWin.width / Math.max(1, popupContainer.width)
                        yScale: hostWin.viewportHeight / Math.max(1, popupContainer.height)
                    }
                    z: 10
                }

                // Startup splash
                Rectangle {
                    anchors.fill: parent
                    color: "#08080c"
                    visible: surfaceContainer.children.length === 0

                    Column {
                        anchors.centerIn: parent
                        spacing: 14 * hostWin.s

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "♪"
                            color: "#fe2c55"
                            font.pixelSize: 54 * hostWin.s
                            font.bold: true
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Tech-Tok"
                            color: "#ffffff"
                            font.pixelSize: 24 * hostWin.s
                            font.bold: true
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: compositor.t("Uruchamianie TikToka...", "Starting TikTok...", "TikTok wird gestartet...", "Démarrage de TikTok...", "Iniciando TikTok...")
                            color: "#8e96aa"
                            font.pixelSize: 13 * hostWin.s
                        }
                    }
                }
            }

            // 2. Web keyboard helper bar (dismiss button when typing inside TikTok forms/comments)
            Rectangle {
                id: webImBar
                visible: compositor.webInputOpen && !compositor.searchSheetOpen
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: navBar.top
                anchors.bottomMargin: hostWin.activeKbHeight
                height: Math.round(40 * hostWin.s)
                color: "#141620"
                z: 25

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: Math.max(1, hostWin.s)
                    color: "#292d3e"
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 14 * hostWin.s
                    anchors.right: closeImBtn.left
                    anchors.rightMargin: 10 * hostWin.s
                    anchors.verticalCenter: parent.verticalCenter
                    text: compositor.activeFieldPlaceholder.length > 0
                        ? compositor.activeFieldPlaceholder
                        : compositor.t("Wpisywanie tekstu (klawiatura Sailfish OS)", "Typing (Sailfish OS keyboard)")
                    color: "#a7b1c8"
                    font.pixelSize: 12 * hostWin.s
                    elide: Text.ElideRight
                }

                Rectangle {
                    id: closeImBtn
                    anchors.right: parent.right
                    anchors.rightMargin: 10 * hostWin.s
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(78 * hostWin.s)
                    height: Math.round(28 * hostWin.s)
                    radius: 8 * hostWin.s
                    color: "#25293a"

                    Text {
                        anchors.centerIn: parent
                        text: compositor.t("Gotowe", "Done")
                        color: "#25f4ee"
                        font.pixelSize: 12 * hostWin.s
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            compositor.webInputOpen = false
                            compositor.lastWebInputFocused = false
                            compositor.hideNativeIm()
                            compositor.bridgeRequest("POST", "/blur", {}, null)
                        }
                    }
                }
            }

            // 3. Dedicated Native Search Overlay (uses native Sailfish OS Maliit keyboard!)
            Rectangle {
                id: searchOverlay
                visible: compositor.searchSheetOpen
                anchors.fill: parent
                color: "#cc08080c"
                z: 40

                MouseArea {
                    anchors.fill: parent
                    onClicked: compositor.searchSheetOpen = false
                }

                Rectangle {
                    id: searchCard
                    anchors.top: parent.top
                    anchors.topMargin: Math.round(44 * hostWin.s)
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 12 * hostWin.s
                    height: Math.round(142 * hostWin.s)
                    radius: 14 * hostWin.s
                    color: "#151722"
                    border.width: Math.max(1, hostWin.s)
                    border.color: "#2b3044"

                    MouseArea { anchors.fill: parent }

                    Text {
                        id: searchTitle
                        anchors.top: parent.top
                        anchors.topMargin: 12 * hostWin.s
                        anchors.left: parent.left
                        anchors.leftMargin: 14 * hostWin.s
                        text: compositor.t("Szukaj w TikTok (hasło lub @twórca)", "Search TikTok (keyword or @creator)")
                        color: "#e6edf8"
                        font.pixelSize: 13 * hostWin.s
                        font.bold: true
                    }

                    Rectangle {
                        id: searchInputBox
                        anchors.top: searchTitle.bottom
                        anchors.topMargin: 10 * hostWin.s
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 12 * hostWin.s
                        height: Math.round(44 * hostWin.s)
                        radius: 10 * hostWin.s
                        color: "#0b0d14"
                        border.width: Math.max(1, hostWin.s)
                        border.color: "#25f4ee"

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 12 * hostWin.s
                            anchors.right: clearSearchBtn.left
                            anchors.rightMargin: 8 * hostWin.s
                            anchors.verticalCenter: parent.verticalCenter
                            text: compositor.searchQueryText.length > 0
                                ? (compositor.searchQueryText + "│")
                                : compositor.t("Wpisz czego szukasz...", "Type what you are looking for...")
                            color: compositor.searchQueryText.length > 0 ? "#ffffff" : "#70798f"
                            font.pixelSize: 14 * hostWin.s
                            elide: Text.ElideLeft
                        }

                        Rectangle {
                            id: clearSearchBtn
                            visible: compositor.searchQueryText.length > 0
                            anchors.right: parent.right
                            anchors.rightMargin: 6 * hostWin.s
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.round(30 * hostWin.s)
                            height: Math.round(30 * hostWin.s)
                            radius: 15 * hostWin.s
                            color: "#262b3d"

                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                color: "#ffffff"
                                font.pixelSize: 13 * hostWin.s
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: compositor.searchQueryText = ""
                            }
                        }

                        MouseArea {
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.left: parent.left
                            anchors.right: clearSearchBtn.left
                            onClicked: compositor.showNativeIm("qml", "text", compositor.searchQueryText)
                        }
                    }

                    Row {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 10 * hostWin.s
                        anchors.right: parent.right
                        anchors.rightMargin: 12 * hostWin.s
                        spacing: 10 * hostWin.s

                        Rectangle {
                            width: Math.round(92 * hostWin.s)
                            height: Math.round(36 * hostWin.s)
                            radius: 9 * hostWin.s
                            color: "#25293a"

                            Text {
                                anchors.centerIn: parent
                                text: compositor.t("Anuluj", "Cancel")
                                color: "#d0d7e8"
                                font.pixelSize: 13 * hostWin.s
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: compositor.searchSheetOpen = false
                            }
                        }

                        Rectangle {
                            width: Math.round(112 * hostWin.s)
                            height: Math.round(36 * hostWin.s)
                            radius: 9 * hostWin.s
                            color: "#fe2c55"

                            Text {
                                anchors.centerIn: parent
                                text: compositor.t("Szukaj", "Search")
                                color: "#ffffff"
                                font.pixelSize: 13 * hostWin.s
                                font.bold: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: compositor.submitSearch()
                            }
                        }
                    }
                }
            }

            // 4. Compact Action Menu Sheet
            Rectangle {
                id: menuOverlay
                visible: compositor.menuSheetOpen
                anchors.fill: parent
                color: "#aa08080c"
                z: 35

                MouseArea {
                    anchors.fill: parent
                    onClicked: compositor.menuSheetOpen = false
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 10 * hostWin.s
                    anchors.rightMargin: 10 * hostWin.s
                    anchors.bottomMargin: hostWin.navBarHeight + 10 * hostWin.s
                    height: menuCol.height + 24 * hostWin.s
                    radius: 14 * hostWin.s
                    color: "#151722"
                    border.width: Math.max(1, hostWin.s)
                    border.color: "#2b3044"

                    MouseArea { anchors.fill: parent }

                    Column {
                        id: menuCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12 * hostWin.s
                        spacing: 8 * hostWin.s

                        Repeater {
                            model: [
                                { "id": "login",   "label": compositor.t("→ Zaloguj się w TikTok", "→ Sign in to TikTok") },
                                { "id": "explore", "label": compositor.t("◈ Eksploruj", "◈ Explore") },
                                { "id": "back",    "label": compositor.t("← Wstecz", "← Back") },
                                { "id": "reload",  "label": compositor.t("↻ Odśwież stronę", "↻ Reload page") },
                                { "id": "copy",    "label": compositor.t("⧉ Kopiuj aktualny link", "⧉ Copy current link") }
                            ]

                            delegate: Rectangle {
                                width: menuCol.width
                                height: Math.round(44 * hostWin.s)
                                radius: 10 * hostWin.s
                                color: "#1f2333"

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 14 * hostWin.s
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label
                                    color: "#f2f5fc"
                                    font.pixelSize: 14 * hostWin.s
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        compositor.menuSheetOpen = false
                                        if (modelData.id === "login") {
                                            compositor.navigateTo("https://www.tiktok.com/login/phone-or-email/email")
                                        } else if (modelData.id === "explore") {
                                            compositor.navigateTo("https://www.tiktok.com/explore")
                                        } else if (modelData.id === "back") {
                                            compositor.bridgeRequest("POST", "/back", {}, null)
                                        } else if (modelData.id === "reload") {
                                            compositor.bridgeRequest("POST", "/reload", {}, null)
                                        } else if (modelData.id === "copy") {
                                            compositor.bridgeRequest("POST", "/copy-url", {}, function() {
                                                compositor.showToast(compositor.t("Skopiowano link", "Link copied"))
                                            })
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 5. Toast notification
            Rectangle {
                visible: compositor.toastText.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: navBar.top
                anchors.bottomMargin: 16 * hostWin.s
                width: Math.min(hostWin.width - 32 * hostWin.s, toastLbl.implicitWidth + 28 * hostWin.s)
                height: Math.round(36 * hostWin.s)
                radius: 18 * hostWin.s
                color: "#e6191c28"
                border.width: Math.max(1, hostWin.s)
                border.color: "#25f4ee"
                z: 45

                Text {
                    id: toastLbl
                    anchors.centerIn: parent
                    text: compositor.toastText
                    color: "#ffffff"
                    font.pixelSize: 13 * hostWin.s
                }
            }

            // 6. Native TikTok-style Bottom Navigation Bar
            Rectangle {
                id: navBar
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: hostWin.navBarHeight
                color: "#090a10"
                z: 30

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: Math.max(1, hostWin.s)
                    color: "#222636"
                }

                Row {
                    anchors.fill: parent

                    // Tab 1: For You
                    Item {
                        width: parent.width / 5
                        height: parent.height

                        Column {
                            anchors.centerIn: parent
                            spacing: 2 * hostWin.s
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "▶"
                                color: compositor.activeTab === "foryou" ? "#fe2c55" : "#e0e6f5"
                                font.pixelSize: 16 * hostWin.s
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: compositor.t("Dla Ciebie", "For You")
                                color: compositor.activeTab === "foryou" ? "#fe2c55" : "#9aa3b8"
                                font.pixelSize: 10 * hostWin.s
                                font.bold: compositor.activeTab === "foryou"
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: compositor.navigateTo("https://www.tiktok.com/foryou")
                        }
                    }

                    // Tab 2: Following
                    Item {
                        width: parent.width / 5
                        height: parent.height

                        Column {
                            anchors.centerIn: parent
                            spacing: 2 * hostWin.s
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "★"
                                color: compositor.activeTab === "following" ? "#fe2c55" : "#e0e6f5"
                                font.pixelSize: 17 * hostWin.s
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: compositor.t("Obserwow.", "Following")
                                color: compositor.activeTab === "following" ? "#fe2c55" : "#9aa3b8"
                                font.pixelSize: 10 * hostWin.s
                                font.bold: compositor.activeTab === "following"
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: compositor.navigateTo("https://www.tiktok.com/following")
                        }
                    }

                    // Tab 3: Native Search (fixes TikTok mobile search!)
                    Item {
                        width: parent.width / 5
                        height: parent.height

                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.round(48 * hostWin.s)
                            height: Math.round(32 * hostWin.s)
                            radius: 9 * hostWin.s
                            color: compositor.searchSheetOpen ? "#25f4ee" : "#fe2c55"

                            // Crisp vector magnifying glass icon (independent of monochrome emoji font)
                            Item {
                                anchors.centerIn: parent
                                width: Math.round(18 * hostWin.s)
                                height: Math.round(18 * hostWin.s)

                                Rectangle {
                                    x: Math.round(1 * hostWin.s)
                                    y: Math.round(1 * hostWin.s)
                                    width: Math.round(12 * hostWin.s)
                                    height: Math.round(12 * hostWin.s)
                                    radius: Math.round(6 * hostWin.s)
                                    color: "transparent"
                                    border.width: Math.max(2, Math.round(2 * hostWin.s))
                                    border.color: compositor.searchSheetOpen ? "#08080c" : "#ffffff"
                                }

                                Rectangle {
                                    x: Math.round(11 * hostWin.s)
                                    y: Math.round(11 * hostWin.s)
                                    width: Math.round(7 * hostWin.s)
                                    height: Math.max(2, Math.round(2 * hostWin.s))
                                    radius: Math.max(1, Math.round(1 * hostWin.s))
                                    color: compositor.searchSheetOpen ? "#08080c" : "#ffffff"
                                    rotation: 45
                                    transformOrigin: Item.Left
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                compositor.menuSheetOpen = false
                                compositor.searchSheetOpen = !compositor.searchSheetOpen
                            }
                        }
                    }

                    // Tab 4: Profile
                    Item {
                        width: parent.width / 5
                        height: parent.height

                        Column {
                            anchors.centerIn: parent
                            spacing: 2 * hostWin.s
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "●"
                                color: compositor.activeTab === "profile" ? "#fe2c55" : "#e0e6f5"
                                font.pixelSize: 16 * hostWin.s
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: compositor.t("Profil", "Profile")
                                color: compositor.activeTab === "profile" ? "#fe2c55" : "#9aa3b8"
                                font.pixelSize: 10 * hostWin.s
                                font.bold: compositor.activeTab === "profile"
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: compositor.navigateTo("https://www.tiktok.com/profile")
                        }
                    }

                    // Tab 5: Menu
                    Item {
                        width: parent.width / 5
                        height: parent.height

                        Column {
                            anchors.centerIn: parent
                            spacing: 2 * hostWin.s
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "⋮"
                                color: compositor.menuSheetOpen ? "#25f4ee" : "#e0e6f5"
                                font.pixelSize: 18 * hostWin.s
                                font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: compositor.t("Więcej", "More")
                                color: compositor.menuSheetOpen ? "#25f4ee" : "#9aa3b8"
                                font.pixelSize: 10 * hostWin.s
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                compositor.searchSheetOpen = false
                                compositor.menuSheetOpen = !compositor.menuSheetOpen
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: chromeComponent

        ShellSurfaceItem {
            id: shellItem
            property var toplevelObj: null
            property bool hasBubbleSubsurface: false
            readonly property real surfW: (surface && surface.destinationSize && surface.destinationSize.width > 0)
                ? surface.destinationSize.width
                : ((surface && surface.bufferSize.width > 0)
                    ? (surface.bufferSize.width / Math.max(1, surface.bufferScale))
                    : 0)
            readonly property real surfH: (surface && surface.destinationSize && surface.destinationSize.height > 0)
                ? surface.destinationSize.height
                : ((surface && surface.bufferSize.height > 0)
                    ? (surface.bufferSize.height / Math.max(1, surface.bufferScale))
                    : 0)
            x: 0
            y: 0
            width: surfW >= 320 ? surfW : hostWin.baseLogicalW
            height: surfH >= 240 ? surfH : hostWin.baseLogicalH
            smooth: true
            sizeFollowsSurface: false
            inputEventsEnabled: true
            touchEventsEnabled: compositor.openPopupCount === 0 && !hasBubbleSubsurface
            focusOnClick: true
            autoCreatePopupItems: false

            onSurfaceDestroyed: {
                var surviving = null
                if (surfaceContainer) {
                    for (var i = surfaceContainer.children.length - 1; i >= 0; i--) {
                        var ch = surfaceContainer.children[i]
                        if (ch && ch !== shellItem && ch.surface) {
                            surviving = ch
                            break
                        }
                    }
                }
                if (compositor.activeShellItem === shellItem) {
                    compositor.activeShellItem = surviving
                    compositor.activeToplevel = surviving ? (surviving.toplevelObj || null) : null
                }
                destroy()
                if (surviving) {
                    surviving.forceActiveFocus()
                    Qt.callLater(compositor.syncToplevelSize)
                } else {
                    Qt.quit()
                }
            }

            function fixSubsurfaces() {
                if (!compositor || !surfaceContainer) return
                var inv = 1.0 / Math.max(1, compositor.renderScale)
                var bubbleFound = false
                for (var i = 0; i < children.length; i++) {
                    var c = children[i]
                    if (!c) continue
                    c.transformOrigin = Item.TopLeft
                    c.scale = inv
                    var scaledW = c.width * inv
                    var scaledH = c.height * inv
                    var hasContent = !c.surface || c.surface.hasContent
                    var isToast = scaledW >= 180 && scaledH > 0 && scaledH <= 96 && c.y <= 160
                    if (isToast) {
                        c.visible = false
                        c.opacity = 0
                        c.inputEventsEnabled = false
                        continue
                    }
                    var isFloatingBubble = c.visible && hasContent && !isToast
                        && scaledW >= 180 && scaledH >= 110
                        && (scaledW < surfaceContainer.width * 0.95 || scaledH < surfaceContainer.height * 0.95)
                    if (isFloatingBubble) {
                        bubbleFound = true
                        c.inputEventsEnabled = true
                        c.touchEventsEnabled = false
                        c.focusOnClick = true
                        c.z = 50
                    }
                    if (!c._techtokFixed) {
                        c._techtokFixed = true
                        c.widthChanged.connect(fixSubsurfaces)
                        c.heightChanged.connect(fixSubsurfaces)
                        c.visibleChanged.connect(fixSubsurfaces)
                    }
                }
                if (hasBubbleSubsurface !== bubbleFound) {
                    hasBubbleSubsurface = bubbleFound
                    if (!bubbleFound && compositor && compositor.activeShellItem) {
                        compositor.activeShellItem.forceActiveFocus()
                    }
                }
            }

            onChildrenChanged: fixSubsurfaces()
        }
    }

    Component {
        id: popupComponent

        ShellSurfaceItem {
            id: popupItem
            property var xdgPopupObj: null
            property real logicalW: (surface && surface.destinationSize && surface.destinationSize.width > 0)
                ? surface.destinationSize.width
                : (surface ? (surface.bufferSize.width / Math.max(1, surface.bufferScale)) : 0)
            property real logicalH: (surface && surface.destinationSize && surface.destinationSize.height > 0)
                ? surface.destinationSize.height
                : (surface ? (surface.bufferSize.height / Math.max(1, surface.bufferScale)) : 0)
            width: logicalW
            height: logicalH
            x: {
                var rawX = xdgPopupObj ? xdgPopupObj.configuredGeometry.x : 0
                return Math.max(0, Math.min(Math.max(0, popupContainer.width - width), rawX))
            }
            y: {
                var rawY = xdgPopupObj ? xdgPopupObj.configuredGeometry.y : 0
                return Math.max(0, Math.min(Math.max(0, popupContainer.height - height), rawY))
            }
            sizeFollowsSurface: false
            inputEventsEnabled: true
            touchEventsEnabled: false
            focusOnClick: true
            autoCreatePopupItems: false

            Component.onCompleted: {
                if (compositor) compositor.openPopupCount = compositor.openPopupCount + 1
            }

            Component.onDestruction: {
                if (compositor) {
                    compositor.openPopupCount = Math.max(0, compositor.openPopupCount - 1)
                    if (compositor.openPopupCount === 0 && compositor.activeShellItem) {
                        compositor.activeShellItem.forceActiveFocus()
                    }
                }
            }

            onSurfaceDestroyed: destroy()
        }
    }

    XdgShell {
        id: xdgShell

        onToplevelCreated: {
            compositor.activeToplevel = toplevel
            var item = chromeComponent.createObject(surfaceContainer, {
                "shellSurface": xdgSurface,
                "toplevelObj": toplevel,
                "z": surfaceContainer.children.length + 1
            })
            compositor.activeShellItem = item
            if (item) {
                item.forceActiveFocus()
            }
            Qt.callLater(compositor.syncToplevelSize)
        }

        onPopupCreated: {
            var pItem = popupComponent.createObject(popupContainer, {
                "shellSurface": xdgSurface,
                "xdgPopupObj": popup
            })
            if (pItem) {
                pItem.forceActiveFocus()
                pItem.takeFocus()
            }
        }
    }
}
