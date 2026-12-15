import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import QtMultimedia
import MediaFlow 1.0
import "components"

Item {
    id: root
    anchors.fill: parent

    property string manualSongSegmentId: ""
    // Sizing tiers for header controls:
    // 1. iconOnlyHeader: Collapse broadcast buttons to icon-only when window is narrow (< 1120px)
    // 2. compactHeader: Punchy concise labels (LIVE, ZOOM, WEBCAM, AUDIENCE) between 1120px and 1460px
    // 3. veryCompactHeader: Shrink workbook/meeting/language selectors below 1150px
    readonly property bool iconOnlyHeader: Window.width > 0 && Window.width < 1120
    readonly property bool compactHeader: Window.width > 0 && Window.width < 1460
    readonly property bool veryCompactHeader: Window.width > 0 && Window.width < 1150
    signal settingsRequested()

    function takeLive() {
        if (MediaFlowBackend && MediaFlowBackend.broadcastEngine) {
            MediaFlowBackend.broadcastEngine.takeLive()
        }
    }

    function cutLive() {
        if (MediaFlowBackend && MediaFlowBackend.broadcastEngine) {
            MediaFlowBackend.broadcastEngine.cutLive()
        }
    }

    function requestZoomBroadcast() {
        if (!MediaFlowBackend)
            return

        if (MediaFlowBackend.vcamEnabled || MediaFlowBackend.hasVirtualCameraDriver()) {
            MediaFlowBackend.toggleZoomBroadcast()
        } else {
            vcamWarningDialog.open()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        ThemeBackdrop { anchors.fill: parent }
    }

    // Global operator shortcuts -- a Shortcut item attaches to the nearest
    // Window ancestor automatically, so these fire regardless of which
    // control currently has focus. Reuse the same guarded wrapper functions
    // the header buttons call (requestZoomBroadcast's driver-check/warning
    // dialog in particular must not be bypassed). Key sequences are bound to
    // MediaFlowBackend.shortcutKeys rather than hardcoded, so rebinding one
    // in Settings (SHORTCUTS section) takes effect immediately -- an empty
    // string just means "unbound" (Shortcut accepts that as a no-op).
    function keyFor(action) {
        const keys = (MediaFlowBackend || {}).shortcutKeys
        return keys ? (keys[action] || "") : ""
    }
    function keyHint(action) {
        const k = root.keyFor(action)
        return k ? ("  (" + k + ")") : ""
    }
    Shortcut { sequence: root.keyFor("cut"); onActivated: root.cutLive() }
    Shortcut { sequence: root.keyFor("take"); onActivated: root.takeLive() }
    Shortcut {
        sequence: root.keyFor("pauseProgram")
        onActivated: {
            if (MediaFlowBackend && MediaFlowBackend.broadcastEngine)
                MediaFlowBackend.broadcastEngine.toggleProgramPause()
        }
    }
    Shortcut { sequence: root.keyFor("goLive"); onActivated: (MediaFlowBackend || {}).toggleMeetingLive() }
    Shortcut { sequence: root.keyFor("broadcastZoom"); onActivated: root.requestZoomBroadcast() }
    Shortcut {
        sequence: root.keyFor("webcamToggle")
        onActivated: { if (MediaFlowBackend) MediaFlowBackend.webcamFallbackEnabled = !MediaFlowBackend.webcamFallbackEnabled }
    }
    Shortcut { sequence: root.keyFor("extendFeed"); onActivated: (MediaFlowBackend || {}).toggleAudienceWindow() }

    ColumnLayout {
        anchors.fill: parent
        // Without a bottom margin, the DOCK row (now able to grow much
        // taller since the 50/50 split with MONITOR) extends all the way to
        // the window's own bottom edge, leaving Background Music's transport
        // buttons with no breathing room above the footer bar -- they end up
        // looking crowded/"buried" right against it.
        anchors.bottomMargin: Theme.space3
        spacing: 0

        // --- TOP BAR ---
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 64
            color: Theme.panelBgDark
            border.color: Theme.panelBorder
            radius: Theme.radiusXl
            antialiasing: true

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.space3
                anchors.rightMargin: Theme.space3
                spacing: Theme.space2

                // 1. BRANDING
                RowLayout {
                    spacing: Theme.space3
                    Rectangle {
                        width: 36; height: 36; radius: Theme.radiusSm; color: Theme.accentBlue
                        Rectangle {
                            anchors.fill: parent; radius: parent.radius
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#26FFFFFF" }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }
                        Label {
                            anchors.centerIn: parent; text: "MF"; color: "white"
                            font.bold: true; font.pixelSize: Theme.textMd; font.letterSpacing: 1
                        }
                    }
                    Column {
                        spacing: -2
                        Label { text: "MediaFlow"; color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textMd }
                        Label {
                            text: "BROADCAST SUITE"; color: Theme.accentBlue; font.bold: true; font.pixelSize: 9; font.letterSpacing: 1.5
                            visible: !root.veryCompactHeader
                        }
                    }
                }

                // 1b. SETTINGS
                Rectangle {
                    Layout.preferredHeight: 36; Layout.preferredWidth: 36; radius: Theme.radius
                    color: settingsMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised
                    border.color: Theme.panelBorder
                    BroadcastIcon { anchors.centerIn: parent; name: "settings"; iconSize: 15; color: Theme.textPrimary }
                    MouseArea {
                        id: settingsMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.settingsRequested()
                    }
                    ToolTip.visible: settingsMa.containsMouse
                    ToolTip.delay: 500
                    ToolTip.text: "Settings — displays, background music folder, languages"
                }

                // 1c. REFRESH WORKBOOK
                Rectangle {
                    Layout.preferredHeight: 36; Layout.preferredWidth: 36; radius: Theme.radius
                    color: refreshMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised
                    border.color: Theme.panelBorder
                    BroadcastIcon { anchors.centerIn: parent; name: "refresh"; iconSize: 15; color: Theme.textPrimary }
                    MouseArea {
                        id: refreshMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: (MediaFlowBackend || {}).refreshWorkbook()
                    }
                    ToolTip.visible: refreshMa.containsMouse
                    ToolTip.delay: 500
                    ToolTip.text: "Refresh weekly workbook — " + ((MediaFlowBackend || {}).workbookStatus || "not checked yet")
                }

                // 1d. MEETING WEEK PICKER
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: root.veryCompactHeader ? 84 : 186
                    Layout.minimumWidth: root.veryCompactHeader ? 84 : 148
                    radius: Theme.radius; color: Theme.surfaceRaised; border.color: Theme.panelBorder
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 4; spacing: 4
                        DarkComboBox {
                            id: weekCombo
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            textRole: "label"
                            textLeftPadding: 8
                            minPopupWidth: 220
                            property string loadedMonthKey: ""
                            model: ListModel { id: weekModel }

                            function currentMonthKey() {
                                const now = new Date()
                                return now.getFullYear() + "-" + (now.getMonth() + 1)
                            }

                            function reload() {
                                weekModel.clear()
                                weekModel.append({label: "Current Week (Auto)", iso: ""})
                                const weeks = (MediaFlowBackend || {}).availableWorkbookWeeks ? MediaFlowBackend.availableWorkbookWeeks() : []
                                for (let i = 0; i < weeks.length; i++)
                                    weekModel.append(weeks[i])
                                currentIndex = 0
                                loadedMonthKey = currentMonthKey()
                            }

                            Component.onCompleted: reload()

                            Timer {
                                interval: 60 * 60 * 1000
                                repeat: true
                                running: true
                                onTriggered: {
                                    if (weekCombo.loadedMonthKey !== weekCombo.currentMonthKey()) {
                                        weekCombo.reload()
                                        if (MediaFlowBackend)
                                            MediaFlowBackend.selectWorkbookWeek("")
                                    }
                                }
                            }

                            onActivated: (index) => {
                                if (MediaFlowBackend) MediaFlowBackend.selectWorkbookWeek(weekModel.get(index).iso)
                            }
                        }
                    }
                    ToolTip.visible: weekMa.containsMouse
                    ToolTip.delay: 500
                    ToolTip.text: "Switch which week's meeting media is loaded"
                    MouseArea { id: weekMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                }

                // 2. MEETING TYPE SELECTOR
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: root.veryCompactHeader ? 80 : 166
                    Layout.minimumWidth: root.veryCompactHeader ? 80 : 124
                    radius: Theme.radius; color: Theme.surfaceRaised; border.color: Theme.panelBorder
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 4; spacing: 0
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: Theme.radiusSm
                            color: (MediaFlowBackend || {}).meetingType === "midweek" ? Theme.meetingAccent("midweek") : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                            Label {
                                anchors.fill: parent; anchors.margins: 2
                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: root.veryCompactHeader ? "MW" : "MIDWEEK"
                                color: (MediaFlowBackend || {}).meetingType === "midweek" ? "white" : Theme.textSecondary; font.pixelSize: Theme.textXs; font.bold: true
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: (MediaFlowBackend || {}).setMeetingTypeStr("midweek") }
                        }
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: Theme.radiusSm
                            color: (MediaFlowBackend || {}).meetingType === "weekend" ? Theme.meetingAccent("weekend") : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                            Label {
                                anchors.fill: parent; anchors.margins: 2
                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: root.veryCompactHeader ? "WE" : "WEEKEND"
                                color: (MediaFlowBackend || {}).meetingType === "weekend" ? "white" : Theme.textSecondary; font.pixelSize: Theme.textXs; font.bold: true
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: (MediaFlowBackend || {}).setMeetingTypeStr("weekend") }
                        }
                    }
                }

                // 3. LANGUAGE SELECTOR
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: root.veryCompactHeader ? 70 : 132
                    Layout.minimumWidth: root.veryCompactHeader ? 70 : 100
                    radius: Theme.radius; color: Theme.surfaceRaised; border.color: Theme.panelBorder
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 4; spacing: 4
                        BroadcastIcon { name: "globe"; iconSize: 13; Layout.leftMargin: 8; opacity: 0.7; color: Theme.textPrimary }
                        DarkComboBox {
                            id: langCombo
                            property bool syncingFromBackend: false
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            textRole: "name"
                            textLeftPadding: 4
                            minPopupWidth: 165
                            model: (MediaFlowBackend || {}).getSupportedLanguages() || []
                            Component.onCompleted: syncFromBackend()

                            function indexOfLanguage(code) {
                                let current = (code || "E").toUpperCase()
                                for (let i = 0; i < model.length; i++) {
                                    if ((model[i].code || "").toUpperCase() === current) return i
                                }
                                return 0;
                            }

                            function syncFromBackend() {
                                syncingFromBackend = true
                                currentIndex = indexOfLanguage((MediaFlowBackend || {}).currentLanguageCode || "E")
                                syncingFromBackend = false
                            }

                            onActivated: (index) => {
                                if (MediaFlowBackend && model[index]) {
                                    MediaFlowBackend.setCurrentLanguageCode(model[index].code)
                                }
                            }

                            // getSupportedLanguages() is a plain invokable snapshot,
                            // not a bindable property, so the model won't refresh on
                            // its own when a custom language is added/removed in
                            // Settings -- re-fetch explicitly on that signal instead.
                            Connections {
                                target: MediaFlowBackend || null
                                function onLanguagesChanged() {
                                    langCombo.model = MediaFlowBackend.getSupportedLanguages()
                                    langCombo.syncFromBackend()
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // 4. ROOM AUDIO (the audience window's volume/mute — the single audio channel out of the PC)
                Rectangle {
                    Layout.preferredHeight: 36; Layout.preferredWidth: 132; Layout.minimumWidth: 106; radius: Theme.radius; color: Theme.surfaceRaised; border.color: Theme.panelBorder
                    RowLayout {
                        anchors.centerIn: parent; spacing: Theme.space2
                        BroadcastIcon {
                            name: (MediaFlowBackend || {}).mixerMuted ? "mute" : "speaker"
                            iconSize: 13; opacity: (MediaFlowBackend || {}).mixerMuted ? 1.0 : 0.7
                            color: (MediaFlowBackend || {}).mixerMuted ? Theme.accentRed : Theme.textPrimary
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                onClicked: (MediaFlowBackend || {}).setMixerMuted(!(MediaFlowBackend || {}).mixerMuted)
                            }
                        }

                        Label {
                            text: "−"; color: Theme.textSecondary; font.bold: true; font.pixelSize: 16
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                                onClicked: (MediaFlowBackend || {}).setMasterVolume((MediaFlowBackend || {}).masterVolume - 5)
                            }
                        }

                        Label {
                            text: (MediaFlowBackend || {}).masterVolume + "%"
                            color: Theme.accentBlue; font.pixelSize: Theme.textXs; font.bold: true; Layout.preferredWidth: 34; horizontalAlignment: Text.AlignHCenter
                            font.features: { "tnum": 1 }
                        }

                        Label {
                            text: "+"; color: Theme.textSecondary; font.bold: true; font.pixelSize: 16
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                                onClicked: (MediaFlowBackend || {}).setMasterVolume((MediaFlowBackend || {}).masterVolume + 5)
                            }
                        }
                    }
                }

                // 5. SYSTEM STATUS — only real, live-checked state; no decorative fake
                // indicators. Just the dot + a tooltip, not a permanent text label --
                // the header has no room to spare for status text that isn't actionable.
                RowLayout {
                    spacing: Theme.space2
                    Rectangle {
                        width: 6; height: 6; radius: 3
                        color: (MediaFlowBackend || {}).hasSecondaryScreen ? Theme.accentEmerald : Theme.textFaint
                        ToolTip.visible: statusMa.containsMouse
                        ToolTip.delay: 400
                        ToolTip.text: (MediaFlowBackend || {}).hasSecondaryScreen ? "Second display connected" : "No second display connected"
                        MouseArea { id: statusMa; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true }
                    }
                    Rectangle { Layout.leftMargin: Theme.space2; width: 1; height: 16; color: Theme.panelBorder }
                }

                // 6. LIVE & BROADCAST
                RowLayout {
                    spacing: Theme.space2

                    // 6a. GO LIVE / MEETING LIVE
                    Rectangle {
                        id: goLiveBtn
                        Layout.preferredHeight: 36
                        Layout.preferredWidth: root.iconOnlyHeader ? 42 : (root.compactHeader ? 86 : 132)
                        Layout.minimumWidth: root.iconOnlyHeader ? 42 : 80
                        radius: Theme.radius
                        property bool isLive: (MediaFlowBackend || {}).isMeetingLive === true
                        color: isLive
                            ? (Theme.isLiquidGlass ? Qt.rgba(0.94, 0.16, 0.20, 0.32) : "#2A1115")
                            : (Theme.isLiquidGlass ? Qt.rgba(0.94, 0.25, 0.28, 0.14)
                                                   : (goLiveMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised))
                        border.color: isLive ? Theme.accentRed
                            : (Theme.isLiquidGlass ? "#66EF4444"
                                                   : (goLiveMa.containsMouse ? Theme.panelBorderStrong : Theme.panelBorder))
                        border.width: isLive ? 1.5 : 1
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }
                        scale: goLiveMa.pressed ? 0.97 : 1.0
                        Behavior on scale { SpringAnimation { spring: 5; damping: 0.6 } }
                        ToolTip.visible: goLiveMa.containsMouse
                        ToolTip.delay: 400
                        ToolTip.text: (isLive ? "Meeting live — click to end session" : "Go live — start meeting broadcast session") + root.keyHint("goLive")

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: Theme.space2

                            BroadcastIcon {
                                name: "broadcast"
                                iconSize: 15
                                color: goLiveBtn.isLive ? Theme.accentRed : (goLiveMa.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                            }

                            Rectangle {
                                visible: goLiveBtn.isLive
                                width: 6; height: 6; radius: 3
                                color: Theme.accentRed
                                SequentialAnimation on opacity {
                                    running: goLiveBtn.isLive; loops: Animation.Infinite
                                    NumberAnimation { to: 0.25; duration: 600 }
                                    NumberAnimation { to: 1.0; duration: 600 }
                                }
                            }

                            Label {
                                visible: !root.iconOnlyHeader
                                text: goLiveBtn.isLive ? (root.compactHeader ? "LIVE" : "MEETING LIVE") : (root.compactHeader ? "LIVE" : "GO LIVE")
                                color: goLiveBtn.isLive ? Theme.accentRed : Theme.textPrimary
                                font.pixelSize: Theme.textXs; font.bold: true
                            }

                            Rectangle {
                                visible: !root.compactHeader
                                width: 16; height: 16; radius: Theme.radiusSm
                                color: goLiveBtn.isLive ? "#33EF4444" : "#22FFFFFF"
                                border.color: goLiveBtn.isLive ? "#66EF4444" : "#33FFFFFF"; border.width: 1
                                Label {
                                    anchors.centerIn: parent
                                    text: root.keyFor("goLive") || "G"
                                    color: goLiveBtn.isLive ? Theme.accentRed : Theme.textSecondary
                                    font.pixelSize: 8; font.bold: true; font.family: "JetBrains Mono"
                                }
                            }
                        }

                        MouseArea {
                            id: goLiveMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (MediaFlowBackend || {}).toggleMeetingLive()
                        }
                    }

                    // 6b. BROADCAST TO ZOOM (Virtual Camera Pipeline)
                    Rectangle {
                        id: zoomBtn
                        Layout.preferredHeight: 36
                        Layout.preferredWidth: root.iconOnlyHeader ? 42 : (root.compactHeader ? 88 : 180)
                        Layout.minimumWidth: root.iconOnlyHeader ? 42 : 82
                        radius: Theme.radius
                        property bool isZoomActive: (MediaFlowBackend || {}).vcamEnabled === true
                        color: isZoomActive
                            ? (Theme.isLiquidGlass ? Qt.rgba(0.15, 0.45, 0.95, 0.34) : "#152E58")
                            : (Theme.isLiquidGlass ? Qt.rgba(0.15, 0.45, 0.95, 0.14)
                                                   : (zoomMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised))
                        border.color: isZoomActive ? "#3B82F6"
                            : (Theme.isLiquidGlass ? "#663B82F6"
                                                   : (zoomMa.containsMouse ? Theme.panelBorderStrong : Theme.panelBorder))
                        border.width: isZoomActive ? 1.5 : 1
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }
                        scale: zoomMa.pressed ? 0.97 : 1.0
                        Behavior on scale { SpringAnimation { spring: 5; damping: 0.6 } }
                        ToolTip.visible: zoomMa.containsMouse
                        ToolTip.delay: 400
                        ToolTip.text: (isZoomActive
                            ? "Broadcasting to Zoom (OBS Virtual Camera) — click to stop sending video"
                            : "Broadcast to Zoom: Feeds Program output into Zoom via OBS Virtual Camera. Room audio stays on hall speakers.") + root.keyHint("broadcastZoom")

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: Theme.space2

                            BroadcastIcon {
                                name: "zoom"
                                iconSize: 15
                                color: zoomBtn.isZoomActive ? "#60A5FA" : (zoomMa.containsMouse ? Theme.textPrimary : "#38BDF8")
                            }

                            Rectangle {
                                visible: zoomBtn.isZoomActive
                                width: 6; height: 6; radius: 3
                                color: "#60A5FA"
                                SequentialAnimation on opacity {
                                    running: zoomBtn.isZoomActive; loops: Animation.Infinite
                                    NumberAnimation { to: 0.3; duration: 700 }
                                    NumberAnimation { to: 1.0; duration: 700 }
                                }
                            }

                            Label {
                                visible: !root.iconOnlyHeader
                                text: zoomBtn.isZoomActive ? (root.compactHeader ? "ZOOM" : "BROADCASTING") : (root.compactHeader ? "ZOOM" : "BROADCAST TO ZOOM")
                                color: zoomBtn.isZoomActive ? "white" : Theme.textPrimary
                                font.pixelSize: Theme.textXs; font.bold: true
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                visible: !root.compactHeader
                                width: 16; height: 16; radius: Theme.radiusSm
                                color: zoomBtn.isZoomActive ? "#333B82F6" : "#22FFFFFF"
                                border.color: zoomBtn.isZoomActive ? "#663B82F6" : "#33FFFFFF"; border.width: 1
                                Label {
                                    anchors.centerIn: parent
                                    text: root.keyFor("broadcastZoom") || "Z"
                                    color: zoomBtn.isZoomActive ? "white" : Theme.textSecondary
                                    font.pixelSize: 8; font.bold: true; font.family: "JetBrains Mono"
                                }
                            }
                        }

                        MouseArea {
                            id: zoomMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: requestZoomBroadcast()
                        }
                    }

                    // 6c. WEBCAM FALLBACK (Controls hall podium camera display on Zoom when Program is idle)
                    Rectangle {
                        id: webcamBtn
                        Layout.preferredHeight: 36
                        Layout.preferredWidth: root.iconOnlyHeader ? 42 : (root.compactHeader ? 92 : 115)
                        Layout.minimumWidth: root.iconOnlyHeader ? 42 : 78
                        radius: Theme.radius
                        property bool camEnabled: (MediaFlowBackend || {}).webcamFallbackEnabled !== false
                        color: !camEnabled
                            ? (Theme.isLiquidGlass ? Qt.rgba(0.94, 0.16, 0.20, 0.28) : "#251214")
                            : (webcamMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised)
                        border.color: !camEnabled ? Theme.accentRed
                            : (webcamMa.containsMouse ? Theme.panelBorderStrong : Theme.panelBorder)
                        border.width: !camEnabled ? 1.5 : 1
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }
                        scale: webcamMa.pressed ? 0.97 : 1.0
                        Behavior on scale { SpringAnimation { spring: 5; damping: 0.6 } }
                        ToolTip.visible: webcamMa.containsMouse
                        ToolTip.delay: 400
                        ToolTip.text: (camEnabled
                            ? "Webcam shows on Zoom whenever Program is idle. Click to use the Extended Feed background instead."
                            : "Webcam is forced OFF — Zoom uses the Extended Feed background when Program is idle. Click to enable.") + root.keyHint("webcamToggle")

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: Theme.space2

                            BroadcastIcon {
                                name: webcamBtn.camEnabled ? "webcam" : "webcam-off"
                                iconSize: 15
                                color: webcamBtn.camEnabled ? (webcamMa.containsMouse ? Theme.textPrimary : "#10B981") : Theme.accentRed
                            }

                            Label {
                                visible: !root.iconOnlyHeader
                                text: webcamBtn.camEnabled ? "WEBCAM" : "CAM OFF"
                                color: webcamBtn.camEnabled ? Theme.textPrimary : Theme.accentRed
                                font.pixelSize: Theme.textXs; font.bold: true
                            }

                            Rectangle {
                                visible: !root.compactHeader
                                width: 16; height: 16; radius: Theme.radiusSm
                                color: !webcamBtn.camEnabled ? "#33EF4444" : "#22FFFFFF"
                                border.color: !webcamBtn.camEnabled ? "#66EF4444" : "#33FFFFFF"; border.width: 1
                                Label {
                                    anchors.centerIn: parent
                                    text: root.keyFor("webcamToggle") || "W"
                                    color: !webcamBtn.camEnabled ? Theme.accentRed : Theme.textSecondary
                                    font.pixelSize: 8; font.bold: true; font.family: "JetBrains Mono"
                                }
                            }
                        }

                        MouseArea {
                            id: webcamMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (MediaFlowBackend)
                                    MediaFlowBackend.webcamFallbackEnabled = !MediaFlowBackend.webcamFallbackEnabled
                            }
                        }
                    }

                    // 6d. AUDIENCE DISPLAY / EXTEND FEED (Hall projector / secondary monitor output)
                    Rectangle {
                        id: audienceBtn
                        Layout.preferredHeight: 36
                        Layout.preferredWidth: root.iconOnlyHeader ? 42 : (root.compactHeader ? 98 : 145)
                        Layout.minimumWidth: root.iconOnlyHeader ? 42 : 88
                        radius: Theme.radius
                        property bool isExtended: (MediaFlowBackend || {}).feedExtended === true
                        color: isExtended
                            ? (Theme.isLiquidGlass ? Qt.rgba(0.15, 0.45, 0.95, 0.34) : Theme.accentBlue)
                            : (Theme.isLiquidGlass ? Qt.rgba(0.15, 0.45, 0.95, 0.14)
                                                   : (extMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised))
                        border.color: isExtended ? "#60A5FA"
                            : (extMa.containsMouse ? Theme.panelBorderStrong : Theme.panelBorder)
                        border.width: isExtended ? 1.5 : 1
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                        Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }
                        scale: extMa.pressed ? 0.97 : 1.0
                        Behavior on scale { SpringAnimation { spring: 5; damping: 0.6 } }
                        ToolTip.visible: extMa.containsMouse
                        ToolTip.delay: 400
                        ToolTip.text: (isExtended
                            ? "Audience Display is ACTIVE on secondary screen/projector — click to close"
                            : "Audience Display — extend Program feed to secondary screen or hall projector") + root.keyHint("extendFeed")

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: Theme.space2

                            BroadcastIcon {
                                name: "projector"
                                iconSize: 15
                                color: audienceBtn.isExtended ? "white" : (extMa.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                            }

                            Label {
                                visible: !root.iconOnlyHeader
                                text: audienceBtn.isExtended ? (root.compactHeader ? "DISPLAY ON" : "FEED ACTIVE") : (root.compactHeader ? "AUDIENCE" : "EXTEND FEED")
                                color: audienceBtn.isExtended ? "white" : Theme.textPrimary
                                font.pixelSize: Theme.textXs; font.bold: true
                            }

                            Rectangle {
                                visible: !root.compactHeader
                                width: 16; height: 16; radius: Theme.radiusSm
                                color: audienceBtn.isExtended ? "#33FFFFFF" : "#22FFFFFF"
                                border.color: audienceBtn.isExtended ? "#55FFFFFF" : "#33FFFFFF"; border.width: 1
                                Label {
                                    anchors.centerIn: parent
                                    text: root.keyFor("extendFeed") || "F"
                                    color: "white"
                                    font.pixelSize: 8; font.bold: true; font.family: "JetBrains Mono"
                                }
                            }
                        }

                        MouseArea {
                            id: extMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (MediaFlowBackend)
                                    MediaFlowBackend.toggleAudienceWindow()
                            }
                        }
                    }
                }
            }
        }

        // --- MONITOR SECTION ---
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: Theme.space5
            Layout.rightMargin: Theme.space5
            Layout.topMargin: Theme.space3
            Layout.bottomMargin: Theme.space3
            Layout.preferredHeight: (parent.height - 64) / 2
            Layout.minimumHeight: 160
            spacing: Theme.space5

            MonitorView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: "PREVIEW"
                showTransitions: true
                acceptsFolderDrop: true
                asset: (MediaFlowBackend || {}).broadcastEngine ? MediaFlowBackend.broadcastEngine.previewAsset : null
                onTakeClicked: { if (MediaFlowBackend && MediaFlowBackend.broadcastEngine) MediaFlowBackend.broadcastEngine.takeLive() }
                onCutClicked: { if (MediaFlowBackend && MediaFlowBackend.broadcastEngine) MediaFlowBackend.broadcastEngine.cutLive() }
            }

            MonitorView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: "LIVE"
                isLive: true
                acceptsFolderDrop: true
                asset: (MediaFlowBackend || {}).broadcastEngine ? MediaFlowBackend.broadcastEngine.programAsset : null
                cameraDevice: (MediaFlowBackend || {}).programCameraDevice
            }
        }

        // --- DOCK ---
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            // Mirrors the MONITOR row's preferredHeight binding exactly --
            // same "half of what's left" expression -- so the two split the
            // window evenly instead of one dominating. minimumHeight is
            // content-driven, not arbitrary: the Timer+BGM column below
            // needs TimerPanel's own 228px floor + BackgroundMusicPanel's
            // own 180px floor + spacing/margins (~460px total) to render
            // without its transport controls getting clipped -- a smaller
            // floor here (200px, tried previously) let DOCK get squeezed
            // well below what its own children need on smaller screens.
            Layout.preferredHeight: (parent.height - 64) / 2
            Layout.minimumHeight: 480
            color: "transparent"
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: Theme.panelBorder }

            RowLayout {
                anchors.fill: parent
                anchors.margins: Theme.space5
                spacing: Theme.space5

                // MEDIA SOURCE
                MediaSourcePanel {
                    id: mediaSourcePanel
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 350
                    Layout.minimumWidth: 260
                    Rectangle {
                        anchors.fill: parent; z: -1; color: Theme.panelBgDark; radius: Theme.radiusXl; border.color: Theme.panelBorder
                    }
                }

                // SEQUENCE
                DockPanel {
                    id: sequencePanel
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.preferredWidth: 400
                    Layout.minimumWidth: 280
                    accentColor: Theme.meetingAccent((MediaFlowBackend || {}).meetingType)
                    title: "SEQUENCE"

                    headerTrailing: RowLayout {
                        spacing: Theme.space2
                        Rectangle {
                            implicitWidth: segCountLbl.implicitWidth + 16
                            implicitHeight: 24
                            radius: Theme.radiusSm
                            color: Theme.surfaceRaised
                            border.color: Theme.panelBorder
                            Label {
                                id: segCountLbl
                                anchors.centerIn: parent
                                text: sList.count + " SEGMENTS"
                                font.pixelSize: Theme.textXs; color: Theme.textSecondary; font.bold: true
                            }
                        }
                        PillButton {
                            text: "CLEAR ALL"; accentColor: Theme.accentRed; implicitHeight: 24; implicitWidth: 78; font.pixelSize: 9
                            onClicked: clearDialog.open()
                        }
                    }

                    content: ListView {
                        id: sList
                        anchors.fill: parent
                        spacing: Theme.space3; clip: true
                        property int elapsedTick: 0
                        function elapsedLabel(startedAt) {
                            const totalSeconds = Math.max(0, Math.floor((Date.now() - startedAt) / 1000))
                            const minutes = Math.floor(totalSeconds / 60)
                            const seconds = totalSeconds % 60
                            return minutes + ":" + String(seconds).padStart(2, "0")
                        }
                        Timer {
                            interval: 1000
                            repeat: true
                            running: !!(sList.model && sList.model.onAirSinceMs > 0)
                            onTriggered: sList.elapsedTick++
                        }
                        // Without this, the viewport can come to rest at any
                        // fractional scroll offset -- its top edge slicing
                        // straight through the middle of a row instead of
                        // stopping at a row boundary (confirmed live: a
                        // segment's header text rendered with its top half
                        // cut off after scrolling).
                        snapMode: ListView.SnapToItem
                        model: (MediaFlowBackend || {}).meetingSchedule
                        ScrollBar.vertical: SlimScrollBar { }
                        header: Item {
                            width: sList.width
                            height: 38
                            Rectangle {
                                anchors.fill: parent
                                anchors.bottomMargin: 4
                                radius: Theme.radiusSm
                                color: Theme.panelBgDark
                                border.color: Theme.panelBorder
                                Label {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: Text.AlignVCenter
                                    text: {
                                        const tick = sList.elapsedTick
                                        const schedule = sList.model
                                        if (schedule && schedule.onAirTitle) {
                                            return "ON AIR: " + schedule.onAirTitle + "  ·  "
                                                + sList.elapsedLabel(schedule.onAirSinceMs)
                                                + "   NEXT: " + (schedule.nextCueTitle || "ALL COMPLETE")
                                        }
                                        return "NEXT CUE: "
                                            + ((schedule && schedule.nextCueTitle) || "ALL CUES COMPLETE")
                                    }
                                    color: Theme.textSecondary
                                    font.pixelSize: Theme.textXs
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        delegate: Item {
                            id: segmentDelegate
                            width: sList.width
                            height: isSelected ? 160 : 110
                            property bool isSelected: (MediaFlowBackend || {}).selectedSegmentId === model.id
                            // Captured here because the nested Repeater below has its own
                            // "model" (associatedMediaIds), which shadows this segment's model.id.
                            property string segmentId: model.id
                            readonly property color accent: Theme.meetingAccent((MediaFlowBackend || {}).meetingType)

                            // Critically-damped spring, not a fixed-duration curve — clicking
                            // another segment mid-animation redirects smoothly instead of
                            // restarting or jumping. Critical damping for spring:3 (mass
                            // defaults to 1.0) is 2*sqrt(3) ≈ 3.46 -- the previous 0.6 was
                            // heavily underdamped, overshooting past 110/160 before settling
                            // instead of actually being critically damped as this comment claims.
                            Behavior on height { SpringAnimation { spring: 3; damping: 3.46 } }

                            Rectangle {
                                anchors.fill: parent; anchors.margins: 4
                                radius: Theme.radiusLg; color: isSelected ? Qt.rgba(accent.r, accent.g, accent.b, 0.05) : Theme.panelBgDark
                                border.color: isSelected ? accent : Theme.panelBorder
                                border.width: isSelected ? 2 : 1
                                Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

                                // Selection Glow
                                Rectangle {
                                    anchors.fill: parent; anchors.margins: -2
                                    radius: Theme.radiusLg + 2; color: "transparent"; border.color: segmentDelegate.accent; border.width: 1
                                    opacity: isSelected ? 0.3 : 0
                                }

                                // Left status rail / accent marker
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 4
                                    width: 3
                                    radius: 1.5
                                    color: isSelected ? segmentDelegate.accent : (model.isLive ? Theme.accentRed : "transparent")
                                }

                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: Theme.space4; spacing: Theme.space2

                                    // Time Row
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label {
                                            text: model.time
                                            color: isSelected ? Qt.lighter(segmentDelegate.accent, 1.3) : Theme.textFaint
                                            font.pixelSize: Theme.textSm; font.bold: true
                                        }
                                        Label {
                                            visible: model.durationMinutes > 0
                                            text: model.durationMinutes + " MIN"
                                            color: Theme.textDim; font.pixelSize: Theme.textXs; font.bold: true
                                        }
                                        Label {
                                            visible: model.id === "w2" && model.talkOutlineNumber > 0
                                            text: "• PUBLIC TALK"
                                            color: Theme.accentAmber
                                            font.pixelSize: Theme.textXs; font.bold: true
                                        }
                                        Rectangle {
                                            implicitWidth: cueStateLabel.implicitWidth + 14
                                            height: 18
                                            radius: 9
                                            color: model.isLive ? "#2A1115"
                                                : model.cueComplete ? "#123225"
                                                : model.cueReady ? "#152E58" : Theme.surfaceRaised
                                            border.color: model.isLive ? Theme.accentRed
                                                : model.cueComplete ? Theme.accentEmerald
                                                : model.cueReady ? Theme.accentBlue : Theme.panelBorder
                                            Label {
                                                id: cueStateLabel
                                                anchors.centerIn: parent
                                                text: model.isLive ? "ON AIR"
                                                    : model.cueComplete ? "COMPLETE"
                                                    : model.cueReady ? "READY" : "NOT READY"
                                                color: model.isLive ? Theme.accentRed
                                                    : model.cueComplete ? Theme.accentEmerald
                                                    : model.cueReady ? Theme.accentBlue : Theme.textDim
                                                font.pixelSize: 8
                                                font.bold: true
                                            }
                                            ToolTip.visible: cueStateMouse.containsMouse
                                            ToolTip.text: "Click to cycle: Not ready → Ready → Complete"
                                            MouseArea {
                                                id: cueStateMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    const nextState = model.cueComplete ? "pending"
                                                        : model.cueReady ? "complete" : "ready"
                                                    if (MediaFlowBackend)
                                                        MediaFlowBackend.setSegmentCueState(model.id, nextState)
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        BroadcastIcon {
                                            visible: model.isLive; name: "activity"; color: Theme.accentRed; iconSize: 13
                                        }
                                    }

                                    // Title (Editable for Additional Part only)
                                    TextField {
                                        id: titleEdit
                                        text: model.title.toUpperCase()
                                        Layout.fillWidth: true
                                        color: Theme.textPrimary
                                        font.pixelSize: Theme.textMd; font.bold: true
                                        background: Rectangle { color: "transparent" }
                                        padding: 0; leftPadding: 0
                                        readOnly: model.id !== "m12"
                                        selectByMouse: !readOnly

                                        onEditingFinished: {
                                            if (MediaFlowBackend && MediaFlowBackend.meetingSchedule) {
                                                MediaFlowBackend.meetingSchedule.updateSegmentTitle(model.id, text.toUpperCase())
                                            }
                                            focus = false
                                        }
                                    }

                                    // Song Selector
                                    RowLayout {
                                        Layout.fillWidth: true
                                        visible: model.type === "song" && isSelected
                                        spacing: Theme.space3

                                        Rectangle {
                                            width: 100; height: 32; radius: Theme.radiusSm; color: Theme.surfaceHover; border.color: Theme.panelBorderStrong
                                            TextInput {
                                                id: songInput
                                                anchors.centerIn: parent; width: parent.width - 16
                                                color: Theme.textPrimary; font.pixelSize: Theme.textMd; font.bold: true; horizontalAlignment: TextInput.AlignHCenter
                                                inputMethodHints: Qt.ImhDigitsOnly

                                                function submitSong() {
                                                    if (MediaFlowBackend && text !== "") {
                                                        MediaFlowBackend.findAndStageSong(parseInt(text), MediaFlowBackend.currentLanguageCode || "E", model.id)
                                                    }
                                                    focus = false
                                                }

                                                Text {
                                                    text: "Song #"
                                                    anchors.centerIn: parent
                                                    color: Theme.textFaint
                                                    visible: songInput.text === "" && !songInput.activeFocus
                                                    font: songInput.font
                                                }

                                                onAccepted: submitSong()
                                            }
                                        }

                                        Rectangle {
                                            width: 32; height: 32; radius: Theme.radiusSm; color: Theme.accentBlue
                                            BroadcastIcon { anchors.centerIn: parent; name: "check"; color: "white"; iconSize: 14 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: songInput.submitSong()
                                            }
                                        }

                                        Label {
                                            text: (typeof associatedMediaIds !== "undefined" && associatedMediaIds && associatedMediaIds.length > 0) ? "LINKED" : "UNLINKED"
                                            font.pixelSize: Theme.textXs; font.bold: true
                                            color: (typeof associatedMediaIds !== "undefined" && associatedMediaIds && associatedMediaIds.length > 0) ? Theme.accentEmerald : Theme.textFaint
                                            font.letterSpacing: 1
                                        }
                                    }

                                    // Public Talk Outline Selector (w2)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        visible: model.id === "w2" && isSelected
                                        spacing: Theme.space3

                                        Rectangle {
                                            width: 100; height: 32; radius: Theme.radiusSm; color: Theme.surfaceHover; border.color: Theme.panelBorderStrong
                                            TextInput {
                                                id: talkInput
                                                anchors.centerIn: parent; width: parent.width - 16
                                                color: Theme.textPrimary; font.pixelSize: Theme.textMd; font.bold: true; horizontalAlignment: TextInput.AlignHCenter
                                                inputMethodHints: Qt.ImhDigitsOnly
                                                validator: IntValidator { bottom: 1; top: 999 }
                                                text: (model.talkOutlineNumber && model.talkOutlineNumber > 0) ? model.talkOutlineNumber : ""

                                                function submitTalk() {
                                                    if (MediaFlowBackend) {
                                                        var num = parseInt(text)
                                                        if (!isNaN(num) && num > 0) {
                                                            MediaFlowBackend.lookupPublicTalk(num)
                                                        } else {
                                                            MediaFlowBackend.lookupPublicTalk(0)
                                                        }
                                                    }
                                                    focus = false
                                                }

                                                Text {
                                                    text: "Talk #"
                                                    anchors.centerIn: parent
                                                    color: Theme.textFaint
                                                    visible: talkInput.text === "" && !talkInput.activeFocus
                                                    font: talkInput.font
                                                }

                                                onAccepted: submitTalk()
                                            }
                                        }

                                        Rectangle {
                                            width: 32; height: 32; radius: Theme.radiusSm; color: Theme.accentBlue
                                            BroadcastIcon { anchors.centerIn: parent; name: "check"; color: "white"; iconSize: 14 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: talkInput.submitTalk()
                                            }
                                        }

                                        Label {
                                            text: (typeof associatedMediaIds !== "undefined" && associatedMediaIds && associatedMediaIds.length > 0)
                                                  ? associatedMediaIds.length + " MEDIA"
                                                  : ((model.talkOutlineNumber && model.talkOutlineNumber > 0) ? "NO MEDIA" : "UNSET")
                                            font.pixelSize: Theme.textXs; font.bold: true
                                            color: (typeof associatedMediaIds !== "undefined" && associatedMediaIds && associatedMediaIds.length > 0)
                                                   ? Theme.accentEmerald : Theme.textFaint
                                            font.letterSpacing: 1
                                        }
                                    }

                                    // Media Thumbnails + Add Button
                                    RowLayout {
                                        Layout.fillWidth: true; Layout.preferredHeight: 46; spacing: Theme.space2 + 2
                                        visible: isSelected || (typeof associatedMediaIds !== "undefined" && associatedMediaIds && associatedMediaIds.length > 0)

                                        // Horizontally-scrollable thumbnail strip -- takes whatever
                                        // width is left after the Add button cluster below reserves
                                        // its own, so a long list of linked media never pushes those
                                        // buttons out of the panel's clipped (and otherwise
                                        // non-scrollable) bounds. Mirrors the pinList pattern in
                                        // MediaSourcePanel.qml.
                                        Item {
                                            id: thumbViewport
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 36
                                            Layout.alignment: Qt.AlignVCenter
                                            clip: true

                                            ListView {
                                                id: thumbList
                                                anchors.fill: parent
                                                orientation: ListView.Horizontal
                                                spacing: Theme.space2
                                                model: (typeof associatedMediaIds !== "undefined") ? associatedMediaIds : []
                                                delegate: Rectangle {
                                                    width: 64; height: 36; radius: Theme.radiusSm; color: "black"; clip: true
                                                    border.color: isSelected ? Theme.panelBorderStrong : Theme.panelBorder
                                                    border.width: 1
                                                    readonly property var mediaLibrary: (MediaFlowBackend || {}).mediaLibrary || null
                                                    readonly property var asset: {
                                                        if (!mediaLibrary)
                                                            return ({})
                                                        const revision = mediaLibrary.thumbnailRevision
                                                        return mediaLibrary.getRowById(modelData)
                                                    }

                                                    Image {
                                                        anchors.fill: parent; fillMode: Image.PreserveAspectCrop
                                                        sourceSize: Qt.size(64, 36)
                                                        asynchronous: true
                                                        source: asset.thumbnailPath || "qrc:/MediaFlow/qml/assets/video_placeholder.png"
                                                        opacity: 0.85
                                                    }

                                                    // Unlink button
                                                    Rectangle {
                                                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 2
                                                        width: 15; height: 15; radius: 7.5; color: Theme.accentRed
                                                        opacity: unlinkMa.containsMouse ? 1.0 : (isSelected ? 0.75 : 0.0)
                                                        Behavior on opacity { NumberAnimation { duration: Theme.durationFast } }
                                                        Label { text: "×"; anchors.centerIn: parent; color: "white"; font.pixelSize: Theme.textSm; font.bold: true }
                                                        MouseArea {
                                                            id: unlinkMa
                                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                            onClicked: (MediaFlowBackend || {}).removeMediaFromSequence(segmentDelegate.segmentId, modelData)
                                                        }
                                                    }
                                                }
                                            }

                                            // Right-edge fade -- only shown while there's actually
                                            // more to scroll to, so it never masks the last tile once
                                            // fully scrolled.
                                            Rectangle {
                                                anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right
                                                width: 18
                                                visible: thumbList.contentWidth > thumbList.width + 1 && !thumbList.atXEnd
                                                gradient: Gradient {
                                                    orientation: Gradient.Horizontal
                                                    GradientStop { position: 0.0; color: "#00000000" }
                                                    GradientStop { position: 1.0; color: "#80000000" }
                                                }
                                            }
                                        }

                                        // Trailing button cluster -- sized to its own content (no
                                        // Layout.fillWidth), so it's always fully reachable at the
                                        // row's trailing edge regardless of thumbnail count. Still a
                                        // RowLayout (not a plain Row) so the mutually-exclusive
                                        // visible bindings below keep collapsing to zero space
                                        // exactly as before.
                                        RowLayout {
                                            id: addButtonCluster
                                            spacing: Theme.space1
                                            Layout.alignment: Qt.AlignVCenter

                                            // ADD VIDEO BUTTON
                                            Rectangle {
                                                visible: isSelected && model.type !== "song"
                                                width: 60; height: 36; radius: Theme.radiusSm; color: "#0D3B82F6"; border.color: Theme.accentBlue
                                                Row {
                                                    anchors.centerIn: parent; spacing: Theme.space1
                                                    BroadcastIcon { anchors.verticalCenter: parent.verticalCenter; name: "video"; color: Theme.accentBlue; iconSize: 13 }
                                                    Label { text: "VIDEO"; color: Theme.accentBlue; font.pixelSize: Theme.textXs - 1; font.bold: true }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (MediaFlowBackend) MediaFlowBackend.addMediaToSegment(model.id, "video")
                                                    }
                                                }
                                            }

                                            // ADD JW IMAGE BUTTON
                                            Rectangle {
                                                visible: isSelected && model.type !== "song"
                                                width: 60; height: 36; radius: Theme.radiusSm; color: "#0D10B981"; border.color: Theme.accentEmerald
                                                Row {
                                                    anchors.centerIn: parent; spacing: Theme.space1
                                                    BroadcastIcon { anchors.verticalCenter: parent.verticalCenter; name: "image"; color: Theme.accentEmerald; iconSize: 13 }
                                                    Label { text: "IMAGE"; color: Theme.accentEmerald; font.pixelSize: Theme.textXs - 1; font.bold: true }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (MediaFlowBackend) MediaFlowBackend.addMediaToSegment(model.id, "image")
                                                    }
                                                }
                                            }

                                            // ADD SONG BUTTON
                                            Rectangle {
                                                width: 72; height: 36; radius: Theme.radiusSm; color: "#0D3B82F6"; border.color: Theme.accentBlue
                                                visible: isSelected && model.type === "song"
                                                Row {
                                                    anchors.centerIn: parent; spacing: Theme.space1
                                                    BroadcastIcon { anchors.verticalCenter: parent.verticalCenter; name: "music"; color: Theme.accentBlue; iconSize: 13 }
                                                    Label { text: "SONG"; color: Theme.accentBlue; font.pixelSize: Theme.textXs - 1; font.bold: true }
                                                }
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        manualSongSegmentId = model.id
                                                        manualSongSelector.open()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent; z: -1
                                    onClicked: {
                                        if (MediaFlowBackend) MediaFlowBackend.selectSegment(model.id)
                                        // Loads this segment's default length into the timer (e.g.
                                        // Public Talk -> 30:00, Watchtower Study -> 60:00) so the
                                        // dedicated full-screen timer reflects it immediately --
                                        // skipped for songs, which have no duration set.
                                        if (TimerBackend && model.durationMinutes > 0) {
                                            TimerBackend.reset()
                                            TimerBackend.targetDurationSeconds = model.durationMinutes * 60
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Clear All Confirmation Dialog
                    ThemedDialog {
                        id: clearDialog
                        title: "Clear All Media"
                        acceptText: "CLEAR"; acceptColor: Theme.accentRed
                        contentItem: Label {
                            text: "Remove all linked media from both the midweek and weekend schedules?"
                            color: Theme.textPrimary; font.pixelSize: Theme.textMd; wrapMode: Text.WordWrap
                            leftPadding: 20; rightPadding: 20; topPadding: 4; bottomPadding: 12
                        }
                        onAccepted: {
                            if (MediaFlowBackend && MediaFlowBackend.meetingSchedule)
                                MediaFlowBackend.meetingSchedule.clearAllMedia()
                        }
                    }
                }

                // TIMERS & BGM
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 350; Layout.minimumWidth: 260; spacing: Theme.space3
                    TimerPanel { }
                    BackgroundMusicPanel { }
                }
            }
        }
    }

    // Toast Notification
    Rectangle {
        id: toast
        property color toastBorder: "#33FFFFFF"
        anchors.bottom: parent.bottom; anchors.bottomMargin: 120
        anchors.horizontalCenter: parent.horizontalCenter
        width: toastLabel.width + 36; height: 40; radius: 20
        color: Theme.accentRed; opacity: 0; z: 9999
        border.color: toast.toastBorder; border.width: 1

        Label {
            id: toastLabel; anchors.centerIn: parent; color: "white"; font.bold: true; font.pixelSize: Theme.textSm
        }

        function show(msg, bgColor, borderColor) {
            toast.color = bgColor || Theme.accentRed
            toast.toastBorder = borderColor || "#55FFFFFF"
            toastLabel.text = msg
            anim.restart()
        }

        SequentialAnimation on opacity {
            id: anim
            NumberAnimation { to: 1; duration: 200 }
            PauseAnimation { duration: 4000 }
            NumberAnimation { to: 0; duration: 800 }
        }
    }

    Connections {
        target: (MediaFlowBackend || null)
        function onCurrentLanguageCodeChanged() {
            langCombo.syncFromBackend()
        }
        function onSongNotFound(num) {
            toast.show("SONG " + num + " NOT FOUND LOCALLY. PLEASE DOWNLOAD IN JW LIBRARY.")
        }
        function onSongNotFoundInLanguage(num, languageName) {
            toast.show("Song " + num + " not found in " + languageName + ".")
        }
        function onPublicTalkResolved(num, title, hasMedia) {
            if (num > 0) {
                toast.show(
                    "Talk " + num + " loaded" + (hasMedia ? " with media" : " (no media found)") + ".",
                    hasMedia ? "#122620" : "#1A202E",
                    hasMedia ? Theme.accentEmerald : Theme.accentBlue
                )
            }
        }
    }

    Popup {
        id: manualSongSelector
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { color: "transparent" }

        SongSelectorPopup {
            targetSegmentId: manualSongSegmentId
            onSongLinked: manualSongSelector.close()
        }
    }

    ThemedDialog {
        id: vcamWarningDialog
        title: "Virtual Camera Driver Not Found"
        showCancel: false
        contentItem: Label {
            text: "Install OBS Studio (obsproject.com) once — it registers the “OBS Virtual Camera” driver. You don't need to open OBS itself; MediaFlow feeds it directly. Then try Broadcast to Zoom again. See BUILD.md for details."
            color: Theme.textPrimary
            font.pixelSize: Theme.textMd
            wrapMode: Text.WordWrap
            width: 320
            leftPadding: 20; rightPadding: 20; topPadding: 4; bottomPadding: 12
        }
    }

}
