import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MediaFlow 1.0

Item {
    id: root
    anchors.fill: parent
    z: 50
    property bool previewMode: false
    property bool zoomMode: false
    visible: previewMode || (MediaFlowBackend || {}).announcementVisible === true

    readonly property string titleText: (MediaFlowBackend || {}).announcementTitle || ""
    readonly property string bodyText: (MediaFlowBackend || {}).announcementText || ""
    readonly property real shortSide: Math.min(width, height)
    readonly property real cardPadding: Math.max(20, Math.min(72, shortSide * 0.055))

    Rectangle {
        x: (parent.width - width) / 2
        y: root.zoomMode ? (parent.height - height) / 2
                         : parent.height - height - parent.height * 0.08
        width: root.zoomMode ? Math.min(parent.width * 0.94, 1600)
                             : Math.min(parent.width - 64, 1120)
        height: root.zoomMode
            ? Math.min(parent.height * 0.88,
                       Math.max(parent.height * 0.42,
                                zoomAnnouncementContent.implicitHeight + root.cardPadding * 2))
            : announcementContent.implicitHeight + 44
        radius: root.zoomMode ? Math.max(18, Math.min(36, root.shortSide * 0.035)) : 16
        color: root.zoomMode ? "#F0101724" : "#E6101724"
        border.color: "#668CA8C8"
        border.width: root.zoomMode ? Math.max(1, root.shortSide * 0.002) : 1

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: root.zoomMode ? Math.max(7, root.shortSide * 0.012) : 7
            radius: parent.radius
            color: Theme.accentBlue
        }

        Column {
            id: announcementContent
            visible: !root.zoomMode
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 34
            anchors.rightMargin: 32
            spacing: 8

            Label {
                width: parent.width
                visible: root.titleText.length > 0
                text: root.titleText
                color: "white"
                font.pixelSize: Math.max(26, root.width * 0.026)
                font.bold: true
                wrapMode: Text.WordWrap
            }
            Label {
                width: parent.width
                visible: root.bodyText.length > 0
                text: root.bodyText
                color: "#E2E8F0"
                font.pixelSize: Math.max(20, root.width * 0.019)
                wrapMode: Text.WordWrap
            }
        }

        ColumnLayout {
            id: zoomAnnouncementContent
            visible: root.zoomMode
            anchors.fill: parent
            anchors.leftMargin: root.cardPadding + Math.max(8, root.shortSide * 0.012)
            anchors.rightMargin: root.cardPadding
            anchors.topMargin: root.cardPadding
            anchors.bottomMargin: root.cardPadding
            spacing: Math.max(12, root.shortSide * 0.025)

            Label {
                Layout.fillWidth: true
                visible: root.titleText.length > 0
                text: root.titleText
                color: "white"
                font.pixelSize: Math.max(28, Math.min(80, root.shortSide * 0.065))
                font.bold: true
                fontSizeMode: Text.Fit
                minimumPixelSize: 22
                wrapMode: Text.WordWrap
                verticalAlignment: Text.AlignVCenter
            }
            Label {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 0
                visible: root.bodyText.length > 0
                text: root.bodyText
                color: "#E2E8F0"
                font.pixelSize: Math.max(22, Math.min(64, root.shortSide * 0.05))
                fontSizeMode: Text.Fit
                minimumPixelSize: 18
                wrapMode: Text.WordWrap
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
