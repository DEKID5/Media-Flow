import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import MediaFlow 1.0

Item {
    id: root

    // Internal State
    property string currentView: "segment" // "segment" | "library" | "pins"
    property string selectedCategory: ""
    property string selectedTypeFilter: "all" // "all" | "video" | "image"
    property string mediaSearchText: ""
    property string selectedPinFolderId: ""
    property var selectedPinMediaIds: []

    function refreshPinMediaIds() {
        if (!MediaFlowBackend || !MediaFlowBackend.pinnedFolders || !selectedPinFolderId) {
            selectedPinMediaIds = []
            return
        }
        selectedPinMediaIds = MediaFlowBackend.pinnedFolders.mediaIdsForFolder(selectedPinFolderId)
    }
    onSelectedPinFolderIdChanged: refreshPinMediaIds()

    Connections {
        target: (MediaFlowBackend || {}).pinnedFolders || null
        function onDataChanged() { root.refreshPinMediaIds() }
        function onModelReset() { root.refreshPinMediaIds() }
    }

    Connections {
        target: (MediaFlowBackend || {}).mediaLibrary || null
        function onCategoriesChanged() {
            const categories = MediaFlowBackend.mediaLibrary.categories
            if (root.selectedCategory && categories.indexOf(root.selectedCategory) === -1)
                root.selectedCategory = categories.length > 0 ? categories[0] : ""
        }
    }

    function openPinFolder(folderId) {
        selectedPinFolderId = folderId
        currentView = "pins"
    }

    property string pendingDeletePinId: ""
    function confirmDeletePin(folderId, folderName) {
        pendingDeletePinId = folderId
        deletePinDialog.folderName = folderName
        deletePinDialog.open()
    }

    // Header
    Rectangle {
        id: header
        width: parent.width; height: 60; color: "transparent"
        RowLayout {
            anchors.fill: parent; anchors.margins: 15; spacing: 12

            // View Toggle — pins are a QUICK FETCH sub-view, so that tab stays
            // highlighted while browsing inside a pin folder too.
            Row {
                spacing: 8
                Repeater {
                    model: [
                        { id: "segment", label: "ACTIVE MEDIA", icon: "play" },
                        { id: "library", label: "QUICK FETCH", icon: "folder" }
                    ]
                    Rectangle {
                        readonly property bool isActive: root.currentView === modelData.id || (modelData.id === "library" && root.currentView === "pins")
                        // ACTIVE MEDIA's tab pill picks up the current meeting's
                        // identity color (see Theme.meetingAccent) so the whole
                        // panel visibly ties to Midweek vs. Weekend; QUICK FETCH
                        // stays neutral since pins aren't meeting-specific.
                        readonly property color activeColor: modelData.id === "segment" ? Theme.meetingAccent((MediaFlowBackend || {}).meetingType) : Theme.textPrimary
                        width: 110; height: 32; radius: 16
                        color: isActive ? Qt.rgba(activeColor.r, activeColor.g, activeColor.b, 0.16) : "transparent"
                        border.width: 1; border.color: isActive ? Qt.rgba(activeColor.r, activeColor.g, activeColor.b, 0.4) : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                        RowLayout {
                            anchors.centerIn: parent; spacing: 6
                            BroadcastIcon { name: modelData.icon; iconSize: 12; opacity: parent.parent.isActive ? 1 : 0.5 }
                            Label {
                                text: modelData.label; color: parent.parent.isActive ? parent.parent.activeColor : Theme.textDim
                                font.bold: true; font.pixelSize: 10; font.letterSpacing: 0.5
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.currentView = modelData.id
                                root.selectedPinFolderId = ""
                            }
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Action Buttons
            Row {
                spacing: 8
                // Import Button — file dialog supports multi-select, so an
                // operator can add several images/videos in one pass.
                Rectangle {
                    width: 32; height: 32; radius: Theme.radius
                    color: importBtnMa.containsMouse ? "#12CA8E" : Theme.accentEmerald
                    border.color: "#34D399"; border.width: 1
                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                    BroadcastIcon { anchors.centerIn: parent; name: "plus"; color: "white"; iconSize: 14 }
                    MouseArea {
                        id: importBtnMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (MediaFlowBackend) {
                                MediaFlowBackend.importMediaToFileSystem(root.selectedCategory || "General")
                            }
                        }
                    }
                }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: 15; anchors.rightMargin: 15
            height: 1; color: Theme.panelBorder
        }
    }

    // ── Pinned Folders strip — always visible, so a card from either view
    //    can be dragged onto a pin, and OS files can be dropped onto one too.
    Rectangle {
        id: pinStrip
        anchors.top: header.bottom
        width: parent.width
        // Pins live only in QUICK FETCH (and while browsing inside one) --
        // collapsed to 0 height (not just invisible) so ACTIVE MEDIA's layout
        // closes the gap instead of leaving an empty strip.
        height: visible ? 80 : 0
        visible: root.currentView === "library" || root.currentView === "pins"
        clip: true
        color: "transparent"

        Label {
            anchors.left: parent.left
            anchors.leftMargin: 15
            anchors.top: parent.top
            anchors.topMargin: 2
            text: "COLLECTIONS"
            color: Theme.textSecondary
            font.pixelSize: Theme.textXs
            font.bold: true
            font.letterSpacing: 0.8
        }

        ListView {
            id: pinList
            anchors.fill: parent
            anchors.leftMargin: 15; anchors.rightMargin: 15; anchors.topMargin: 20; anchors.bottomMargin: 4
            orientation: ListView.Horizontal
            spacing: 10
            model: (MediaFlowBackend || {}).pinnedFolders || null

            // pinSlot stays put in the ListView's layout (so the strip
            // doesn't reflow while a chip is mid-drag); pinChip is the part
            // that actually detaches and follows the pointer, mirroring the
            // GridView asset cards' drag idiom below.
            delegate: Item {
                id: pinSlot
                width: 128; height: 52

                Rectangle {
                    id: pinChip
                    anchors.fill: !pinChipMa.drag.active ? parent : undefined
                    width: 128; height: 52; radius: Theme.radius
                    color: root.selectedPinFolderId === model.id
                        ? Theme.accentSurface
                        : (pinDropArea.containsDrag ? "#1A10B981" : (pinChipMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised))
                    border.width: 1
                    border.color: pinDropArea.containsDrag ? Theme.accentEmerald
                        : (root.selectedPinFolderId === model.id ? Theme.accentBlue : Theme.panelBorder)
                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                    Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

                    // Detaches to float above everything while dragging (e.g.
                    // onto the Preview monitor to start folder playback), then
                    // snaps back into its slot on release via the reverted anchor.
                    states: State {
                        when: pinChipMa.drag.active
                        ParentChange { target: pinChip; parent: root }
                    }
                    Drag.active: pinChipMa.drag.active
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    Drag.mimeData: { "application/x-mediaflow-pinfolder": model.id }
                    Drag.dragType: Drag.Automatic

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 8; spacing: 2
                        RowLayout {
                            spacing: 4
                            BroadcastIcon { name: "pin"; iconSize: 12; color: root.selectedPinFolderId === model.id ? Theme.accentBlue : Theme.textSecondary }
                            Label {
                                text: model.name.toUpperCase()
                                Layout.fillWidth: true
                                color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textXs; elide: Text.ElideRight
                                rightPadding: 20
                            }
                        }
                        Label {
                            text: model.count + (model.count === 1 ? " ITEM" : " ITEMS")
                            color: Theme.textDim; font.pixelSize: Theme.textXs; font.bold: true
                        }
                    }

                    // Small drag hint, discoverable on hover.
                    BroadcastIcon {
                        anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: 6
                        name: "expand"; iconSize: 9; color: "white"
                        opacity: pinChipMa.containsMouse && !pinChipMa.drag.active ? 0.45 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }

                    MouseArea {
                        id: pinChipMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        drag.target: pinChip
                        onClicked: root.openPinFolder(model.id)
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 5
                        width: 22; height: 20; radius: Theme.radiusSm
                        color: pinActionsMa.containsMouse ? Theme.surfaceHover : "transparent"
                        z: 2
                        Label {
                            anchors.centerIn: parent
                            text: "..."
                            color: Theme.textSecondary
                            font.bold: true
                            font.pixelSize: Theme.textSm
                        }
                        MouseArea {
                            id: pinActionsMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pinActionsMenu.popup()
                        }
                    }

                    Menu {
                        id: pinActionsMenu
                        background: Rectangle {
                            color: Theme.panelBg
                            radius: Theme.radiusSm
                            border.color: Theme.borderColor
                        }
                        MenuItem {
                            text: "Rename"
                            contentItem: Label {
                                text: parent.text
                                color: Theme.textPrimary
                                leftPadding: 10
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                color: parent.hovered ? Theme.surfaceHover : "transparent"
                            }
                            onTriggered: {
                                renamePinPopup.folderId = model.id
                                renamePinPopup.folderName = model.name
                                renamePinPopup.open()
                            }
                        }
                        MenuItem {
                            text: "Delete"
                            contentItem: Label {
                                text: parent.text
                                color: Theme.accentRed
                                leftPadding: 10
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                color: parent.hovered ? Theme.surfaceHover : "transparent"
                            }
                            onTriggered: root.confirmDeletePin(model.id, model.name)
                        }
                    }

                    // Accepts both an in-app dragged card (text/plain = media id)
                    // and files dropped from Windows Explorer (urls).
                    DropArea {
                        id: pinDropArea
                        anchors.fill: parent
                        onDropped: (drop) => {
                            if (drop.hasUrls) {
                                let paths = []
                                for (let i = 0; i < drop.urls.length; i++) paths.push(drop.urls[i].toString())
                                MediaFlowBackend.importFilesToPinnedFolder(model.id, paths)
                            } else if (drop.hasText && drop.text !== "") {
                                MediaFlowBackend.pinMediaToFolder(model.id, drop.text)
                            }
                        }
                    }
                }
            }

            footer: Rectangle {
                width: 112; height: 52; radius: Theme.radius
                color: newPinMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised
                border.width: 1; border.color: Theme.panelBorder
                ColumnLayout {
                    anchors.centerIn: parent; spacing: 2
                    BroadcastIcon { name: "plus"; iconSize: 14; color: Theme.textSecondary; Layout.alignment: Qt.AlignHCenter }
                    Label { text: "NEW COLLECTION"; color: Theme.textSecondary; font.pixelSize: Theme.textXs; font.bold: true; Layout.alignment: Qt.AlignHCenter }
                }
                MouseArea { id: newPinMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: newPinPopup.open() }
            }
        }
    }

    Popup {
        id: newPinPopup
        anchors.centerIn: Overlay.overlay
        modal: true; focus: true
        width: 260; height: 120
        background: Rectangle { color: Theme.panelBg; radius: Theme.radiusLg; border.color: Theme.borderColor }
        onOpened: { newPinField.text = ""; newPinField.forceActiveFocus() }

        ColumnLayout {
            anchors.fill: parent; anchors.margins: 16; spacing: 10
            Label { text: "NEW COLLECTION"; color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm; font.letterSpacing: 1 }
            TextField {
                id: newPinField
                Layout.fillWidth: true
                placeholderText: "e.g. Baptism Talk"
                color: Theme.textPrimary
                placeholderTextColor: Theme.textDim
                background: Rectangle { color: Theme.surfaceInput; radius: Theme.radiusSm; border.color: newPinField.activeFocus ? Theme.accentBlue : Theme.borderColor }
                onAccepted: createBtn.clicked()
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                PillButton {
                    id: createBtn
                    text: "CREATE"; primary: true; accentColor: Theme.accentBlue
                    implicitWidth: 90; implicitHeight: 32; font.pixelSize: 9
                    onClicked: {
                        if (newPinField.text.trim() !== "" && MediaFlowBackend) {
                            let id = MediaFlowBackend.createPinnedFolder(newPinField.text.trim())
                            newPinPopup.close()
                            root.openPinFolder(id)
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: renamePinPopup
        property string folderId: ""
        property string folderName: ""
        anchors.centerIn: Overlay.overlay
        modal: true; focus: true
        width: 280; height: 132
        background: Rectangle {
            color: Theme.panelBg
            radius: Theme.radiusLg
            border.color: Theme.borderColor
        }
        onOpened: {
            renamePinField.text = folderName
            renamePinField.forceActiveFocus()
            renamePinField.selectAll()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10
            Label {
                text: "RENAME COLLECTION"
                color: Theme.textPrimary
                font.bold: true
                font.pixelSize: Theme.textSm
                font.letterSpacing: 0.6
            }
            TextField {
                id: renamePinField
                Layout.fillWidth: true
                placeholderText: "Collection name"
                placeholderTextColor: Theme.textDim
                color: Theme.textPrimary
                selectByMouse: true
                background: Rectangle {
                    color: Theme.surfaceInput
                    radius: Theme.radiusSm
                    border.color: renamePinField.activeFocus ? Theme.accentBlue : Theme.borderColor
                }
                onAccepted: renamePinSaveButton.clicked()
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                PillButton {
                    text: "CANCEL"
                    accentColor: Theme.textSecondary
                    implicitWidth: 82; implicitHeight: 30
                    onClicked: renamePinPopup.close()
                }
                PillButton {
                    id: renamePinSaveButton
                    text: "SAVE"
                    primary: true
                    accentColor: Theme.accentBlue
                    implicitWidth: 74; implicitHeight: 30
                    enabled: renamePinField.text.trim().length > 0
                    onClicked: {
                        if (MediaFlowBackend)
                            MediaFlowBackend.renamePinnedFolder(renamePinPopup.folderId, renamePinField.text.trim())
                        renamePinPopup.close()
                    }
                }
            }
        }
    }

    ThemedDialog {
        id: deletePinDialog
        property string folderName: ""
        title: "Delete Pin Folder"
        acceptText: "DELETE"; acceptColor: Theme.accentRed
        contentItem: Label {
            text: "Delete “" + deletePinDialog.folderName + "”? Its Quick Fetch category will be removed. The media files themselves will stay on disk."
            color: "white"; font.pixelSize: 12; wrapMode: Text.WordWrap; width: 280
            leftPadding: 20; rightPadding: 20; topPadding: 4; bottomPadding: 12
        }
        onAccepted: {
            if (root.selectedPinFolderId === root.pendingDeletePinId) { root.selectedPinFolderId = ""; root.currentView = "segment" }
            if (MediaFlowBackend) MediaFlowBackend.deletePinnedFolder(root.pendingDeletePinId)
            root.pendingDeletePinId = ""
        }
    }

    // Combined Search + Type Filter row (Quick Fetch + Pins) so media cards get full vertical space
    Rectangle {
        id: typeFilterRow
        anchors.top: pinStrip.bottom
        width: parent.width
        height: visible ? 36 : 0
        visible: root.currentView === "library" || root.currentView === "pins"
        color: "transparent"

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 15
            anchors.rightMargin: 15
            anchors.topMargin: 2
            anchors.bottomMargin: 4
            spacing: 8

            TextField {
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: root.mediaSearchText
                placeholderText: "Search name, folder, or path"
                placeholderTextColor: Theme.textDim
                color: Theme.textPrimary
                selectByMouse: true
                font.pixelSize: Theme.textSm
                background: Rectangle {
                    color: Theme.surfaceInput
                    radius: Theme.radiusSm
                    border.color: parent.activeFocus ? Theme.accentBlue : Theme.borderColor
                }
                onTextEdited: root.mediaSearchText = text
            }

            Row {
                spacing: 4
                Repeater {
                    model: [
                        { id: "all", label: "ALL" },
                        { id: "video", label: "VIDEO" },
                        { id: "image", label: "IMAGE" }
                    ]
                    Rectangle {
                        readonly property bool isActive: root.selectedTypeFilter === modelData.id
                        width: typeLabel.contentWidth + 16; height: 26; radius: 13
                        color: isActive ? Theme.accentBlue : (typeMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised)
                        border.width: 1
                        border.color: isActive ? Theme.accentBlue : Theme.panelBorder
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                        Label {
                            id: typeLabel; anchors.centerIn: parent; text: modelData.label
                            color: isActive ? "white" : Theme.textSecondary
                            font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 0.4
                        }
                        MouseArea {
                            id: typeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectedTypeFilter = modelData.id
                        }
                    }
                }
            }
        }
    }

    // Secondary Header / Categories (Only in Library View — wrapping Flow so no category clips)
    Item {
        id: subHeader
        anchors.top: typeFilterRow.bottom
        width: parent.width
        height: visible ? (categoryFlow.implicitHeight + 8) : 0
        visible: root.currentView === "library"

        Flow {
            id: categoryFlow
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: 15; anchors.rightMargin: 15
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Repeater {
                model: (MediaFlowBackend && MediaFlowBackend.mediaLibrary) ? MediaFlowBackend.mediaLibrary.categories : ["General"]
                delegate: Rectangle {
                    required property string modelData
                    readonly property bool isSelected: root.selectedCategory === modelData
                    width: catLabel.implicitWidth + 22; height: 26; radius: 13
                    color: isSelected ? Theme.accentBlue : (catMa.containsMouse ? Theme.surfaceHover : Theme.surfaceRaised)
                    border.width: 1
                    border.color: isSelected ? Theme.accentBlue : Theme.panelBorder
                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                    Label {
                        id: catLabel; anchors.centerIn: parent; text: modelData.toUpperCase()
                        color: isSelected ? "white" : Theme.textSecondary
                        font.bold: true; font.pixelSize: Theme.textXs; font.letterSpacing: 0.4
                    }
                    MouseArea {
                        id: catMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectedCategory = modelData
                    }
                }
            }
        }
    }

    // Pin folder content header (breadcrumb + add files)
    Rectangle {
        id: pinContentHeader
        anchors.top: typeFilterRow.bottom; width: parent.width; height: 34; color: "transparent"
        visible: root.currentView === "pins" && root.selectedPinFolderId !== ""

        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 15; anchors.rightMargin: 15; spacing: 8
            Rectangle {
                width: 22; height: 22; radius: Theme.radiusSm; color: backMa.containsMouse ? Theme.surfaceHover : "transparent"
                Label { anchors.centerIn: parent; text: "‹"; color: Theme.textPrimary; font.pixelSize: 14; font.bold: true }
                MouseArea { id: backMa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.selectedPinFolderId = "" }
            }
            Label {
                text: MediaFlowBackend && MediaFlowBackend.pinnedFolders ? MediaFlowBackend.pinnedFolders.nameForFolder(root.selectedPinFolderId).toUpperCase() : ""
                color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.textSm; font.letterSpacing: 1
            }
            Item { Layout.fillWidth: true }
            PillButton {
                text: "ADD FILES"; iconName: "plus"; accentColor: Theme.accentBlue
                implicitHeight: 26; implicitWidth: 100; font.pixelSize: Theme.textXs
                onClicked: MediaFlowBackend.browseAndAddFilesToPinnedFolder(root.selectedPinFolderId)
            }
            Rectangle {
                width: 24; height: 24; radius: Theme.radiusSm
                color: deleteHeaderMa.containsMouse ? "#33EF4444" : "#1AEF4444"
                BroadcastIcon { anchors.centerIn: parent; name: "trash"; color: Theme.accentRed; iconSize: 12 }
                MouseArea {
                    id: deleteHeaderMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: root.confirmDeletePin(root.selectedPinFolderId,
                        MediaFlowBackend && MediaFlowBackend.pinnedFolders ? MediaFlowBackend.pinnedFolders.nameForFolder(root.selectedPinFolderId) : "")
                }
            }
        }
    }

    // Grid
    GridView {
        id: grid
        anchors.top: {
            if (root.currentView === "library") return subHeader.bottom
            if (root.currentView === "pins") return pinContentHeader.bottom
            return pinStrip.bottom
        }
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        anchors.topMargin: 12; anchors.leftMargin: 15; anchors.rightMargin: 15
        clip: true
        // Adapts column count to available width instead of a fixed 2
        // columns -- stays at 2 near the panel's minimum width (no
        // regression there) but uses the space properly once the window's
        // wider, instead of just stretching 2 oversized cards.
        readonly property int gridColumns: Math.max(2, Math.floor(width / 180))
        cellWidth: width / gridColumns
        cellHeight: cellWidth * 0.7
        visible: root.currentView !== "pins" || root.selectedPinFolderId !== ""
        cacheBuffer: 100
        reuseItems: true
        ScrollBar.vertical: SlimScrollBar { }

        model: (MediaFlowBackend && MediaFlowBackend.stagedMediaProxy) ? MediaFlowBackend.stagedMediaProxy : null

        // Sync Proxy Filter
        Binding {
            target: (MediaFlowBackend && MediaFlowBackend.stagedMediaProxy) ? MediaFlowBackend.stagedMediaProxy : null
            property: "filterType"
            value: root.currentView === "pins" ? "pinned" : (root.currentView === "segment" ? "segment" : "category")
            when: MediaFlowBackend && MediaFlowBackend.stagedMediaProxy
        }
        Binding {
            target: (MediaFlowBackend && MediaFlowBackend.stagedMediaProxy) ? MediaFlowBackend.stagedMediaProxy : null
            property: "categoryFilter"
            value: root.selectedCategory
            when: MediaFlowBackend && MediaFlowBackend.stagedMediaProxy
        }
        // Only applied in Quick Fetch/Pins (the only views with the type
        // filter row) -- Active Media always shows everything linked to the
        // segment regardless of whatever type was last picked there.
        Binding {
            target: (MediaFlowBackend && MediaFlowBackend.stagedMediaProxy) ? MediaFlowBackend.stagedMediaProxy : null
            property: "typeFilter"
            value: root.currentView === "segment" ? "all" : root.selectedTypeFilter
            when: MediaFlowBackend && MediaFlowBackend.stagedMediaProxy
        }
        Binding {
            target: (MediaFlowBackend && MediaFlowBackend.stagedMediaProxy) ? MediaFlowBackend.stagedMediaProxy : null
            property: "searchText"
            value: root.currentView === "segment" ? "" : root.mediaSearchText
            when: MediaFlowBackend && MediaFlowBackend.stagedMediaProxy
        }
        // Only drives stagedIds while browsing a pin folder -- C++ (selectSegment)
        // remains in control of stagedIds the rest of the time.
        Binding {
            target: (MediaFlowBackend && MediaFlowBackend.stagedMediaProxy) ? MediaFlowBackend.stagedMediaProxy : null
            property: "stagedIds"
            value: root.selectedPinMediaIds
            when: MediaFlowBackend && MediaFlowBackend.stagedMediaProxy && root.currentView === "pins"
        }

        delegate: Item {
            id: delegateRoot
            width: grid.cellWidth; height: grid.cellHeight

            // Reorder target -- delegateRoot stays put at its grid cell while
            // assetCard reparents away during drag (see states below), so
            // this is what a dragged card can actually be dropped onto.
            // Only meaningful in the Active Media (segment) view, where
            // StagedMediaProxyModel now sorts by link order (see
            // StagedMediaProxyModel::lessThan) rather than natural order.
            DropArea {
                anchors.fill: parent
                enabled: root.currentView === "segment"
                onDropped: (drop) => {
                    if (drop.hasText && drop.text !== "" && drop.text !== model.id) {
                        MediaFlowBackend.reorderSegmentMedia(drop.text, model.id)
                    }
                }
            }

            Rectangle {
                id: assetCard
                // Fixed size (not anchors.fill) so it keeps its dimensions once
                // detached from layout anchoring during a drag.
                width: delegateRoot.width - 12; height: delegateRoot.height - 12
                radius: Theme.radius; clip: true; color: Theme.surfaceHover
                border.width: 1; border.color: cardMa.containsMouse ? Theme.panelBorderStrong : "transparent"

                anchors.left: !cardMa.drag.active ? parent.left : undefined
                anchors.top: !cardMa.drag.active ? parent.top : undefined
                anchors.leftMargin: 6
                anchors.topMargin: 6

                // Standard Qt Quick drag idiom: while dragging, reparent to the
                // panel root (so it floats above the grid, unclipped) and let
                // MouseArea.drag.target move it freely; on drop (or release
                // outside a target) it snaps back via the reverted anchors.
                states: State {
                    when: cardMa.drag.active
                    ParentChange { target: assetCard; parent: root }
                    AnchorChanges { target: assetCard; anchors.left: undefined; anchors.top: undefined }
                }
                Drag.active: cardMa.drag.active
                Drag.hotSpot.x: width / 2
                Drag.hotSpot.y: height / 2
                Drag.mimeData: { "text/plain": model.id }
                Drag.dragType: Drag.Automatic

                Image {
                    anchors.fill: parent; fillMode: Image.PreserveAspectCrop; opacity: cardMa.containsMouse ? 0.9 : 0.7
                    asynchronous: true
                    // Caps decode cost to fixed thumbnail dimensions so Qt Quick
                    // never decodes full-resolution 4K/24MP original photos when
                    // width/height evaluate to 0 during delegate instantiation.
                    sourceSize: Qt.size(240, 168)
                    source: model.thumbnailPath || "qrc:/MediaFlow/qml/assets/video_placeholder.png"
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                // The spinner is an endless animation that forces a re-render
                // every frame, so give up after a while (thumbnail generation
                // can fail for audio/corrupt files) and just show the
                // placeholder image underneath; a late thumbnail still replaces it.
                BusyIndicator {
                    id: thumbSpinner
                    property bool gaveUp: false
                    anchors.centerIn: parent
                    width: 32; height: 32
                    visible: model.thumbnailPath === "" && model.type !== "image" && !gaveUp
                    running: visible && Window.active
                    Timer {
                        interval: 20000
                        running: thumbSpinner.visible
                        onTriggered: thumbSpinner.gaveUp = true
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.42; color: "#4D000000" }
                        GradientStop { position: 1.0; color: "#EB05070B" }
                    }
                }

                // Delete/Remove Button
                Rectangle {
                    anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 8
                    width: 26; height: 26; radius: Theme.radius; color: Theme.accentRed
                    opacity: cardMa.containsMouse ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    BroadcastIcon { anchors.centerIn: parent; name: "trash"; color: "white"; iconSize: 12 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.currentView === "segment") {
                                MediaFlowBackend.removeMediaFromSequence(MediaFlowBackend.selectedSegmentId, model.id)
                            } else if (root.currentView === "pins") {
                                MediaFlowBackend.unpinMediaFromFolder(root.selectedPinFolderId, model.id)
                            } else {
                                MediaFlowBackend.removeMedia(model.id)
                            }
                        }
                    }
                }

                Column {
                    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.margins: 12; spacing: 2
                    Label {
                        text: model.name.toUpperCase(); color: Theme.textPrimary
                        font.bold: true; font.pixelSize: Theme.textSm; width: assetCard.width - 24; elide: Text.ElideRight
                    }
                    Row {
                        spacing: 4
                        BroadcastIcon { anchors.verticalCenter: parent.verticalCenter; name: model.type; color: Theme.textDim; iconSize: 10 }
                        Label { text: model.type.toUpperCase(); color: Theme.textSecondary; font.pixelSize: Theme.textXs; font.bold: true }
                        Label { text: " • " + model.category.toUpperCase(); color: Theme.textSecondary; font.pixelSize: Theme.textXs; font.bold: true }
                    }
                }

                // Small drag hint, visible on hover so the gesture is discoverable.
                BroadcastIcon {
                    anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
                    visible: !addBtn.visible
                    name: "pin"; iconSize: 12; color: "white"; opacity: cardMa.containsMouse && !cardMa.drag.active ? 0.6 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                }

                // Explicit "add to segment" action -- a plain click now only
                // previews (see cardMa.onClicked below), so browsing Quick
                // Fetch/Pins for a quick look no longer silently attaches
                // whatever was clicked to the currently selected segment.
                // This button is the deliberate way to actually add it.
                Rectangle {
                    id: addBtn
                    anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
                    width: 26; height: 26; radius: Theme.radius; color: Theme.accentEmerald
                    visible: root.currentView !== "segment" && (MediaFlowBackend || {}).selectedSegmentId
                    opacity: cardMa.containsMouse ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    BroadcastIcon { anchors.centerIn: parent; name: "plus"; color: "white"; iconSize: 12 }
                    MouseArea {
                        id: addBtnMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: MediaFlowBackend.bindMediaToSequence(model.id)
                    }
                    ToolTip.visible: addBtnMa.containsMouse
                    ToolTip.delay: 400
                    ToolTip.text: "Add to selected segment"
                }

                // Quick Stage indicator on hover
                Rectangle {
                    anchors.centerIn: parent
                    width: 74; height: 26; radius: 13
                    color: "#D90A0A0C"
                    border.color: Theme.accentBlue
                    border.width: 1
                    visible: cardMa.containsMouse && !cardMa.drag.active && !addBtn.visible
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    RowLayout {
                        anchors.centerIn: parent; spacing: 4
                        BroadcastIcon { name: "play"; iconSize: 10; color: Theme.accentBlue }
                        Label { text: "STAGE"; color: "white"; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.5 }
                    }
                }

                MouseArea {
                    id: cardMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    drag.target: assetCard
                    onClicked: {
                        // A manual pick always wins over an unattended folder
                        // playlist -- otherwise the next auto-advance would
                        // silently hijack Program (or Preview) back to the
                        // folder right after the operator picked something else.
                        if (MediaFlowBackend.previewPlaylistActive) MediaFlowBackend.stopPreviewPlaylist()
                        if (MediaFlowBackend.livePlaylistActive) MediaFlowBackend.stopLivePlaylist()
                        // Always just preview -- linking to a segment is now a
                        // deliberate action via the "+" button above, not a
                        // side effect of browsing/previewing media.
                        MediaFlowBackend.stageMedia(model.id)
                    }
                }
            }
        }

        footer: Item {
            width: grid.width
            height: (grid.count > 0 && grid.count <= 2) ? 76 : 0
            visible: height > 0
            clip: true

            Rectangle {
                anchors.fill: parent
                anchors.margins: 6
                radius: Theme.radius
                color: "#08FFFFFF"
                border.color: "#1FFFFFFF"
                border.width: 1

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    BroadcastIcon { name: "folder"; iconSize: 16; color: Theme.textDim }
                    Column {
                        spacing: 2
                        Label {
                            text: root.currentView === "segment" ? "DRAG FILES HERE TO LINK" : "DRAG & DROP TO IMPORT"
                            color: Theme.textSecondary; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8
                        }
                        Label {
                            text: "Supports images, videos & audio"
                            color: Theme.textFaint; font.pixelSize: 8
                        }
                    }
                }
            }
        }
    }

    // Empty States
    Column {
        anchors.centerIn: grid; spacing: 10
        visible: grid.visible && grid.count === 0
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 52; height: 52; radius: 12
            color: "#141720"; border.color: "#252936"; border.width: 1
            BroadcastIcon { anchors.centerIn: parent; name: "screen"; iconSize: 22; color: "#64748B" }
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.currentView === "segment" ? "NO MEDIA FOR THIS SEGMENT" : (root.currentView === "pins" ? "THIS PIN IS EMPTY" : "CATEGORY IS EMPTY")
            color: "#71717A"; font.bold: true; font.pixelSize: Theme.textSm; font.letterSpacing: 1
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.currentView === "segment" ? "Link files from QUICK FETCH or import new ones"
                : (root.currentView === "pins" ? "Drag files here from Explorer, drag a card onto this pin, or use ADD FILES" : "Import media using the + button above")
            color: "#52525B"; font.pixelSize: Theme.textXs
        }
    }

    // Quick Fetch: files/folders dragged from Explorer import into the
    // currently selected category.
    DropArea {
        id: libraryDropArea
        anchors.fill: parent
        enabled: root.currentView === "library"
        z: -1   // pin chips / cards keep priority over this catch-all
        keys: ["text/uri-list"]
        onDropped: (drop) => {
            if (!drop.hasUrls) return
            let paths = []
            for (let i = 0; i < drop.urls.length; i++) paths.push(drop.urls[i].toString())
            MediaFlowBackend.importDroppedFiles(root.selectedCategory || "General", paths)
        }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: 2; radius: Theme.radiusLg; z: 50
        color: "#1A10B981"; border.color: Theme.accentEmerald; border.width: 2
        visible: libraryDropArea.containsDrag
        Label {
            anchors.centerIn: parent; text: "DROP FILES OR A FOLDER TO IMPORT"
            color: Theme.accentEmerald; font.bold: true; font.pixelSize: 12; font.letterSpacing: 1
        }
    }

    // Drop straight onto the empty pin-folder content area too, not just the chip.
    DropArea {
        anchors.fill: grid
        enabled: root.currentView === "pins" && root.selectedPinFolderId !== ""
        onDropped: (drop) => {
            if (drop.hasUrls) {
                let paths = []
                for (let i = 0; i < drop.urls.length; i++) paths.push(drop.urls[i].toString())
                MediaFlowBackend.importFilesToPinnedFolder(root.selectedPinFolderId, paths)
            } else if (drop.hasText && drop.text !== "") {
                MediaFlowBackend.pinMediaToFolder(root.selectedPinFolderId, drop.text)
            }
        }
    }

    Column {
        anchors.centerIn: grid; spacing: 12
        visible: root.currentView === "pins" && root.selectedPinFolderId === ""
        BroadcastIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "pin"; iconSize: 40; opacity: 0.15 }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "SELECT A PIN ABOVE"
            color: "#4b5563"; font.bold: true; font.pixelSize: 12; font.letterSpacing: 1
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Or create one with + NEW PIN"
            color: "#374151"; font.pixelSize: 10
        }
    }

    Connections {
        target: MediaFlowBackend || {}
        function onSelectedSegmentIdChanged() {
            if (MediaFlowBackend.selectedSegmentId) {
                root.currentView = "segment"
            }
        }
    }
}
