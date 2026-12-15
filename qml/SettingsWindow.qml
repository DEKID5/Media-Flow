import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MediaFlow 1.0
import "components"

// A same-window overlay instead of a separate OS Window. Opening/closing a
// real Window -- even a small one like Settings previously was -- is an
// OS-level activation event, and Qt Quick's threaded render loop syncs
// every top-level window against one shared GUI thread once per frame, so
// that event could stall rendering across every OTHER window in the
// process too (confirmed this session as a real contributor to Extended
// Feed stutter/blank-frame flashes). A Popup lives entirely inside the
// main window's own scene graph -- opening/closing it never touches the
// OS at all, eliminating that cause outright for Settings specifically.
Popup {
    id: settingsRoot
    parent: Overlay.overlay
    anchors.centerIn: Overlay.overlay
    width: Math.min(820, (Overlay.overlay ? Overlay.overlay.width : 880) - 48)
    height: Math.min(620, (Overlay.overlay ? Overlay.overlay.height : 680) - 56)
    visible: false
    modal: true
    dim: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    padding: 0

    Overlay.modal: Rectangle { color: "#BD000000" }
    background: Rectangle {
        color: Theme.panelBg
        radius: Theme.radiusXl
        border.color: Theme.borderColor
        border.width: 1
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 150; easing.type: Easing.OutQuad }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 110; easing.type: Easing.InQuad }
    }

    property int activeSection: 0
    property string newLangName: ""
    property string newLangCode: ""
    property string langError: ""

    readonly property var navItems: [
        { label: "Displays", icon: "screen" },
        { label: "Appearance", icon: "settings" },
        { label: "Audio", icon: "music" },
        { label: "Webcam", icon: "webcam" },
        { label: "Shortcuts", icon: "bolt" },
        { label: "Music & Feed", icon: "music" },
        { label: "App Updates", icon: "refresh" },
        { label: "Workbook & Langs", icon: "globe" },
        { label: "User Guide", icon: "book" },
        { label: "Diagnostics", icon: "chart" }
    ]

    function formatDisplayName(rawName) {
        if (!rawName) return ""
        let cleaned = rawName.replace(/^\\\\\.\\/, "")
        cleaned = cleaned.replace(/^DISPLAY(\d+)/i, "Display $1")
        cleaned = cleaned.replace(/(\d+)[x\u00d7](\d+)/, "$1 \u00d7 $2")
        return cleaned
    }

    // Single source of truth for both the SHORTCUTS (rebindable) and MANUAL
    // (reference) sections below, so the two never drift out of sync.
    readonly property var shortcutActions: [
        { action: "cut", label: "Cut Live", description: "Instantly cut Program to whatever's staged." },
        { action: "take", label: "Take Live", description: "Crossfade Program to whatever's staged." },
        { action: "pauseProgram", label: "Pause / Resume Program", description: "Pause or resume whatever's currently playing live." },
        { action: "goLive", label: "Go Live", description: "Marks the meeting itself as live (header status)." },
        { action: "broadcastZoom", label: "Broadcast to Zoom", description: "Starts/stops sending video to Zoom via the virtual camera." },
        { action: "webcamToggle", label: "Webcam Force-Off", description: "Shows the Extended Feed background in Zoom instead of the webcam fallback." },
        { action: "extendFeed", label: "Extend Feed", description: "Opens/closes the audience-facing second-display window." }
    ]

    contentItem: ColumnLayout {
        spacing: 0

        // Replaces the OS title bar a real Window would have had -- a
        // Popup has no window chrome of its own, so Settings needs its own
        // title/close affordance now.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 50
            color: "transparent"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 14

                Label {
                    text: "SETTINGS"
                    color: Theme.textPrimary
                    font.family: Theme.sansFont
                    font.bold: true
                    font.pixelSize: Theme.textMd
                    font.letterSpacing: 1.2
                    Layout.fillWidth: true
                }

                Rectangle {
                    width: 30; height: 30; radius: Theme.radius
                    color: closeMa.containsMouse ? Theme.surfaceHover : Theme.panelBgDark
                    border.color: Theme.borderColor
                    border.width: 1
                    BroadcastIcon { anchors.centerIn: parent; name: "close"; iconSize: 11; color: Theme.textSecondary }
                    MouseArea {
                        id: closeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: settingsRoot.close()
                    }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Theme.borderColor
            }
        }

        // Two-column layout: left navigation rail + right scrollable section cards
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Left Category Rail
            Rectangle {
                Layout.preferredWidth: 196
                Layout.fillHeight: true
                color: Theme.panelBgDark

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4

                    Repeater {
                        model: settingsRoot.navItems
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool active: settingsRoot.activeSection === index

                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: Theme.radius
                            color: active ? Theme.accentSurface : (navMa.containsMouse ? Theme.surfaceHover : "transparent")
                            border.color: active ? Theme.accentBlue : "transparent"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 120 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 10

                                BroadcastIcon {
                                    name: modelData.icon
                                    iconSize: 13
                                    color: active ? Theme.accentBlue : (navMa.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: active ? "#FFFFFF" : (navMa.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                                    font.family: Theme.sansFont
                                    font.pixelSize: Theme.textSm
                                    font.bold: active
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: navMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: settingsRoot.activeSection = index
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: Theme.borderColor
                        Layout.bottomMargin: 6
                    }

                    Label {
                        Layout.leftMargin: 6
                        Layout.bottomMargin: 4
                        text: "MediaFlow v" + ((MediaFlowBackend || {}).updater
                                                ? MediaFlowBackend.updater.currentVersion : "")
                        color: Theme.textDim
                        font.family: Theme.monoFont
                        font.pixelSize: Theme.textXs
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 1
                    color: Theme.borderColor
                }
            }

            // Right Category Pages
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: settingsRoot.activeSection

                // ── 0: Displays ──
                SettingsPage {
                    SettingsCard {
                        Label { text: "DISPLAYS"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Extended Feed and the full-screen timer are independent — each can be sent to its own monitor."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        Label { text: "Extended Feed"; color: Theme.textPrimary; font.pixelSize: Theme.textSm; font.bold: true; Layout.topMargin: 6 }
                        ScreenGridPicker {
                            currentValue: (MediaFlowBackend || {}).extendedFeedScreenIndex !== undefined
                                          ? MediaFlowBackend.extendedFeedScreenIndex : -1
                            selectionColor: Theme.accentBlue
                            useCheckBadge: false
                            onValueChosen: (index) => { MediaFlowBackend.extendedFeedScreenIndex = index }
                        }

                        Label { text: "Timer (full-screen mode)"; color: Theme.textPrimary; font.pixelSize: Theme.textSm; font.bold: true; Layout.topMargin: 10 }
                        Label {
                            text: "Pick the exact screen the full-screen timer should always use."
                            color: Theme.textDim; font.pixelSize: Theme.textXs; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        ScreenGridPicker {
                            allowAutomatic: false
                            currentValue: (MediaFlowBackend || {}).timerScreenIndex !== undefined
                                          ? MediaFlowBackend.timerScreenIndex : -1
                            selectionColor: Theme.accentEmerald
                            useCheckBadge: true
                            onValueChosen: (index) => { MediaFlowBackend.timerScreenIndex = index }
                        }
                    }
                }

                // ── 1: Appearance ──
                SettingsPage {
                    SettingsCard {
                        Label {
                            text: "APPEARANCE"
                            color: Theme.textSecondary
                            font.bold: true
                            font.pixelSize: Theme.textXs
                            font.letterSpacing: 1
                        }
                        Label {
                            text: "Choose a coordinated color set for the operator interface. Your choice is saved on this device."
                            color: Theme.textDim
                            font.pixelSize: Theme.textSm
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            spacing: 12

                            Label {
                                text: "INTERFACE THEME"
                                color: Theme.textSecondary
                                font.pixelSize: Theme.textXs
                                font.bold: true
                                font.letterSpacing: 0.6
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                Layout.preferredWidth: 206
                                Layout.preferredHeight: 34
                                radius: Theme.radiusPill
                                color: Theme.surfaceRaised
                                border.color: Theme.panelBorder

                                Row {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    spacing: 2

                                    Rectangle {
                                        width: 77
                                        height: parent.height
                                        radius: Theme.radiusPill
                                        color: !ThemeManager.isLiquidGlass ? Theme.accentBlue : "transparent"
                                        Label {
                                            anchors.centerIn: parent
                                            text: "Default"
                                            color: !ThemeManager.isLiquidGlass ? "white" : Theme.textSecondary
                                            font.pixelSize: Theme.textXs
                                            font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (ThemeManager.isLiquidGlass)
                                                    ThemeManager.toggleTheme()
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: 116
                                        height: parent.height
                                        radius: Theme.radiusPill
                                        color: ThemeManager.isLiquidGlass ? Theme.accentBlue : "transparent"
                                        Label {
                                            anchors.centerIn: parent
                                            text: "Liquid Glass"
                                            color: ThemeManager.isLiquidGlass ? "white" : Theme.textSecondary
                                            font.pixelSize: Theme.textXs
                                            font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!ThemeManager.isLiquidGlass)
                                                    ThemeManager.toggleTheme()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: Theme.presets
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: Theme.currentPreset === modelData.id

                                Layout.fillWidth: true
                                Layout.preferredHeight: 68
                                radius: Theme.radius
                                color: selected ? Theme.accentSurface : Theme.panelBgDark
                                border.color: selected ? Theme.accentBlue : Theme.borderColor
                                border.width: selected ? 2 : 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 12

                                    Row {
                                        spacing: 5
                                        Layout.preferredWidth: 48
                                        Rectangle {
                                            width: 14; height: 28; radius: Theme.radiusPill
                                            color: modelData.background
                                            border.color: Theme.panelBorderStrong
                                        }
                                        Rectangle {
                                            width: 14; height: 28; radius: Theme.radiusPill
                                            color: modelData.panel
                                            border.color: Theme.panelBorderStrong
                                        }
                                        Rectangle {
                                            width: 14; height: 28; radius: Theme.radiusPill
                                            color: modelData.accent
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3
                                        Label {
                                            text: modelData.name
                                            color: Theme.textPrimary
                                            font.bold: true
                                            font.pixelSize: Theme.textSm
                                        }
                                        Label {
                                            text: modelData.description
                                            color: Theme.textDim
                                            font.pixelSize: Theme.textXs
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Label {
                                        visible: selected
                                        text: "SELECTED"
                                        color: Theme.accentBlue
                                        font.bold: true
                                        font.pixelSize: Theme.textXs
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Theme.setPreset(modelData.id)
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 74
                            radius: Theme.radius
                            color: Theme.surfaceCard
                            border.color: Theme.borderColor

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusSm
                                    color: Theme.panelBgDark
                                    border.color: Theme.panelBorder
                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        Rectangle {
                                            width: 9; height: 9; radius: 5
                                            color: Theme.accentBlue
                                        }
                                        Label {
                                            text: "SELECTED ACCENT"
                                            color: Theme.textSecondary
                                            font.pixelSize: Theme.textXs
                                            font.bold: true
                                            font.letterSpacing: 0.6
                                        }
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 78
                                    Layout.fillHeight: true
                                    radius: Theme.radiusSm
                                    color: Theme.accentBlue
                                    Label {
                                        anchors.centerIn: parent
                                        text: "BUTTON"
                                        color: "white"
                                        font.pixelSize: Theme.textXs
                                        font.bold: true
                                    }
                                }
                            }
                        }
                    }

                    ThemedDialog {
                        id: supportReportConfirm
                        title: "Save Support Report"
                        acceptText: "CONTINUE"
                        acceptColor: Theme.accentBlue
                        contentItem: Label {
                            text: "The report includes the last 300 application log lines, device names, readiness status, and local log path. Logs may contain file paths or other sensitive details. Review the saved file before sharing it."
                            color: "white"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            width: 340
                            leftPadding: 20
                            rightPadding: 20
                            topPadding: 4
                            bottomPadding: 12
                        }
                        onAccepted: diagnosticsPage.saveSupportReport()
                    }

                    SettingsCard {
                        Label {
                            text: "FONT SIZE"
                            color: Theme.textSecondary
                            font.bold: true
                            font.pixelSize: Theme.textXs
                            font.letterSpacing: 1
                        }
                        Label {
                            text: "Adjust text size across the operator interface. Changes apply immediately and are saved on this device."
                            color: Theme.textDim
                            font.pixelSize: Theme.textSm
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Repeater {
                                model: Theme.fontSizes
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool selected: Theme.currentFontSize === modelData.id

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 82
                                    radius: Theme.radius
                                    color: selected ? Theme.accentSurface : (fontHover.containsMouse ? Theme.surfaceHover : Theme.panelBgDark)
                                    border.color: selected ? Theme.accentBlue : Theme.borderColor
                                    border.width: selected ? 2 : 1
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: 4

                                        Label {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: "Aa"
                                            color: selected ? Theme.accentBlue : Theme.textPrimary
                                            font.bold: true
                                            font.pixelSize: Math.round(16 * modelData.scale)
                                        }
                                        Label {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: modelData.name
                                            color: Theme.textPrimary
                                            font.bold: selected
                                            font.pixelSize: Theme.textSm
                                        }
                                        Label {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: modelData.badge
                                            color: selected ? Theme.accentBlue : Theme.textDim
                                            font.family: Theme.monoFont
                                            font.pixelSize: Theme.textXs
                                        }
                                    }

                                    MouseArea {
                                        id: fontHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Theme.setFontSize(modelData.id)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: previewCol.implicitHeight + 20
                            radius: Theme.radiusSm
                            color: Theme.panelBgDark
                            border.color: Theme.panelBorder

                            ColumnLayout {
                                id: previewCol
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                spacing: 2

                                Label {
                                    text: "Preview — Opening Song & Meeting Sequence"
                                    color: Theme.textPrimary
                                    font.bold: true
                                    font.pixelSize: Theme.textMd
                                }
                                Label {
                                    text: "Labels, track titles, and sequence items scale across the whole app."
                                    color: Theme.textDim
                                    font.pixelSize: Theme.textSm
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }

                // ── 2: Audio ──
                SettingsPage {
                    SettingsCard {
                        Label { text: "AUDIO OUTPUT"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Choose where live video/audio and background music play. System default follows Windows; a selected device is used until it is disconnected."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        AudioOutputPicker {
                            Layout.topMargin: 4
                            currentDeviceId: (MediaFlowBackend || {}).audioOutputDeviceId || ""
                            onDeviceChosen: (deviceId) => {
                                if (MediaFlowBackend) MediaFlowBackend.setAudioOutputDeviceId(deviceId)
                            }
                        }
                        Label {
                            text: "If the selected device is removed, MediaFlow falls back to the system default and lists the available devices again."
                            color: Theme.textDim; font.pixelSize: Theme.textXs; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                    }
                }

                // ── 2: Webcam ──
                SettingsPage {
                    SettingsCard {
                        Label { text: "WEBCAM FALLBACK"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Choose which camera feeds the Zoom broadcast whenever nothing else is on Program. Toggle it off anytime from the top header."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        CameraPicker {
                            Layout.topMargin: 4
                            currentDevice: (MediaFlowBackend || {}).programCameraDevice
                            onDeviceChosen: (device) => { MediaFlowBackend.setProgramCameraDevice(device) }
                        }
                    }
                }

                // ── 3: Shortcuts ──
                SettingsPage {
                    SettingsCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Label { text: "KEYBOARD SHORTCUTS"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                text: "RESET TO DEFAULTS"; accentColor: Theme.textSecondary
                                implicitHeight: 28; implicitWidth: 140
                                onClicked: MediaFlowBackend.resetShortcutKeys()
                            }
                        }
                        Label {
                            text: "Click a key to rebind it, then press the new key. Backspace/Delete unbinds it; Escape cancels. Claiming an already-used key moves it here."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        Repeater {
                            model: settingsRoot.shortcutActions
                            delegate: Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 44
                                radius: Theme.radiusSm; color: Theme.surfaceCard; border.color: Theme.borderColor; border.width: 1
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                                    Label { text: modelData.label; color: Theme.textPrimary; font.pixelSize: Theme.textMd; Layout.fillWidth: true }
                                    ShortcutCapture { action: modelData.action }
                                }
                            }
                        }
                    }
                }

                // ── 4: Music & Feed ──
                SettingsPage {
                    SettingsCard {
                        Label { text: "BACKGROUND MUSIC"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "By default, music is pulled automatically from your Music and JW Library folders. Turn this on to use a separate folder instead."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: Theme.space3
                            Switch {
                                id: bgmSwitch
                                checked: (MediaFlowBackend || {}).bgmUseCustomFolder || false
                                onToggled: MediaFlowBackend.bgmUseCustomFolder = checked
                            }
                            Label { text: "Use a custom folder"; color: Theme.textPrimary; font.pixelSize: Theme.textMd }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: Theme.space3
                            visible: bgmSwitch.checked
                            Label {
                                Layout.fillWidth: true
                                text: (MediaFlowBackend || {}).bgmCustomFolder || "No folder chosen"
                                color: (MediaFlowBackend || {}).bgmCustomFolder ? Theme.textPrimary : Theme.textFaint
                                font.pixelSize: Theme.textSm; elide: Text.ElideMiddle
                            }
                            PillButton {
                                text: "BROWSE\u2026"; accentColor: Theme.accentBlue; implicitHeight: 32
                                onClicked: MediaFlowBackend.browseBgmFolder()
                            }
                        }
                    }

                    SettingsCard {
                        id: backgroundSection
                        readonly property bool hasBackground: ((MediaFlowBackend || {}).extendedFeedBackgroundPath || "") !== ""
                        readonly property bool isVideo: (MediaFlowBackend || {}).extendedFeedBackgroundType === "video"

                        Label { text: "EXTENDED FEED BACKGROUND"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Shown on the Extended Feed when Program is idle; on Zoom, shown when WEBCAM FORCE-OFF is on or the selected webcam stops producing frames. Pick an image or a short looping video."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: Theme.space3; Layout.topMargin: 4

                            Rectangle {
                                Layout.preferredWidth: 68; Layout.preferredHeight: 42
                                radius: Theme.radiusSm; color: Theme.panelBgDark; border.color: Theme.borderColor; border.width: 1
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    visible: backgroundSection.hasBackground && !backgroundSection.isVideo
                                    fillMode: Image.PreserveAspectCrop; asynchronous: true
                                    sourceSize.width: 136; sourceSize.height: 84
                                    source: visible ? "file:///" + (MediaFlowBackend || {}).extendedFeedBackgroundPath : ""
                                }
                                BroadcastIcon {
                                    anchors.centerIn: parent
                                    visible: backgroundSection.hasBackground && backgroundSection.isVideo
                                    name: "video"; iconSize: 18; color: Theme.textSecondary
                                }
                                Label {
                                    anchors.centerIn: parent
                                    visible: !backgroundSection.hasBackground
                                    text: "NONE"; color: Theme.textDim; font.pixelSize: Theme.textXs; font.bold: true
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                text: {
                                    let p = (MediaFlowBackend || {}).extendedFeedBackgroundPath || ""
                                    if (p === "") return "No background set"
                                    return p.substring(Math.max(p.lastIndexOf("/"), p.lastIndexOf("\\")) + 1)
                                }
                                color: backgroundSection.hasBackground ? Theme.textPrimary : Theme.textDim
                                font.pixelSize: Theme.textSm; elide: Text.ElideMiddle
                            }

                            PillButton {
                                text: "BROWSE\u2026"; accentColor: Theme.accentBlue; implicitHeight: 32
                                onClicked: MediaFlowBackend.browseExtendedFeedBackground()
                            }
                            PillButton {
                                text: "CLEAR"; accentColor: Theme.accentRed; implicitHeight: 32; implicitWidth: 76
                                visible: backgroundSection.hasBackground
                                onClicked: MediaFlowBackend.clearExtendedFeedBackground()
                            }
                        }

                        SettingsCard {
                            Label {
                                text: "ANNOUNCEMENT GRAPHIC"
                                color: Theme.textSecondary
                                font.bold: true
                                font.pixelSize: Theme.textXs
                                font.letterSpacing: 1
                            }
                            Label {
                                text: "Preview a short title or notice, then show it over the Extended Feed and Zoom output. Editing the text updates a graphic that is already on air."
                                color: Theme.textDim
                                font.pixelSize: Theme.textSm
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            TextField {
                                Layout.fillWidth: true
                                text: (MediaFlowBackend || {}).announcementTitle || ""
                                placeholderText: "Title (optional)"
                                color: Theme.textPrimary
                                selectByMouse: true
                                onTextEdited: if (MediaFlowBackend) MediaFlowBackend.announcementTitle = text
                                background: Rectangle {
                                    color: Theme.surfaceInput
                                    radius: Theme.radiusSm
                                    border.color: parent.activeFocus ? Theme.accentBlue : Theme.borderColor
                                }
                            }
                            TextArea {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 72
                                text: (MediaFlowBackend || {}).announcementText || ""
                                placeholderText: "Announcement text"
                                color: Theme.textPrimary
                                wrapMode: TextEdit.WordWrap
                                selectByMouse: true
                                onTextChanged: {
                                    if (MediaFlowBackend && text !== MediaFlowBackend.announcementText)
                                        MediaFlowBackend.announcementText = text
                                }
                                background: Rectangle {
                                    color: Theme.surfaceInput
                                    radius: Theme.radiusSm
                                    border.color: parent.activeFocus ? Theme.accentBlue : Theme.borderColor
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 140
                                radius: Theme.radiusSm
                                color: "#05070B"
                                clip: true
                                border.color: Theme.borderColor
                                AnnouncementOverlay {
                                    anchors.fill: parent
                                    previewMode: true
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                PillButton {
                                    text: "SHOW ON AUDIENCE + ZOOM"
                                    primary: true
                                    accentColor: Theme.accentBlue
                                    enabled: ((MediaFlowBackend || {}).announcementTitle || "").trim().length > 0
                                        || ((MediaFlowBackend || {}).announcementText || "").trim().length > 0
                                    onClicked: if (MediaFlowBackend) MediaFlowBackend.announcementVisible = true
                                }
                                PillButton {
                                    text: "HIDE"
                                    accentColor: Theme.accentRed
                                    enabled: (MediaFlowBackend || {}).announcementVisible === true
                                    onClicked: if (MediaFlowBackend) MediaFlowBackend.announcementVisible = false
                                }
                            }
                        }
                    }
                }

                // ── 5: App Updates ──
                SettingsPage {
                    SettingsCard {
                        id: updateSection
                        readonly property var updater: (MediaFlowBackend || {}).updater

                        Label { text: "APP UPDATES"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            Layout.fillWidth: true
                            text: "Current version " + (updateSection.updater ? updateSection.updater.currentVersion : "")
                            color: Theme.textDim; font.pixelSize: Theme.textSm
                        }
                        Label {
                            Layout.fillWidth: true
                            text: updateSection.updater ? updateSection.updater.status : "Update checker unavailable"
                            color: updateSection.updater && (updateSection.updater.updateAvailable || updateSection.updater.downloadReady)
                                   ? Theme.accentBlue
                                   : (updateSection.updater && updateSection.updater.downloadFailed ? Theme.accentRed : Theme.textPrimary)
                            font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap
                        }
                        ProgressBar {
                            id: updateProgress
                            Layout.fillWidth: true
                            implicitHeight: 8
                            visible: updateSection.updater ? updateSection.updater.downloading : false
                            from: 0; to: 100
                            indeterminate: updateSection.updater ? (updateSection.updater.downloading && updateSection.updater.downloadProgress <= 0) : false
                            value: updateSection.updater ? Math.max(0, updateSection.updater.downloadProgress) : 0

                            background: Rectangle {
                                radius: 4
                                color: Theme.panelBgDark
                            }
                            contentItem: Item {
                                Rectangle {
                                    width: updateProgress.indeterminate ? parent.width * 0.35 : updateProgress.visualPosition * parent.width
                                    height: parent.height
                                    radius: 4
                                    color: Theme.accentBlue
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: updateSection.updater ? (updateSection.updater.downloading && updateSection.updater.downloadDetail.length > 0) : false
                            text: updateSection.updater ? updateSection.updater.downloadDetail : ""
                            color: Theme.textSecondary
                            font.pixelSize: Theme.textXs
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.space3
                            PillButton {
                                text: updateSection.updater && updateSection.updater.checking ? "CHECKING\u2026" : "CHECK FOR UPDATES"
                                accentColor: Theme.accentBlue
                                implicitWidth: 156; implicitHeight: 34
                                enabled: updateSection.updater && !updateSection.updater.checking
                                         && !updateSection.updater.downloading && !updateSection.updater.downloadReady
                                onClicked: updateSection.updater.checkForUpdates()
                            }
                            PillButton {
                                visible: updateSection.updater ? updateSection.updater.updateAvailable && !updateSection.updater.downloadReady && !updateSection.updater.downloading && !updateSection.updater.downloadFailed : false
                                text: "DOWNLOAD UPDATE"; primary: true; accentColor: Theme.accentBlue; implicitWidth: 146; implicitHeight: 34
                                onClicked: updateSection.updater.downloadUpdate()
                            }
                            PillButton {
                                visible: updateSection.updater ? updateSection.updater.downloadFailed && !updateSection.updater.downloading : false
                                text: "RETRY DOWNLOAD"; primary: true; accentColor: Theme.accentBlue; implicitWidth: 146; implicitHeight: 34
                                onClicked: updateSection.updater.downloadUpdate()
                            }
                            PillButton {
                                visible: updateSection.updater ? updateSection.updater.downloading : false
                                text: "CANCEL"; accentColor: Theme.accentRed; implicitWidth: 88; implicitHeight: 34
                                onClicked: updateSection.updater.cancelDownload()
                            }
                            PillButton {
                                visible: updateSection.updater ? updateSection.updater.downloadReady : false
                                text: "INSTALL & RESTART"; primary: true; accentColor: Theme.accentEmerald; implicitWidth: 152; implicitHeight: 34
                                onClicked: installUpdateDialog.open()
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: updateSection.updater ? updateSection.updater.updateAvailable : false
                            text: updateSection.updater ? "Available version: " + updateSection.updater.latestVersion : ""
                            color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm
                        }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 110
                            visible: updateSection.updater ? updateSection.updater.updateAvailable : false
                            clip: true
                            ScrollBar.vertical: SlimScrollBar { }
                            TextArea {
                                readOnly: true
                                wrapMode: TextEdit.Wrap
                                text: updateSection.updater ? updateSection.updater.releaseNotes : ""
                                color: Theme.textSecondary
                                font.pixelSize: Theme.textXs
                                background: Rectangle { color: Theme.panelBgDark; radius: Theme.radiusSm; border.color: Theme.borderColor; border.width: 1 }
                            }
                        }
                    }
                }

                // ── 6: Workbook & Languages ──
                SettingsPage {
                    SettingsCard {
                        Label { text: "WEEKLY WORKBOOK"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Automatically fetches this week's song numbers, Watchtower Study article title, and links the matching local videos — checked on launch and periodically after that."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: Theme.space3
                            Label {
                                Layout.fillWidth: true
                                text: (MediaFlowBackend || {}).workbookStatus || "Not checked yet"
                                color: Theme.textPrimary; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap
                            }
                            PillButton {
                                text: "REFRESH NOW"; accentColor: Theme.accentBlue; implicitHeight: 32; implicitWidth: 118
                                onClicked: MediaFlowBackend.refreshWorkbook()
                            }
                        }
                    }

                    SettingsCard {
                        Label { text: "LANGUAGES"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Media files are filtered by a short code inside the filename, e.g. \"_E_\" for English. Add a language and its code (1-3 letters) to make it selectable."
                            color: Theme.textDim; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        Repeater {
                            model: (MediaFlowBackend || {}).getSupportedLanguages ? MediaFlowBackend.getSupportedLanguages() : []
                            delegate: Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 40
                                radius: Theme.radiusSm; color: Theme.surfaceCard; border.color: Theme.borderColor; border.width: 1
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                    Label { text: modelData.name; color: Theme.textPrimary; font.pixelSize: Theme.textMd; Layout.fillWidth: true }
                                    Rectangle {
                                        width: 40; height: 22; radius: 11; color: Theme.panelBgDark; border.color: Theme.borderColor
                                        Label { anchors.centerIn: parent; text: modelData.code; color: Theme.accentBlue; font.pixelSize: Theme.textXs; font.bold: true }
                                    }
                                    // Built-ins (from SongSearchUtils::supportedLanguages,
                                    // currently 6: English/Ewe/Twi/Ga/French/Spanish)
                                    // aren't deletable -- only user-added ones are.
                                    Rectangle {
                                        width: 26; height: 26; radius: Theme.radius; color: "transparent"
                                        visible: index >= 6 // built-in count
                                        BroadcastIcon { anchors.centerIn: parent; name: "trash"; iconSize: 12; color: Theme.accentRed }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: MediaFlowBackend.removeCustomLanguage(modelData.code)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 68
                            radius: Theme.radius; color: Theme.panelBgDark; border.color: Theme.borderColor; border.width: 1
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 10; spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    TextField {
                                        id: nameField
                                        Layout.fillWidth: true
                                        implicitHeight: 34
                                        leftPadding: 10
                                        placeholderText: "Language name (e.g. Ewe)"
                                        placeholderTextColor: Theme.textDim
                                        color: Theme.textPrimary; font.pixelSize: Theme.textSm
                                        background: Rectangle { color: Theme.surfaceInput; radius: Theme.radiusSm; border.color: nameField.activeFocus ? Theme.accentBlue : Theme.borderColor }
                                    }
                                    TextField {
                                        id: codeField
                                        Layout.preferredWidth: 108
                                        implicitHeight: 34
                                        leftPadding: 10
                                        placeholderText: "Code (e.g. Ew)"
                                        placeholderTextColor: Theme.textDim
                                        maximumLength: 3
                                        color: Theme.textPrimary; font.pixelSize: Theme.textSm
                                        background: Rectangle { color: Theme.surfaceInput; radius: Theme.radiusSm; border.color: codeField.activeFocus ? Theme.accentBlue : Theme.borderColor }
                                    }
                                    PillButton {
                                        text: "SAVE"; primary: true; accentColor: Theme.accentEmerald; implicitHeight: 34; implicitWidth: 74
                                        onClicked: {
                                            if (nameField.text.trim() === "" || codeField.text.trim() === "") {
                                                settingsRoot.langError = "Enter both a name and a code."
                                                return
                                            }
                                            MediaFlowBackend.addCustomLanguage(nameField.text, codeField.text)
                                            settingsRoot.langError = ""
                                            nameField.text = ""; codeField.text = ""
                                        }
                                    }
                                }
                                Label {
                                    text: settingsRoot.langError
                                    color: Theme.accentRed; font.pixelSize: Theme.textXs
                                    visible: text.length > 0
                                }
                            }
                        }
                    }
                }

                // ── 7: User Guide ──
                SettingsPage {
                    SettingsCard {
                        Label { text: "BROADCAST CONTROLS"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Repeater {
                            model: settingsRoot.shortcutActions
                            delegate: ColumnLayout {
                                Layout.fillWidth: true; spacing: 3
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Label { text: modelData.label; color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm }
                                    Rectangle {
                                        visible: keyLabel.text.length > 0
                                        Layout.preferredWidth: keyLabel.implicitWidth + 12; Layout.preferredHeight: 18
                                        radius: Theme.radius; color: Theme.panelBgDark; border.color: Theme.borderColor
                                        Label {
                                            id: keyLabel
                                            anchors.centerIn: parent
                                            text: {
                                                const keys = (MediaFlowBackend || {}).shortcutKeys
                                                return keys ? (keys[modelData.action] || "") : ""
                                            }
                                            color: Theme.accentBlue; font.pixelSize: Theme.textXs; font.bold: true
                                        }
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: modelData.description
                                    color: Theme.textDim; font.pixelSize: Theme.textXs; wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }

                    SettingsCard {
                        Label { text: "WORKFLOW GUIDE"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }

                        Label { text: "Quick Fetch & the meeting sequence"; color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                            color: Theme.textDim; font.pixelSize: Theme.textXs
                            text: "Clicking a card in QUICK FETCH or Pins only previews it — it does not change any segment's linked media. Select a segment in SEQUENCE, then hover a card and click the green \"+\" that appears to link it."
                        }

                        Label { text: "Zoom broadcasting"; color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm; Layout.topMargin: 6 }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                            color: Theme.textDim; font.pixelSize: Theme.textXs
                            text: "Click BROADCAST TO ZOOM, then in Zoom's own camera picker choose \"OBS Virtual Camera.\" Whatever's on Program shows there; when idle, it uses the webcam unless WEBCAM FORCE-OFF is on, then it shows the Extended Feed background."
                        }

                        Label { text: "Folder slideshows"; color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm; Layout.topMargin: 6 }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                            color: Theme.textDim; font.pixelSize: Theme.textXs
                            text: "Add several videos and/or images to a pin folder, then drag that folder onto either monitor — it takes the first live immediately and auto-advances until you hit STOP."
                        }
                    }
                }

                // ── 8: Diagnostics ──
                SettingsPage {
                    id: diagnosticsPage

                    // Reload diagnostics each time this page is shown.
                    // StackLayout's currentIndex changes when the user picks this tab.
                    property var diagData: ({})
                    property var preflightData: ({})
                    property var missingMediaRows: []
                    property bool loaded: false
                    property bool copied: false
                    property string profileMessage: ""
                    property bool profileOperationFailed: false
                    property string mediaRepairMessage: ""
                    property bool mediaRepairFailed: false
                    property string supportReportMessage: ""
                    property bool supportReportFailed: false

                    function runPreflight() {
                        if (MediaFlowBackend && MediaFlowBackend.runReadinessCheck)
                            preflightData = MediaFlowBackend.runReadinessCheck()
                        refreshMissingMedia()
                    }

                    function refreshMissingMedia() {
                        if (MediaFlowBackend && MediaFlowBackend.missingMedia)
                            missingMediaRows = MediaFlowBackend.missingMedia()
                    }

                    function exportProfile() {
                        if (!MediaFlowBackend || !MediaFlowBackend.exportMeetingProfile)
                            return
                        const result = MediaFlowBackend.exportMeetingProfile()
                        if (result.status === "cancelled")
                            return
                        profileMessage = result.message || ""
                        profileOperationFailed = result.status !== "success"
                    }

                    function saveSupportReport() {
                        if (!MediaFlowBackend || !MediaFlowBackend.saveSupportReport)
                            return
                        const result = MediaFlowBackend.saveSupportReport()
                        if (result.status === "cancelled")
                            return
                        supportReportMessage = result.message || ""
                        supportReportFailed = result.status !== "success"
                    }

                    function importProfile() {
                        if (!MediaFlowBackend || !MediaFlowBackend.importMeetingProfile)
                            return
                        const result = MediaFlowBackend.importMeetingProfile()
                        if (result.status === "cancelled")
                            return
                        profileMessage = result.message || ""
                        profileOperationFailed = result.status !== "success"
                    }

                    Timer {
                        id: copiedResetTimer
                        interval: 1600
                        onTriggered: diagnosticsPage.copied = false
                    }

                    function reload() {
                        if (MediaFlowBackend && MediaFlowBackend.diagnostics)
                            diagData = MediaFlowBackend.diagnostics(300)
                        refreshMissingMedia()
                        loaded = true
                    }

                    // Reload whenever this page becomes the active one.
                    Connections {
                        target: settingsRoot
                        function onActiveSectionChanged() {
                            // Index 8 = Diagnostics
                            if (settingsRoot.activeSection === 8)
                                diagnosticsPage.reload()
                        }
                    }

                    SettingsCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: "PRE-SHOW READINESS"
                                color: Theme.textSecondary
                                font.bold: true
                                font.pixelSize: Theme.textXs
                                font.letterSpacing: 1
                            }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                text: "RUN CHECK"
                                primary: true
                                accentColor: Theme.accentBlue
                                implicitHeight: 28
                                implicitWidth: 92
                                onClicked: diagnosticsPage.runPreflight()
                            }
                        }
                        Label {
                            visible: !!diagnosticsPage.preflightData.summary
                            text: diagnosticsPage.preflightData.summary || "Check scheduled media and connected outputs before the meeting."
                            color: diagnosticsPage.preflightData.overallStatus === "error" ? Theme.accentRed
                                : diagnosticsPage.preflightData.overallStatus === "warning" ? Theme.accentAmber
                                : Theme.textSecondary
                            font.pixelSize: Theme.textXs
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        Repeater {
                            model: diagnosticsPage.preflightData.checks || []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: readinessText.implicitHeight + 20
                                radius: Theme.radiusSm
                                color: Theme.panelBgDark
                                border.color: modelData.status === "error" ? Theme.accentRed
                                    : modelData.status === "warning" ? Theme.accentAmber
                                    : Theme.borderColor
                                border.width: 1

                                ColumnLayout {
                                    id: readinessText
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 4
                                    Label {
                                        text: modelData.label
                                        color: Theme.textPrimary
                                        font.bold: true
                                        font.pixelSize: Theme.textXs
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.detail
                                        color: Theme.textSecondary
                                        font.pixelSize: Theme.textXs
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: "MEETING PROFILES"
                                color: Theme.textSecondary
                                font.bold: true
                                font.pixelSize: Theme.textXs
                                font.letterSpacing: 1
                            }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                text: "EXPORT"
                                accentColor: Theme.accentBlue
                                implicitHeight: 28
                                implicitWidth: 76
                                onClicked: diagnosticsPage.exportProfile()
                            }
                            PillButton {
                                text: "IMPORT"
                                primary: true
                                accentColor: Theme.accentBlue
                                implicitHeight: 28
                                implicitWidth: 76
                                onClicked: importProfileConfirm.open()
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: "Profiles include both meeting schedules, collections, language, and referenced media paths. Media files are not copied; device-specific settings stay on this computer."
                            color: Theme.textDim
                            font.pixelSize: Theme.textXs
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            visible: diagnosticsPage.profileMessage.length > 0
                            Layout.fillWidth: true
                            text: diagnosticsPage.profileMessage
                            color: diagnosticsPage.profileOperationFailed ? Theme.accentAmber : Theme.accentEmerald
                            font.pixelSize: Theme.textXs
                            wrapMode: Text.WordWrap
                        }
                    }

                    ThemedDialog {
                        id: importProfileConfirm
                        title: "Import Meeting Profile"
                        acceptText: "CONTINUE"
                        acceptColor: Theme.accentBlue
                        contentItem: Label {
                            text: "Importing replaces both meeting schedules and your pin collections. Your media files and device settings are not changed."
                            color: "white"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            width: 300
                            leftPadding: 20
                            rightPadding: 20
                            topPadding: 4
                            bottomPadding: 12
                        }
                        onAccepted: diagnosticsPage.importProfile()
                    }

                    SettingsCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: "MEDIA REPAIR"
                                color: Theme.textSecondary
                                font.bold: true
                                font.pixelSize: Theme.textXs
                                font.letterSpacing: 1
                            }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                text: "REFRESH"
                                accentColor: Theme.accentBlue
                                implicitHeight: 28
                                implicitWidth: 76
                                onClicked: diagnosticsPage.refreshMissingMedia()
                            }
                            PillButton {
                                text: "RESCAN"
                                accentColor: Theme.accentBlue
                                implicitHeight: 28
                                implicitWidth: 76
                                onClicked: {
                                    if (MediaFlowBackend)
                                        MediaFlowBackend.requestScanJwMedia()
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: "Relink missing files to preserve their schedule and collection references, or remove a missing entry and clear its references."
                            color: Theme.textDim
                            font.pixelSize: Theme.textXs
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            visible: diagnosticsPage.mediaRepairMessage.length > 0
                            Layout.fillWidth: true
                            text: diagnosticsPage.mediaRepairMessage
                            color: diagnosticsPage.mediaRepairFailed ? Theme.accentAmber : Theme.accentEmerald
                            font.pixelSize: Theme.textXs
                            wrapMode: Text.WordWrap
                        }
                        Label {
                            visible: diagnosticsPage.missingMediaRows.length === 0
                            text: "No missing or unreadable media entries."
                            color: Theme.textDim
                            font.pixelSize: Theme.textXs
                        }
                        Repeater {
                            model: diagnosticsPage.missingMediaRows
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: repairContent.implicitHeight + 20
                                radius: Theme.radiusSm
                                color: Theme.panelBgDark
                                border.color: Theme.borderColor
                                border.width: 1
                                ColumnLayout {
                                    id: repairContent
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label {
                                            Layout.fillWidth: true
                                            text: modelData.name + "  ·  " + modelData.type.toUpperCase()
                                            color: Theme.textPrimary
                                            font.bold: true
                                            font.pixelSize: Theme.textXs
                                            elide: Text.ElideRight
                                        }
                                        PillButton {
                                            text: "RELINK"
                                            accentColor: Theme.accentBlue
                                            implicitHeight: 26
                                            implicitWidth: 72
                                            onClicked: {
                                                const result = MediaFlowBackend.relinkMedia(modelData.id)
                                                if (result.status !== "cancelled") {
                                                    diagnosticsPage.mediaRepairMessage = result.message || ""
                                                    diagnosticsPage.mediaRepairFailed = result.status !== "success"
                                                }
                                                diagnosticsPage.refreshMissingMedia()
                                            }
                                        }
                                        PillButton {
                                            text: "REMOVE"
                                            accentColor: Theme.accentRed
                                            implicitHeight: 26
                                            implicitWidth: 72
                                            onClicked: {
                                                removeMissingMediaDialog.mediaId = modelData.id
                                                removeMissingMediaDialog.mediaName = modelData.name
                                                removeMissingMediaDialog.open()
                                            }
                                        }
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.path
                                        color: Theme.textDim
                                        font.pixelSize: 9
                                        elide: Text.ElideMiddle
                                    }
                                }
                            }
                        }
                    }

                    ThemedDialog {
                        id: removeMissingMediaDialog
                        property string mediaId: ""
                        property string mediaName: ""
                        title: "Remove Missing Media"
                        acceptText: "REMOVE"
                        acceptColor: Theme.accentRed
                        contentItem: Label {
                            text: "Remove “" + removeMissingMediaDialog.mediaName
                                + "” from the library and clear its schedule and collection links? The file itself will not be deleted."
                            color: "white"
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            width: 320
                            leftPadding: 20
                            rightPadding: 20
                            topPadding: 4
                            bottomPadding: 12
                        }
                        onAccepted: {
                            const result = MediaFlowBackend.removeMissingMedia(mediaId)
                            diagnosticsPage.mediaRepairMessage = result.message || ""
                            diagnosticsPage.mediaRepairFailed = result.status !== "success"
                            diagnosticsPage.refreshMissingMedia()
                        }
                    }

                    SettingsCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: "DIAGNOSTICS"
                                color: Theme.textSecondary; font.bold: true
                                font.pixelSize: Theme.textXs; font.letterSpacing: 1
                            }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                text: "REFRESH"
                                accentColor: Theme.accentBlue
                                implicitHeight: 28; implicitWidth: 80
                                onClicked: diagnosticsPage.reload()
                            }
                            PillButton {
                                text: diagnosticsPage.copied ? "COPIED!" : "COPY REPORT"
                                primary: true
                                accentColor: diagnosticsPage.copied ? Theme.accentEmerald : Theme.accentBlue
                                implicitHeight: 28; implicitWidth: 108
                                onClicked: {
                                    if (!diagnosticsPage.loaded) diagnosticsPage.reload()
                                    const d = diagnosticsPage.diagData
                                    let report = "=== MediaFlow Diagnostic Report ===\n"
                                    report += "Version : " + (d.appVersion || "?") + "\n"
                                    report += "Platform: " + (d.platform  || "?") + "\n"
                                    report += "Log file: " + (d.logPath   || "?") + "\n\n"
                                    report += "--- Audio Outputs ---\n"
                                    const outputs = d.audioOutputs || []
                                    for (let i = 0; i < outputs.length; i++) {
                                        const o = outputs[i]
                                        let flags = []
                                        if (o.isDefault) flags.push("SYSTEM DEFAULT")
                                        if (o.isCurrent) flags.push("IN USE")
                                        report += (flags.length ? "[" + flags.join(", ") + "] " : "[ ] ") + o.label + "\n"
                                    }
                                    report += "\n--- Recent Log (" + (d.logPath || "") + ") ---\n"
                                    report += (d.logTail || "(empty)") + "\n"
                                    copyHelper.text = report
                                    copyHelper.selectAll()
                                    copyHelper.copy()
                                    copyHelper.text = ""
                                    diagnosticsPage.copied = true
                                    copiedResetTimer.restart()
                                }
                            }
                            PillButton {
                                text: "SAVE SUPPORT REPORT"
                                accentColor: Theme.accentBlue
                                implicitHeight: 28
                                implicitWidth: 150
                                onClicked: supportReportConfirm.open()
                            }
                        }
                        Label {
                            visible: diagnosticsPage.supportReportMessage.length > 0
                            Layout.fillWidth: true
                            text: diagnosticsPage.supportReportMessage
                            color: diagnosticsPage.supportReportFailed ? Theme.accentAmber : Theme.accentEmerald
                            font.pixelSize: Theme.textXs
                            wrapMode: Text.WordWrap
                        }

                        // Hidden TextEdit used only as a clipboard bridge.
                        TextEdit {
                            id: copyHelper
                            visible: false
                            width: 0; height: 0
                        }

                        // ── App info row ──
                        RowLayout {
                            Layout.fillWidth: true; spacing: 20
                            Column {
                                spacing: 3
                                Label { text: "VERSION"; color: Theme.textSecondary; font.pixelSize: Theme.textXs; font.letterSpacing: 1; font.bold: true }
                                Label {
                                    text: diagnosticsPage.diagData.appVersion || "—"
                                    color: Theme.textPrimary; font.family: Theme.monoFont; font.pixelSize: Theme.textSm
                                }
                            }
                            Column {
                                spacing: 3
                                Label { text: "PLATFORM"; color: Theme.textSecondary; font.pixelSize: Theme.textXs; font.letterSpacing: 1; font.bold: true }
                                Label {
                                    text: diagnosticsPage.diagData.platform || "—"
                                    color: Theme.textPrimary; font.family: Theme.monoFont; font.pixelSize: Theme.textSm; wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }

                    SettingsCard {
                        Label { text: "AUDIO OUTPUTS"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                        Label {
                            text: "Shows all audio output devices Windows currently reports, which is the system default, and which MediaFlow is actively routing to."
                            color: Theme.textDim; font.pixelSize: Theme.textXs; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        Repeater {
                            model: diagnosticsPage.diagData.audioOutputs || []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: audioRow.implicitHeight + 14
                                radius: Theme.radiusSm
                                color: modelData.isCurrent ? Theme.accentSurface : Theme.panelBgDark
                                border.color: modelData.isCurrent ? Theme.accentBlue : Theme.borderColor
                                border.width: 1

                                RowLayout {
                                    id: audioRow
                                    anchors.left: parent.left; anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 12; anchors.rightMargin: 10
                                    spacing: 8

                                    // Green dot = in use, grey = not in use
                                    Rectangle {
                                        width: 7; height: 7; radius: 4
                                        color: modelData.isCurrent ? Theme.accentBlue : Theme.borderColor
                                    }

                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.label
                                        color: modelData.isCurrent ? Theme.textPrimary : Theme.textSecondary
                                        font.pixelSize: Theme.textSm
                                        elide: Text.ElideRight
                                    }

                                    // Badges
                                    Rectangle {
                                        visible: modelData.isDefault
                                        implicitWidth: defaultBadge.implicitWidth + 10; implicitHeight: 18
                                        radius: 4; color: Theme.accentSurface
                                        border.color: Theme.accentBlue; border.width: 1
                                        Label {
                                            id: defaultBadge
                                            anchors.centerIn: parent
                                            text: "SYS DEFAULT"
                                            color: Theme.accentBlue; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.5
                                        }
                                    }
                                    Rectangle {
                                        visible: modelData.isCurrent
                                        implicitWidth: inUseBadge.implicitWidth + 10; implicitHeight: 18
                                        radius: 4; color: "#0C2318"
                                        border.color: "#059669"; border.width: 1
                                        Label {
                                            id: inUseBadge
                                            anchors.centerIn: parent
                                            text: "IN USE"
                                            color: "#34D399"; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.5
                                        }
                                    }
                                }
                            }
                        }

                        Label {
                            visible: (diagnosticsPage.diagData.audioOutputs || []).length === 0
                            text: "No audio outputs found — click Refresh to scan."
                            color: Theme.textDim; font.pixelSize: Theme.textXs
                        }
                    }

                    SettingsCard {
                        RowLayout {
                            Layout.fillWidth: true
                            Label { text: "APP LOG"; color: Theme.textSecondary; font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1 }
                            Item { Layout.fillWidth: true }
                            Label {
                                text: diagnosticsPage.diagData.logPath || ""
                                color: Theme.textDim; font.family: Theme.monoFont; font.pixelSize: 9
                                elide: Text.ElideLeft; Layout.maximumWidth: 280
                            }
                        }
                        ScrollView {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 260
                            clip: true
                            ScrollBar.vertical: SlimScrollBar { }
                            TextArea {
                                id: logArea
                                readOnly: true
                                wrapMode: TextEdit.NoWrap
                                text: diagnosticsPage.diagData.logTail || "(No log loaded — click Refresh)"
                                color: Theme.textSecondary
                                font.family: Theme.monoFont
                                font.pixelSize: 10
                                background: Rectangle {
                                    color: Theme.panelBgDark
                                    radius: Theme.radiusSm
                                    border.color: Theme.borderColor
                                    border.width: 1
                                }
                                // Auto-scroll to the bottom whenever log text is updated.
                                onTextChanged: Qt.callLater(() => { logArea.cursorPosition = logArea.length })
                            }
                        }
                    }
                }
            }
        }
    }

    ThemedDialog {
        id: installUpdateDialog
        title: "Install Update and Restart?"
        acceptText: "INSTALL & RESTART"
        acceptColor: Theme.accentEmerald
        contentItem: Label {
            width: 340
            leftPadding: 20; rightPadding: 20; topPadding: 4; bottomPadding: 12
            text: "MediaFlow will close and open the installer for version "
                  + (updateSection.updater ? updateSection.updater.latestVersion : "")
                  + ". Approve the Windows prompt and leave “Launch MediaFlow” selected to restart."
            color: Theme.textPrimary
            font.pixelSize: Theme.textMd
            wrapMode: Text.WordWrap
        }
        onAccepted: if (updateSection.updater) updateSection.updater.installAndRestart()
    }

    component SettingsPage: Flickable {
        id: pageFlick
        default property alias items: pageColumn.data
        clip: true
        contentWidth: width
        contentHeight: pageColumn.implicitHeight + 36
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: SlimScrollBar { }

        ColumnLayout {
            id: pageColumn
            x: 18
            y: 18
            width: parent.width - 36
            spacing: 14
        }
    }

    component SettingsCard: Rectangle {
        default property alias body: cardLayout.data
        Layout.fillWidth: true
        implicitHeight: cardLayout.implicitHeight + 32
        radius: Theme.radiusLg
        color: Theme.surfaceCard
        border.color: Theme.borderColor
        border.width: 1

        ColumnLayout {
            id: cardLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 10
        }
    }

    component ScreenGridPicker: Flow {
        id: pickerRoot
        property int currentValue: -1
        // Extended Feed keeps "Automatic" as a sensible default; the
        // full-screen timer doesn't (see the Timer instance above) -- an
        // unattended guess there can land the countdown on the wrong
        // screen with no visual cue anything's wrong.
        property bool allowAutomatic: true
        property color selectionColor: Theme.accentBlue
        property bool useCheckBadge: false
        signal valueChosen(int index)

        Layout.fillWidth: true
        spacing: 10

        readonly property var screenItems: {
            // Reference hasSecondaryScreen so connecting/disconnecting a monitor refreshes the grid.
            const _watch = (MediaFlowBackend || {}).hasSecondaryScreen
            let list = pickerRoot.allowAutomatic
                ? [{ index: -1, isAuto: true, shortName: "Automatic", resolution: "Best secondary", isPrimary: false }]
                : []
            const screens = (MediaFlowBackend || {}).availableScreens ? MediaFlowBackend.availableScreens() : []
            for (let i = 0; i < screens.length; i++) {
                list.push({
                    index: screens[i].index,
                    isAuto: false,
                    shortName: screens[i].shortName || settingsRoot.formatDisplayName(screens[i].name),
                    resolution: screens[i].resolution || "",
                    isPrimary: !!screens[i].isPrimary
                })
            }
            return list
        }

        Repeater {
            model: pickerRoot.screenItems
            delegate: Rectangle {
                id: tile
                required property var modelData
                readonly property bool selected: pickerRoot.currentValue === modelData.index
                readonly property color tintBg: Qt.rgba(pickerRoot.selectionColor.r, pickerRoot.selectionColor.g, pickerRoot.selectionColor.b, 0.14)

                width: 124
                height: 122
                radius: Theme.radius
                color: selected ? tintBg : (tileMa.containsMouse ? Theme.surfaceHover : Theme.panelBgDark)
                border.color: selected ? pickerRoot.selectionColor : (tileMa.containsMouse ? Theme.panelBorderStrong : Theme.borderColor)
                border.width: selected ? 2 : 1
                Behavior on color { ColorAnimation { duration: 120 } }

                // Top-right badge: SELECTED pill, emerald check dot, or PRIMARY tag
                Rectangle {
                    visible: tile.selected && !pickerRoot.useCheckBadge
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.margins: 8
                    height: 16; width: selLbl.implicitWidth + 10; radius: Theme.radiusPill
                    color: Qt.rgba(pickerRoot.selectionColor.r, pickerRoot.selectionColor.g, pickerRoot.selectionColor.b, 0.22)
                    Label {
                        id: selLbl
                        anchors.centerIn: parent
                        text: "SELECTED \u2022"
                        color: pickerRoot.selectionColor
                        font.pixelSize: 8; font.bold: true; font.letterSpacing: 0.4
                    }
                }

                Rectangle {
                    visible: tile.selected && pickerRoot.useCheckBadge
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.margins: 8
                    width: 18; height: 18; radius: 9
                    color: pickerRoot.selectionColor
                    BroadcastIcon {
                        anchors.centerIn: parent
                        name: "check"
                        iconSize: 10
                        color: "#FFFFFF"
                    }
                }

                Rectangle {
                    visible: !tile.selected && tile.modelData.isPrimary
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.margins: 8
                    height: 16; width: priLbl.implicitWidth + 10; radius: Theme.radiusPill
                    color: Theme.surfaceRaised
                    border.color: Theme.borderColor; border.width: 1
                    Label {
                        id: priLbl
                        anchors.centerIn: parent
                        text: "PRIMARY"
                        color: Theme.textSecondary
                        font.pixelSize: 8; font.bold: true; font.letterSpacing: 0.4
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: 24
                    anchors.bottomMargin: 10
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 4

                    // Monitor silhouette icon with display number (or dashed auto icon)
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        width: 58; height: 44

                        Canvas {
                            id: monCanvas
                            anchors.fill: parent
                            property bool isAuto: tile.modelData.isAuto
                            property bool isSel: tile.selected
                            property color strokeCol: isSel ? Theme.textPrimary : Theme.textSecondary
                            onIsSelChanged: requestPaint()
                            onStrokeColChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.strokeStyle = strokeCol
                                ctx.lineWidth = 2
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"

                                const bx = 5, by = 3, bw = width - 10, bh = 31, r = 4
                                ctx.beginPath()
                                if (isAuto && ctx.setLineDash)
                                    ctx.setLineDash([4, 3])
                                else if (ctx.setLineDash)
                                    ctx.setLineDash([])
                                ctx.moveTo(bx + r, by)
                                ctx.lineTo(bx + bw - r, by)
                                ctx.quadraticCurveTo(bx + bw, by, bx + bw, by + r)
                                ctx.lineTo(bx + bw, by + bh - r)
                                ctx.quadraticCurveTo(bx + bw, by + bh, bx + bw - r, by + bh)
                                ctx.lineTo(bx + r, by + bh)
                                ctx.quadraticCurveTo(bx, by + bh, bx, by + bh - r)
                                ctx.lineTo(bx, by + r)
                                ctx.quadraticCurveTo(bx, by, bx + r, by)
                                ctx.stroke()

                                // Stand neck & base
                                if (ctx.setLineDash) ctx.setLineDash([])
                                ctx.beginPath()
                                ctx.moveTo(width / 2, by + bh)
                                ctx.lineTo(width / 2, by + bh + 5)
                                ctx.moveTo(width / 2 - 11, by + bh + 6)
                                ctx.lineTo(width / 2 + 11, by + bh + 6)
                                ctx.stroke()
                            }
                        }

                        Label {
                            visible: !tile.modelData.isAuto
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -4
                            text: String(tile.modelData.index + 1)
                            color: tile.selected ? Theme.textPrimary : Theme.textSecondary
                            font.pixelSize: 15
                            font.bold: true
                        }

                        BroadcastIcon {
                            visible: tile.modelData.isAuto
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -4
                            name: "bolt"
                            iconSize: 15
                            color: tile.selected ? pickerRoot.selectionColor : Theme.textSecondary
                        }
                    }

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: tile.modelData.shortName
                        color: tile.selected ? Theme.textPrimary : Theme.textSecondary
                        font.pixelSize: Theme.textSm
                        font.bold: tile.selected || !tile.modelData.isAuto
                        elide: Text.ElideRight
                    }

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: tile.modelData.resolution
                        color: tile.selected && tile.modelData.isAuto ? pickerRoot.selectionColor : Theme.textDim
                        font.family: tile.modelData.isAuto ? Theme.sansFont : Theme.monoFont
                        font.pixelSize: Theme.textXs
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: tileMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pickerRoot.valueChosen(tile.modelData.index)
                }
            }
        }
    }

    // Mirrors ScreenPicker above, bound to the CameraDeviceModel exposed as
    // MediaFlowBackend.cameraDevices (a real QAbstractListModel, unlike
    // ScreenPicker's plain JS array) instead of a screen index.
    component CameraPicker: Rectangle {
        id: camPickerRoot
        property var currentDevice: null
        signal deviceChosen(var device)

        Layout.fillWidth: true; Layout.preferredHeight: 42
        radius: Theme.radius; color: Theme.surfaceInput; border.color: Theme.borderColor; border.width: 1

        DarkComboBox {
            id: camCombo
            anchors.fill: parent; anchors.margins: 4
            textLeftPadding: 8
            fontPixelSize: Theme.textMd
            fontBold: false
            placeholderLabel: "No camera found"
            textRole: "deviceName"
            model: (MediaFlowBackend || {}).cameraDevices || null

            function syncFromCurrent() {
                if (!camPickerRoot.currentDevice || !model) return
                const targetName = camPickerRoot.currentDevice.description || ""
                for (let i = 0; i < model.rowCount(); i++) {
                    if (model.nameAt(i) === targetName) { currentIndex = i; return }
                }
            }
            Component.onCompleted: syncFromCurrent()
            Connections {
                target: camPickerRoot
                function onCurrentDeviceChanged() { camCombo.syncFromCurrent() }
            }

            onActivated: (idx) => {
                const id = model.deviceIdAt(idx)
                camPickerRoot.deviceChosen(model.deviceForId(id))
            }
        }
    }

    component AudioOutputPicker: Rectangle {
        id: audioPickerRoot
        property string currentDeviceId: ""
        signal deviceChosen(string deviceId)

        Layout.fillWidth: true; Layout.preferredHeight: 42
        radius: Theme.radius; color: Theme.surfaceInput; border.color: Theme.borderColor; border.width: 1

        DarkComboBox {
            id: audioCombo
            anchors.fill: parent; anchors.margins: 4
            textLeftPadding: 8
            fontPixelSize: Theme.textMd
            fontBold: false
            placeholderLabel: "No audio output found"
            textRole: "label"
            model: (MediaFlowBackend || {}).audioOutputDevices || []

            function syncFromCurrent() {
                const devices = audioCombo.model || []
                for (let i = 0; i < devices.length; i++) {
                    if (devices[i].id === audioPickerRoot.currentDeviceId) {
                        currentIndex = i
                        return
                    }
                }
                currentIndex = devices.length ? 0 : -1
            }
            Component.onCompleted: syncFromCurrent()
            Connections {
                target: audioPickerRoot
                function onCurrentDeviceIdChanged() { audioCombo.syncFromCurrent() }
            }
            Connections {
                target: MediaFlowBackend
                function onAudioOutputDevicesChanged() { audioCombo.syncFromCurrent() }
            }

            onActivated: (index) => audioPickerRoot.deviceChosen(model[index].id)
        }
    }

    // A small rebindable key button: click to arm it, then press the
    // desired key. Only single letters/digits/function keys (with optional
    // Ctrl/Alt/Shift) are accepted -- arrow keys, Tab, etc. are ignored so a
    // stray press while armed can't silently bind something unusable.
    component ShortcutCapture: Rectangle {
        id: captureRoot
        property string action: ""
        property bool listening: false

        readonly property string currentKey: {
            const keys = (MediaFlowBackend || {}).shortcutKeys
            return keys ? (keys[action] || "") : ""
        }

        width: 96; height: 30; radius: Theme.radiusSm
        color: listening ? Theme.accentSurface : Theme.panelBgDark
        border.color: listening ? Theme.accentBlue : Theme.borderColor

        Label {
            anchors.centerIn: parent
            text: captureRoot.listening ? "Press a key\u2026" : (captureRoot.currentKey || "Unbound")
            color: captureRoot.listening ? "white" : (captureRoot.currentKey ? Theme.textPrimary : Theme.textDim)
            font.family: Theme.monoFont
            font.pixelSize: Theme.textXs; font.bold: true
            elide: Text.ElideRight
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: { captureRoot.listening = true; captureRoot.forceActiveFocus() }
        }

        onActiveFocusChanged: if (!activeFocus) listening = false

        Keys.onPressed: (event) => {
            if (!captureRoot.listening) return
            event.accepted = true

            if (event.key === Qt.Key_Escape) { captureRoot.listening = false; return }
            if (event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete) {
                MediaFlowBackend.setShortcutKey(captureRoot.action, "")
                captureRoot.listening = false
                return
            }
            if (event.key === Qt.Key_Shift || event.key === Qt.Key_Control
                || event.key === Qt.Key_Alt || event.key === Qt.Key_Meta)
                return // modifier alone -- keep listening for the real key

            let parts = []
            if (event.modifiers & Qt.ControlModifier) parts.push("Ctrl")
            if (event.modifiers & Qt.AltModifier) parts.push("Alt")
            if (event.modifiers & Qt.ShiftModifier) parts.push("Shift")

            let keyName = ""
            if (event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12) keyName = "F" + (event.key - Qt.Key_F1 + 1)
            else if (event.key === Qt.Key_Space) keyName = "Space"
            else if (event.text && event.text.trim().length === 1) keyName = event.text.toUpperCase()
            else return // unsupported key (arrows, Tab, ...) -- stay listening

            parts.push(keyName)
            MediaFlowBackend.setShortcutKey(captureRoot.action, parts.join("+"))
            captureRoot.listening = false
        }
    }
}
