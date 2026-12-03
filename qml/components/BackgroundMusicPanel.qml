import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MediaFlow 1.0

DockPanel {
    id: bgmRoot
    property var bgmPlayer: BgmStore
    property var bgmController: MediaFlowBackend
    Layout.fillHeight: true
    Layout.minimumHeight: 184
    Layout.preferredHeight: 195
    accentColor: Theme.accentEmerald
    title: "BACKGROUND MUSIC"

    headerTrailing: RowLayout {
        spacing: 6
        Repeater {
            model: [
                { label: "LIBRARY", tab: "library" },
                { label: "ALBUMS", tab: "albums" },
                { label: "PLAYLIST", tab: "playlist" }
            ]
            delegate: Button {
                required property var modelData
                implicitWidth: modelData.tab === "playlist" ? 72 : 66
                implicitHeight: 24
                padding: 0
                contentItem: Label {
                    text: modelData.label
                    color: parent.hovered ? "#FFFFFF" : "#93C5FD"
                    font.family: "Inter"
                    font.pixelSize: Theme.textXs
                    font.bold: true
                    font.letterSpacing: 0.5
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Theme.radius
                    color: parent.hovered ? "#1E293B" : "#151822"
                    border.color: parent.hovered ? Theme.accentBlue : "#283042"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                    Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }
                }
                onClicked: {
                    musicPopup.activeTab = modelData.tab
                    musicPopup.open()
                }
            }
        }
    }

    function fmtMs(ms) {
        if (!ms || ms <= 0) return "0:00"
        let totalSec = Math.floor(ms / 1000)
        let m = Math.floor(totalSec / 60)
        let s = totalSec % 60
        return m + ":" + (s < 10 ? "0" : "") + s
    }

    content: Item {
        anchors.fill: parent
        clip: true

        DropArea {
            id: bgmDropArea
            anchors.fill: parent
            onDropped: (drop) => {
                if (drop.hasUrls) {
                    let paths = []
                    for (let i = 0; i < drop.urls.length; i++) paths.push(drop.urls[i].toString())
                    MediaFlowBackend.addFilesToBgm(paths)
                }
            }
        }

        // Drop feedback overlay
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: Theme.radiusLg
            color: "#1A10B981"
            border.color: Theme.accentEmerald
            border.width: 2
            visible: bgmDropArea.containsDrag
            z: 10

            Label {
                anchors.centerIn: parent
                text: "DROP AUDIO FILES OR A FOLDER"
                color: Theme.accentEmerald
                font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 1
            }
        }

        // ── Top Section: Artwork + Track Details ──
        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: transportRow.top
            anchors.bottomMargin: 6
            spacing: 10

            // ── Artwork Card ──
            Rectangle {
                id: bgmArtworkCard
                Layout.preferredWidth: 58
                Layout.preferredHeight: 58
                Layout.alignment: Qt.AlignVCenter
                radius: Theme.radius
                color: "#12141a"
                border.color: (bgmPlayer || {}).isPlayingBgm ? "#1F4236" : "#222630"
                border.width: 1
                clip: true

                // Fallback vinyl disc
                Rectangle {
                    anchors.centerIn: parent
                    width: 48
                    height: 48
                    radius: Theme.radiusPill
                    visible: ((bgmPlayer || {}).bgmCoverArt || "") === ""
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#1c2b2a" }
                        GradientStop { position: 1; color: "#0c0e12" }
                    }
                    border.color: "#2a363a"
                    border.width: 1

                    RotationAnimation on rotation {
                        from: 0
                        to: 360
                        duration: 8000
                        loops: Animation.Infinite
                        running: bgmRoot.visible && ((bgmPlayer || {}).isPlayingBgm || false)
                    }

                    // Center hub
                    Rectangle {
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        radius: Theme.radius
                        color: "#101e1d"
                        border.color: Theme.accentEmerald
                        border.width: 1
                    }

                    Label {
                        anchors.centerIn: parent
                        text: "\u266B"
                        color: Theme.accentEmerald
                        font.pixelSize: 11
                        font.bold: true
                    }
                }

                // Album Art Image
                Image {
                    anchors.fill: parent
                    source: (bgmPlayer || {}).bgmCoverArt || ""
                    visible: source !== ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 120
                    sourceSize.height: 120
                }

                // Playing equalizer overlay
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 16
                    visible: (bgmPlayer || {}).isPlayingBgm || false
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: "#E00B1015" }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        spacing: 2
                        Repeater {
                            model: [5, 10, 13, 8, 11]
                            delegate: Rectangle {
                                required property int index
                                required property int modelData
                                width: 2
                                height: modelData
                                radius: 1
                                color: index === 2 ? "#D1FAE5" : Theme.accentEmerald
                                SequentialAnimation on height {
                                    loops: Animation.Infinite
                                    running: bgmRoot.visible && ((bgmPlayer || {}).isPlayingBgm || false)
                                    NumberAnimation { to: 3; duration: 170 + index * 26; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: modelData; duration: 210 + index * 22; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                    }
                }
            }

            // ── Track Details Column ──
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                // Line 1: Status badge + Shuffle/Repeat mode buttons
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Rectangle {
                        width: 6; height: 6; radius: 3
                        color: ((bgmPlayer || {}).isPlayingBgm || false) ? Theme.accentEmerald : "#6B7280"
                    }

                    Label {
                        text: ((bgmPlayer || {}).isPlayingBgm || false) ? "NOW PLAYING" : "PAUSED"
                        color: ((bgmPlayer || {}).isPlayingBgm || false) ? Theme.accentEmerald : "#8B95A5"
                        font.family: "Inter"
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 0.7
                    }

                    Label {
                        text: "\u2022"
                        color: "#4B5563"
                        font.pixelSize: 9
                    }

                    Label {
                        Layout.fillWidth: true
                        text: {
                            let total = (bgmPlayer || {}).bgmCount || 0
                            let idx = (bgmPlayer || {}).bgmIndex ?? 0
                            return total > 0 ? ("TRACK " + (idx + 1) + " OF " + total) : "NO TRACKS"
                        }
                        color: "#9CA3AF"
                        font.family: "Inter"
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 0.5
                        elide: Text.ElideRight
                    }

                    // Mini Mode Buttons: Shuffle & Repeat
                    RowLayout {
                        spacing: 4

                        // Shuffle button
                        Rectangle {
                            width: 22; height: 18; radius: 5
                            color: (bgmPlayer || {}).bgmShuffle ? "#1E293B" : (shufMa.containsMouse ? "#222736" : "#151822")
                            border.color: (bgmPlayer || {}).bgmShuffle ? "#3B82F6" : (shufMa.containsMouse ? "#384152" : "#252936")
                            border.width: 1

                            BroadcastIcon {
                                anchors.centerIn: parent
                                name: "shuffle"
                                iconSize: 10
                                color: (bgmPlayer || {}).bgmShuffle ? "#60A5FA" : (shufMa.containsMouse ? "#E5E7EB" : "#8B95A5")
                            }

                            MouseArea {
                                id: shufMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (bgmController || {}).toggleBgmShuffle()
                            }

                            ToolTip.visible: shufMa.containsMouse
                            ToolTip.delay: 300
                            ToolTip.text: (bgmPlayer || {}).bgmShuffle ? "Shuffle: On" : "Shuffle: Off"
                        }

                        // Repeat button
                        Rectangle {
                            width: 22; height: 18; radius: 5
                            readonly property int repMode: (bgmPlayer || {}).bgmRepeatMode || 0
                            color: repMode > 0 ? "#1E293B" : (repMa.containsMouse ? "#222736" : "#151822")
                            border.color: repMode > 0 ? "#3B82F6" : (repMa.containsMouse ? "#384152" : "#252936")
                            border.width: 1

                            BroadcastIcon {
                                anchors.centerIn: parent
                                name: parent.repMode === 2 ? "repeat-1" : "repeat"
                                iconSize: 10
                                color: parent.repMode > 0 ? "#60A5FA" : (repMa.containsMouse ? "#E5E7EB" : "#8B95A5")
                            }

                            MouseArea {
                                id: repMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (bgmController || {}).cycleBgmRepeatMode()
                            }

                            ToolTip.visible: repMa.containsMouse
                            ToolTip.delay: 300
                            ToolTip.text: {
                                let m = (bgmPlayer || {}).bgmRepeatMode || 0
                                return m === 2 ? "Repeat: Single track" : (m === 1 ? "Repeat: All tracks" : "Repeat: Off")
                            }
                        }
                    }
                }

                // Line 2: Track Title with Marquee support for long titles
                Item {
                    id: titleClipItem
                    Layout.fillWidth: true
                    Layout.preferredHeight: 16
                    clip: true

                    Label {
                        id: titleLabel
                        text: ((bgmPlayer || {}).bgmCount || 0) > 0 ? ((bgmPlayer || {}).bgmTrackName || "NO TRACKS") : "NO TRACKS"
                        color: Theme.textPrimary
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 0.2
                        anchors.verticalCenter: parent.verticalCenter

                        readonly property bool overflow: width > titleClipItem.width
                        x: overflow && ((bgmPlayer || {}).isPlayingBgm || false) ? marqueeAnim.marqueeX : 0

                        SequentialAnimation {
                            id: marqueeAnim
                            property real marqueeX: 0
                            running: titleLabel.overflow && ((bgmPlayer || {}).isPlayingBgm || false)
                            loops: Animation.Infinite
                            PauseAnimation { duration: 2500 }
                            NumberAnimation {
                                target: marqueeAnim
                                property: "marqueeX"
                                from: 0
                                to: -(titleLabel.width - titleClipItem.width + 16)
                                duration: Math.max(3000, (titleLabel.width - titleClipItem.width) * 35)
                                easing.type: Easing.Linear
                            }
                            PauseAnimation { duration: 2000 }
                            NumberAnimation {
                                target: marqueeAnim
                                property: "marqueeX"
                                to: 0
                                duration: 500
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }

                // Line 3: Progress Scrubber Bar
                Item {
                    id: progressRow
                    Layout.fillWidth: true
                    Layout.preferredHeight: 10

                    readonly property real ratio: {
                        let d = (bgmPlayer || {}).bgmDurationMs || 0
                        let p = (bgmPlayer || {}).bgmPositionMs || 0
                        return d > 0 ? Math.max(0, Math.min(1, p / d)) : 0
                    }

                    Rectangle {
                        id: progressTrack
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: scrubMa.containsMouse || scrubMa.pressed ? 5 : 3.5
                        radius: 2
                        color: "#22252e"
                        Behavior on height { NumberAnimation { duration: 100 } }

                        Rectangle {
                            id: progressFill
                            height: parent.height
                            radius: parent.radius
                            color: Theme.accentEmerald
                            width: parent.width * progressRow.ratio
                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }
                        }

                        // Thumb knob
                        Rectangle {
                            visible: scrubMa.containsMouse || scrubMa.pressed || ((bgmPlayer || {}).isPlayingBgm || false)
                            width: scrubMa.containsMouse || scrubMa.pressed ? 10 : 7
                            height: width
                            radius: width / 2
                            color: "white"
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.max(0, Math.min(parent.width - width, progressFill.width - width / 2))
                            border.color: "#10B981"
                            border.width: 1
                            Behavior on width { NumberAnimation { duration: 100 } }
                        }
                    }

                    MouseArea {
                        id: scrubMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        function seekTo(x) {
                            let d = (bgmPlayer || {}).bgmDurationMs || 0
                            if (d <= 0)
                                return
                            let r = Math.max(0, Math.min(1, x / width))
                            bgmPlayer.seekBgm(Math.round(r * d))
                        }
                        onPressed: {
                            bgmPlayer.beginBgmSeek()
                            seekTo(mouse.x)
                        }
                        onPositionChanged: {
                            if (pressed)
                                seekTo(mouse.x)
                        }
                        onReleased: {
                            seekTo(mouse.x)
                            bgmPlayer.endBgmSeek()
                        }
                        onCanceled: {
                            bgmPlayer.endBgmSeek()
                        }
                    }
                }

                // Line 4: Timestamps & Volume
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    // Elapsed / Total Duration (Unified)
                    Label {
                        text: fmtMs((bgmPlayer || {}).bgmPositionMs || 0) + " / " + fmtMs((bgmPlayer || {}).bgmDurationMs || 0)
                        color: "#A1A1AA"
                        font.family: "JetBrains Mono"
                        font.pixelSize: Theme.textXs
                        font.features: { "tnum": 1 }
                    }

                    Item { Layout.fillWidth: true }

                    // Dedicated Volume Control on the right
                    RowLayout {
                        spacing: 4

                        BroadcastIcon {
                            name: ((bgmPlayer || {}).bgmVolume || 0) <= 0.01 ? "mute" : "speaker"
                            iconSize: 11
                            color: volMouse.containsMouse ? Theme.accentEmerald : "#8B95A5"

                            MouseArea {
                                id: volMouse
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                property real lastNonZeroVol: 0.6
                                onClicked: {
                                    if (!bgmController) return
                                    if (bgmPlayer.bgmVolume > 0.01) {
                                        lastNonZeroVol = bgmPlayer.bgmVolume
                                        bgmController.bgmVolume = 0.0
                                    } else {
                                        bgmController.bgmVolume = lastNonZeroVol > 0.05 ? lastNonZeroVol : 0.6
                                    }
                                }
                            }

                            ToolTip.visible: volMouse.containsMouse
                            ToolTip.delay: 300
                            ToolTip.text: ((bgmPlayer || {}).bgmVolume || 0) <= 0.01 ? "Unmute" : "Mute"
                        }

                        Rectangle {
                            id: volTrack
                            width: 44
                            height: 3.5
                            radius: 2
                            color: "#252833"

                            Rectangle {
                                height: parent.height
                                radius: parent.radius
                                color: volSliderArea.containsMouse || volSliderArea.pressed ? Theme.accentEmerald : "#717B8C"
                                width: parent.width * Math.max(0, Math.min(1, (bgmPlayer || {}).bgmVolume ?? 0.6))
                            }

                            Rectangle {
                                visible: volSliderArea.containsMouse || volSliderArea.pressed
                                width: 7; height: 7; radius: 3.5
                                color: "white"
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, (parent.width * Math.max(0, Math.min(1, (bgmPlayer || {}).bgmVolume ?? 0.6))) - width / 2))
                            }

                            MouseArea {
                                id: volSliderArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: (mouse) => {
                                    if (pressed && bgmController) {
                                        let r = Math.max(0, Math.min(1, mouse.x / width))
                                        bgmController.bgmVolume = r
                                    }
                                }
                                onClicked: (mouse) => {
                                    if (bgmController) {
                                        let r = Math.max(0, Math.min(1, mouse.x / width))
                                        bgmController.bgmVolume = r
                                    }
                                }
                            }

                            ToolTip.visible: volSliderArea.containsMouse
                            ToolTip.delay: 200
                            ToolTip.text: "Volume: " + Math.round(((bgmPlayer || {}).bgmVolume ?? 0.6) * 100) + "%"
                        }

                        Label {
                            text: Math.round(((bgmPlayer || {}).bgmVolume ?? 0.6) * 100) + "%"
                            color: "#6B7280"
                            font.family: "JetBrains Mono"
                            font.pixelSize: 8
                            font.features: { "tnum": 1 }
                            Layout.preferredWidth: 22
                        }
                    }
                }
            }
        }

        // ── Bottom Transport Row (Pinned firmly to bottom) ──
        RowLayout {
            id: transportRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 4
            height: 34
            spacing: 5

            // Previous Track Button
            BgmButton {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                iconName: "skip-back"
                onClicked: (bgmPlayer || {}).backBgm()
                ToolTip.visible: hovered
                ToolTip.delay: 400
                ToolTip.text: "Previous track"
            }

            // Center Hero PLAY / PAUSE Button
            Button {
                id: playButton
                Layout.fillWidth: true
                Layout.minimumWidth: 70
                Layout.preferredHeight: 34
                onClicked: (bgmPlayer || {}).toggleBgmPlayback()

                contentItem: RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    BroadcastIcon {
                        name: (bgmPlayer || {}).isPlayingBgm ? "pause" : "play"
                        iconSize: 12
                        color: "white"
                    }
                    Label {
                        text: (bgmPlayer || {}).isPlayingBgm ? "PAUSE" : "PLAY"
                        color: "#ffffff"
                        font.family: "Inter"
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 1.0
                    }
                }

                background: Rectangle {
                    radius: Theme.radiusPill
                    color: Theme.isLiquidGlass
                        ? ((bgmPlayer || {}).isPlayingBgm ? Qt.rgba(0.15, 0.35, 0.88, 0.50) : Qt.rgba(0.15, 0.39, 0.92, 0.42))
                        : ((bgmPlayer || {}).isPlayingBgm ? "#1d4ed8" : "#2563eb")
                    border.color: Theme.isLiquidGlass ? "#9960A5FA"
                        : ((bgmPlayer || {}).isPlayingBgm ? "#3b82f6" : "#60a5fa")
                    border.width: 1
                }

                scale: playButton.pressed ? 0.96 : (playButton.hovered ? 1.01 : 1.0)
                Behavior on scale { SpringAnimation { spring: 5; damping: 0.5 } }
            }

            // Next Track Button
            BgmButton {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                iconName: "skip-forward"
                onClicked: (bgmPlayer || {}).nextBgm()
                ToolTip.visible: hovered
                ToolTip.delay: 400
                ToolTip.text: "Next track"
            }

            // Fade Out Button (smooth 2.5s fade to stop)
            BgmButton {
                Layout.preferredWidth: 46
                Layout.preferredHeight: 34
                label: "FADE"
                onClicked: {
                    if (bgmPlayer && bgmPlayer.fadeOutBgm) bgmPlayer.fadeOutBgm(2500)
                    else (bgmPlayer || {}).stopBgm()
                }
                ToolTip.visible: hovered
                ToolTip.delay: 400
                ToolTip.text: "Smooth 2.5s fade out to stop"
            }

            // Stop Button
            BgmButton {
                Layout.preferredWidth: 46
                Layout.preferredHeight: 34
                label: "STOP"
                onClicked: (bgmPlayer || {}).stopBgm()
                ToolTip.visible: hovered
                ToolTip.delay: 400
                ToolTip.text: "Stop playback"
            }
        }
    }

    BgmLibraryPopup {
        id: musicPopup
    }

    component BgmButton: Control {
        id: control
        property string iconName: ""
        property string label: ""
        property bool active: false
        signal clicked()

        hoverEnabled: true

        background: Rectangle {
            radius: Theme.radius
            color: control.active ? Theme.accentSurface : (control.hovered ? Theme.surfaceHover : Theme.panelBgDark)
            border.color: control.active ? Theme.accentBlue : (control.hovered ? Theme.panelBorderStrong : Theme.panelBorder)
            border.width: 1
            Behavior on color { ColorAnimation { duration: Theme.durationFast } }
        }

        contentItem: Item {
            BroadcastIcon {
                visible: control.iconName !== ""
                anchors.centerIn: parent
                name: control.iconName
                iconSize: 13
                color: control.active ? Theme.accentBlue : (control.hovered ? Theme.textPrimary : "#9CA3AF")
            }
            Label {
                visible: control.label !== ""
                anchors.centerIn: parent
                text: control.label
                color: control.hovered ? (control.label === "STOP" ? "#EF4444" : Theme.textPrimary) : "#9CA3AF"
                font.family: "Inter"
                font.pixelSize: Theme.textXs
                font.bold: true
                font.letterSpacing: 0.5
            }
        }

        scale: bgmMa.pressed ? 0.94 : 1.0
        Behavior on scale { SpringAnimation { spring: 6; damping: 0.5 } }

        MouseArea {
            id: bgmMa
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: control.clicked()
        }
    }
}
