import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "."

ApplicationWindow {
    id: window
    component LocationIcon: Canvas {
        id: icon
        required property string kind
        implicitWidth: 16; implicitHeight: 16
        readonly property string description: kind === "disk" ? "Drive or share root" : "Folder"
        Accessible.role: Accessible.Graphic
        Accessible.name: description
        onKindChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = Theme.muted
            ctx.lineWidth = 1.35
            ctx.lineJoin = "round"
            ctx.beginPath()
            if (icon.kind === "disk") {
                ctx.moveTo(1.5, 8.5); ctx.lineTo(4, 3.5); ctx.lineTo(12, 3.5)
                ctx.lineTo(14.5, 8.5); ctx.lineTo(14.5, 13); ctx.lineTo(1.5, 13); ctx.closePath()
                ctx.moveTo(1.5, 8.5); ctx.lineTo(14.5, 8.5)
                ctx.moveTo(11, 10.8); ctx.lineTo(12, 10.8)
            } else {
                ctx.moveTo(1.5, 13); ctx.lineTo(1.5, 3.5); ctx.lineTo(6, 3.5)
                ctx.lineTo(7.5, 5.5); ctx.lineTo(14.5, 5.5); ctx.lineTo(14.5, 13); ctx.closePath()
            }
            ctx.stroke()
        }
    }
    visible: true
    width: 1480; height: 900
    minimumWidth: 1000; minimumHeight: 620
    title: "MultiDiskSearch"
    color: Theme.window
    font.family: "Segoe UI"; font.pixelSize: 13
    palette.window: "#202020"; palette.windowText: "#dedede"
    palette.base: "#252525"; palette.text: "#dedede"; palette.placeholderText: Theme.muted
    palette.button: "#393939"; palette.buttonText: "#eeeeee"
    palette.highlight: "#456fc7"; palette.highlightedText: "white"
    property int candidateRow: -1
    property var candidatePaths: []
    property string candidateName: ""
    property string candidateOriginal: ""
    readonly property bool compact: width < 1180 || height < 750
    readonly property bool canSearch: backend.connected && (!backend.isStandalone || backend.selectedProjects.length > 0) && !backend.busy && backend.roots.length > 0
    readonly property bool hasResults: backend.rows.length > 0
    readonly property bool relinkComplete: !backend.busy && window.hasResults && backend.unresolvedCount === 0
    readonly property bool reviewFirst: backend.readyCount === 0 && backend.duplicateCount > 0

    function applyFilter(query, category) {
        searchField.text = query
        statusFilter.currentIndex = statusFilter.find(category)
        backend.setFilter(query, category)
    }

    function runSearch() {
        applyFilter("", "All clips")
        backend.find()
    }

    component PathField: TextField {
        readOnly: true
        selectByMouse: true
        Layout.fillWidth: true
        color: Theme.text
        selectionColor: Theme.accent
        selectedTextColor: Theme.window
        background: Rectangle {
            radius: Theme.radius; color: Theme.card
            border.color: parent.activeFocus ? Theme.accent : Theme.border
        }
    }
    onClosing: function(close) {
        if (backend.busy) { backend.stop(); close.accepted = false }
    }

    PanelDialog {
        id: standaloneDialog
        objectName: "standaloneDialog"
        title: "Standalone mode"
        anchors.centerIn: parent
        width: 560; modal: true; focus: true; footer: null
        onOpened: { detailsScroll.contentItem.contentY = 0; standaloneToggle.forceActiveFocus() }
        contentItem: ColumnLayout {
            spacing: 14
            RowLayout {
                Switch {
                    id: standaloneToggle
                    objectName: "standaloneToggle"
                    text: "Launch from Windows"
                    checked: backend.standaloneEnabled
                    onToggled: backend.setStandalone(checked)
                    hoverEnabled: true
                    padding: 4; spacing: 9
                    indicator: Rectangle {
                        implicitWidth: 36; implicitHeight: 20; radius: 10
                        x: standaloneToggle.leftPadding; y: (standaloneToggle.height - height) / 2
                        color: standaloneToggle.checked ? "#456fc7" : "#454c56"
                        border.color: standaloneToggle.visualFocus ? Theme.accent : color
                        Rectangle {
                            width: 14; height: 14; radius: 7; y: 3
                            x: standaloneToggle.checked ? 19 : 3
                            color: Theme.text
                        }
                    }
                    contentItem: Text {
                        leftPadding: standaloneToggle.indicator.width + standaloneToggle.spacing
                        text: standaloneToggle.text
                        font: standaloneToggle.font; color: Theme.text; verticalAlignment: Text.AlignVCenter
                    }
                }
            }
            ScrollView {
                id: detailsScroll
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(detailsColumn.implicitHeight, window.height - 244)
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                Column {
                    id: detailsColumn
                    width: detailsScroll.availableWidth - 15
                    spacing: 14
                    Label {
                        width: parent.width; color: Theme.text; wrapMode: Text.Wrap
                        text: backend.standaloneSummary
                    }
                    Repeater {
                        model: backend.standaloneDetails
                        Column {
                            required property var modelData
                            width: detailsColumn.width; spacing: 4
                            Label { text: modelData.title; font.weight: Font.DemiBold; color: Theme.text }
                            Label { text: modelData.body; width: parent.width; wrapMode: Text.Wrap; color: Theme.muted }
                        }
                    }
                }
            }
            ActionButton { Layout.alignment: Qt.AlignRight; text: "Close"; onClicked: standaloneDialog.close() }
        }
    }
    ProjectQueue { id: queue }
    FolderDialog {
        id: backupFolder
        title: "Choose a project backup folder"
        onAccepted: { confirmation.close(); backend.saveQueue(selectedFolder) }
    }
    PanelDialog {
        id: confirmation
        objectName: "confirmQueue"
        title: "Relink and save projects?"
        anchors.centerIn: parent; width: 540; modal: true; focus: true
        footer: null
        contentItem: ColumnLayout {
            spacing: 14
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.text
                text: "Resolve will relink " + backend.readyCount + " ready clips and save each affected project in place. Unmatched clips stay offline. Keep Resolve idle until the queue finishes."
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
                text: "“Back up first” creates a .drp file for each affected project before changing it. Stopping finishes the current project."
            }
            RowLayout {
                Item { Layout.fillWidth: true }
                ActionButton { text: "Cancel"; onClicked: confirmation.close() }
                ActionButton { objectName: "applyQueue"; text: "Relink and save"; onClicked: { confirmation.close(); backend.saveQueue("") } }
                ActionButton { text: "Back up first…"; accent: true; onClicked: backupFolder.open() }
            }
        }
    }
    FolderDialog { id: folderDialog; title: "Choose a media disk or folder"; onAccepted: backend.addLocation(selectedFolder) }
    FolderDialog { id: indexFolderDialog; title: "Choose a local folder for the file index"; onAccepted: backend.setIndexFolder(selectedFolder) }
    PanelDialog {
        id: updatesDialog
        objectName: "updatesDialog"
        title: "Software update"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(600, window.width - 42)
        height: Math.min(backend.updateVersion.length > 0 ? 480 : 235, window.height - 42)
        modal: true; focus: true
        closePolicy: Popup.CloseOnEscape
        footer: null
        contentItem: ColumnLayout {
            spacing: 12
            Label {
                text: backend.updateStatus || "Check for a new version."
                font.pixelSize: 19; font.weight: Font.DemiBold
                color: Theme.text; Layout.fillWidth: true; wrapMode: Text.Wrap
                Accessible.role: Accessible.StaticText
            }
            Label {
                text: "Installed version " + backend.appVersion
                      + (backend.updateVersion ? "   ·   Available version " + backend.updateVersion : "")
                      + (backend.updateSize ? "   ·   " + backend.updateSize : "")
                color: Theme.muted; Layout.fillWidth: true; wrapMode: Text.Wrap
            }
            ProgressBar {
                visible: backend.updateChecking
                Layout.fillWidth: true
                indeterminate: !backend.updateDownloading
                value: backend.updateProgress
                Accessible.name: "Update progress"
            }
            Label {
                visible: backend.updateDownloading
                text: Math.round(backend.updateProgress * 100) + "%"
                color: Theme.muted; Layout.alignment: Qt.AlignRight
            }
            Label {
                visible: backend.updateVersion.length > 0
                text: "Release notes"
                font.weight: Font.DemiBold; color: Theme.text
            }
            ScrollView {
                visible: backend.updateVersion.length > 0
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 50
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                TextArea {
                    text: backend.updateNotes || "No release notes were provided."
                    Accessible.name: "Release notes"
                    readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: Theme.text; padding: 12; rightPadding: 20
                    background: Rectangle { color: Theme.window; radius: Theme.radius; border.color: Theme.border }
                }
            }
            Item { visible: !backend.updateVersion; Layout.fillHeight: true }
            Label {
                visible: backend.updateVersion.length > 0 && !backend.updateChecking
                text: backend.updateCanInstall
                      ? "Windows will ask for approval. MultiDiskSearch closes while setup installs the update."
                      : "Open the release page to download the update."
                color: Theme.muted; Layout.fillWidth: true; wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    visible: backend.updateUrl.length > 0
                    text: "View on GitHub"; padding: 8
                    onClicked: Qt.openUrlExternally(backend.updateUrl)
                }
                Item { Layout.fillWidth: true }
                ActionButton { text: "Close"; padding: 8; onClicked: updatesDialog.close() }
                ActionButton {
                    visible: backend.updateDownloading
                    text: "Cancel download"; padding: 8
                    onClicked: backend.cancelUpdateDownload()
                }
                ActionButton {
                    objectName: "installUpdate"
                    visible: backend.updateCanInstall && !backend.updateChecking
                    text: "Download and install"; padding: 8; accent: true
                    onClicked: backend.installUpdate()
                }
                ActionButton {
                    visible: !backend.updateVersion && !backend.updateChecking
                    text: "Check again"; padding: 8; accent: true
                    onClicked: backend.checkForUpdates()
                }
            }
        }
    }
    PanelDialog {
        id: indexDialog
        objectName: "indexDialog"
        title: "Settings"
        width: Math.min(window.width - 60, 920)
        anchors.centerIn: parent
        readonly property int tileRows: Math.max(1, Math.ceil(backend.roots.length / 3))
        height: Math.min(window.height - 60, 820, Math.max((window.compact ? 374 : 416) + tileRows * 66,
                         accessLoader.status === Loader.Ready ? 620 : 0))
        padding: window.compact ? 12 : 20
        topPadding: 0; bottomPadding: 0
        modal: true; standardButtons: Dialog.Close
        function syncSettings() {
            backend.refreshIndexUsage()
            if (backend.mcpPanel) backend.refreshMcpAccess()
        }
        onOpened: syncSettings()
        Timer { interval: 2000; running: indexDialog.visible; repeat: true; onTriggered: indexDialog.syncSettings() }
        header: Item {
            implicitHeight: window.compact ? 54 : 64
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: indexDialog.padding; anchors.rightMargin: indexDialog.padding
                spacing: 12
                Label { text: "Settings"; font.pixelSize: 18; font.weight: Font.DemiBold; color: Theme.text }
                Label { text: "v" + backend.appVersion; color: Theme.muted; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                SettingsLink {
                    objectName: "standaloneButton"
                    visible: backend.integration
                    Layout.alignment: Qt.AlignLeft
                    text: "Standalone mode"
                    stateText: backend.standaloneEnabled ? "On" : "Off"
                    stateColor: backend.standaloneEnabled ? Theme.accent : Theme.muted
                    onClicked: standaloneDialog.open()
                }
                ActionButton {
                    padding: 8
                    text: backend.updateChecking ? "Update progress…" : backend.updateVersion ? "Update available…" : "Check for updates"
                    onClicked: {
                        updatesDialog.open()
                        if (!backend.updateVersion && !backend.updateChecking)
                            backend.checkForUpdates()
                    }
                }
            }
        }
        ColumnLayout {
            anchors.fill: parent; spacing: window.compact ? 6 : 10
            TabBar {
                id: settingsTabs
                objectName: "settingsTabs"
                Layout.fillWidth: true
                spacing: 2
                leftPadding: 6
                topPadding: 4
                background: Item {
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 1; color: "#596574"
                    }
                }
                component SettingsTab: TabButton {
                    id: tab
                    property string stateText: ""
                    property color dotColor: Theme.muted
                    width: Math.max(90, implicitWidth)
                    horizontalPadding: 14
                    implicitHeight: 36
                    Accessible.name: tab.stateText ? tab.text + ", " + tab.stateText : tab.text
                    contentItem: RowLayout {
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            visible: !!tab.stateText
                            implicitWidth: 7; implicitHeight: 7; radius: 4; color: tab.dotColor
                        }
                        Label {
                            text: tab.text; color: tab.checked || tab.hovered || tab.visualFocus ? Theme.text : Theme.muted
                            font.weight: Font.DemiBold
                            verticalAlignment: Text.AlignVCenter
                            Rectangle {
                                visible: tab.visualFocus
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 6 }
                                height: 1; color: Theme.accent
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    background: Item {
                        clip: true
                        Rectangle {
                            objectName: "settingsTabOutline"
                            anchors { top: parent.top; left: parent.left; right: parent.right }
                            anchors.topMargin: tab.checked ? 0 : 4
                            height: parent.height - anchors.topMargin + Theme.radius
                            radius: Theme.radius
                            color: tab.checked ? Theme.panel : "transparent"
                            border.color: tab.checked ? "#596574" : "#46505C"
                        }
                    }
                }
                SettingsTab { text: "Index" }
                Repeater {
                    model: accessLoader.status === Loader.Ready ? 1 : 0
                    SettingsTab {
                        objectName: "mcpTab"
                        text: "MCP Access"
                        stateText: backend.mcpReadError ? "Settings unavailable" : !backend.mcpEnabled ? "Off"
                                   : backend.mcpBlocked ? "Read-only" : "Relinking allowed"
                        dotColor: backend.mcpReadError ? Theme.warning : !backend.mcpEnabled ? Theme.muted
                                  : backend.mcpBlocked ? Theme.accent : Theme.warning
                    }
                }
            }
            StackLayout {
                currentIndex: settingsTabs.currentIndex
                Layout.fillWidth: true; Layout.fillHeight: true
                ColumnLayout {
                    spacing: window.compact ? 6 : 10
                    RowLayout {
                        Layout.fillWidth: true; spacing: 12
                        Label { text: "Duplicate files"; color: Theme.text }
                        ChoiceBox {
                            id: duplicateChoice
                            objectName: "duplicateChoice"
                            Layout.fillWidth: true; Layout.preferredWidth: 260
                            model: ["Review manually", "Closest folder match"]
                            currentIndex: backend.duplicatePolicy === "closest" ? 1 : 0
                            enabled: !backend.busy
                            Accessible.name: "Multiple matches"
                            Accessible.description: ToolTip.text
                            ToolTip.visible: (hovered || visualFocus) && !popup.visible
                            ToolTip.text: "Applies on the next search. Ties and paths with no matching folders require review."
                            onActivated: backend.setDuplicatePolicy(currentIndex === 1 ? "closest" : "manual")
                        }
                        Label { text: "Search workers"; color: Theme.text; Layout.leftMargin: 14 }
                        ChoiceBox {
                            id: workerChoice
                            objectName: "workerChoice"
                            model: ["Auto", "1", "2", "3", "4", "5", "6", "7", "8"]
                            currentIndex: backend.maxWorkers
                            enabled: !backend.busy
                            Accessible.name: "Search workers"
                            Layout.fillWidth: true; Layout.preferredWidth: 160
                            Accessible.description: ToolTip.text
                            ToolTip.visible: (hovered || visualFocus) && !popup.visible
                            ToolTip.text: "Auto balances searches across disks and network shares. A number sets a manual limit."
                            onActivated: backend.configureSearch(backend.searchScope, backend.searchMethod, currentIndex)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: "Index folder"; font.weight: Font.DemiBold; color: Theme.text; Layout.fillWidth: true }
                        Label {
                            objectName: "indexDiskUsage"
                            text: backend.indexDiskSize + " on disk"
                            color: Theme.muted; font.pixelSize: 12
                            ToolTip.visible: diskUsageHover.hovered
                            ToolTip.text: "Includes the database, SQLite working files and recovery backups in the selected index folder."
                            HoverHandler { id: diskUsageHover }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        TextField {
                            text: backend.indexFolder; readOnly: true; selectByMouse: true
                            Layout.fillWidth: true; implicitHeight: 40; padding: 10
                            color: Theme.text; selectionColor: Theme.accent; selectedTextColor: Theme.window
                            background: Rectangle { radius: Theme.radius; color: Theme.card; border.color: parent.activeFocus ? Theme.accent : Theme.border }
                        }
                        ActionButton { text: "Choose folder…"; enabled: !backend.busy; onClicked: indexFolderDialog.open() }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 12
                        CheckBox {
                        text: "Update the index while MultiDiskSearch is open"
                        checked: backend.autoIndexEnabled
                        onToggled: backend.setAutoIndex(checked)
                        padding: 0; implicitHeight: 32
                        indicator: Rectangle {
                            width: 18; height: 18; radius: 4; y: (parent.height - height) / 2
                            color: parent.checked ? Theme.accent : Theme.card
                            border.color: Theme.border
                            Rectangle {
                                anchors.fill: parent; anchors.margins: -3
                                radius: 6; color: "transparent"; border.color: Theme.accent
                                visible: parent.parent.visualFocus
                            }
                            Canvas {
                                anchors.centerIn: parent; width: 12; height: 12; visible: parent.parent.checked
                                onVisibleChanged: requestPaint()
                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.reset(); ctx.strokeStyle = Theme.window; ctx.lineWidth = 2
                                    ctx.beginPath(); ctx.moveTo(1, 6); ctx.lineTo(4.5, 9); ctx.lineTo(11, 2); ctx.stroke()
                                }
                            }
                        }
                        contentItem: Text { text: parent.text; leftPadding: 26; color: Theme.text; font: parent.font; verticalAlignment: Text.AlignVCenter }
                        }
                        Label {
                            text: backend.autoIndexStatus; color: Theme.muted; font.pixelSize: 12
                            elide: Text.ElideRight; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight
                            ToolTip.visible: autoStatusHover.hovered; ToolTip.text: text
                            HoverHandler { id: autoStatusHover }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border; Layout.topMargin: 4; Layout.bottomMargin: 4 }
                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: "Indexed locations"; font.weight: Font.DemiBold; color: Theme.text }
                        Label { text: backend.roots.length; font.pixelSize: 12; color: Theme.muted }
                        Item { Layout.fillWidth: true }
                        ActionButton {
                            readonly property bool refreshing: backend.busy && backend.phase === "Refreshing file index"
                            text: refreshing ? "Stop refresh" : "Refresh all"
                            padding: 8; accent: !refreshing
                            enabled: refreshing || (!backend.busy && backend.roots.length > 0)
                            onClicked: refreshing ? backend.stop() : backend.refreshIndex()
                        }
                        ActionButton {
                            id: indexActions
                            objectName: "indexActions"
                            text: "More actions…"; padding: 8
                            Accessible.name: "More index actions"
                            onClicked: indexMenu.open()
                            Menu {
                                id: indexMenu
                                objectName: "indexMenu"
                                x: indexActions.width - width; y: indexActions.height + 4
                                width: 180
                                background: Rectangle { color: Theme.panel; radius: Theme.radius; border.color: Theme.border }
                                component IndexAction: MenuItem {
                                    id: entry
                                    implicitHeight: 36
                                    contentItem: Label {
                                        text: entry.text; verticalAlignment: Text.AlignVCenter
                                        color: entry.enabled ? Theme.text : Theme.muted
                                    }
                                    background: Rectangle {
                                        color: entry.highlighted ? Theme.card : "transparent"
                                        radius: Theme.radius
                                    }
                                }
                                IndexAction {
                                    text: "Rebuild index"
                                    enabled: !backend.busy && backend.roots.length > 0
                                    onTriggered: backend.rebuildIndex()
                                }
                                IndexAction {
                                    text: "Refresh details"
                                    enabled: backend.indexErrors.length > 0
                                    onTriggered: detailsDialog.showDetails(true)
                                }
                            }
                        }
                    }
                    GridView {
                        id: indexedLocations
                        objectName: "indexedLocations"
                        Layout.fillWidth: true; Layout.fillHeight: true
                        model: backend.rootsModel; clip: true
                        readonly property int columns: Math.max(1, Math.floor((width - 10) / 266))
                        cellWidth: Math.floor((width - 10) / columns)
                        cellHeight: 66
                        Label {
                            visible: indexedLocations.count === 0
                            anchors.centerIn: parent; color: Theme.muted
                            text: "Add a disk or folder in Search locations to start indexing."
                        }
                        ScrollBar.vertical: ScrollBar {
                            policy: indexedLocations.contentHeight > indexedLocations.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                        }
                        delegate: Item {
                            id: tile
                            required property var entry
                            required property int index
                            width: indexedLocations.cellWidth; height: indexedLocations.cellHeight
                            readonly property string details: [entry.name, indexedIcon.description, entry.path, entry.indexDetail,
                                                               entry.watchState, entry.scanState, entry.scanDetail].filter(Boolean).join("\n")
                            Rectangle {
                                anchors.fill: parent; anchors.rightMargin: 6; anchors.bottomMargin: 6
                                radius: Theme.radius; color: Theme.card
                                HoverHandler { id: tileHover }
                                ToolTip.visible: tileHover.hovered && !refreshTile.hovered
                                ToolTip.delay: 400
                                ToolTip.text: tile.details
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 0
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 6
                                            LocationIcon { id: indexedIcon; kind: tile.entry.locationKind }
                                            Label {
                                                text: tile.entry.name; font.weight: Font.DemiBold; color: Theme.text
                                                elide: Text.ElideRight; Layout.fillWidth: true
                                            }
                                            Label {
                                                text: tile.entry.scanState; font.pixelSize: 11; Layout.maximumWidth: 86; elide: Text.ElideRight
                                                color: ["Offline", "Incomplete", "Stopped"].includes(text) ? Theme.warning : text === "Ready" ? Theme.success : Theme.accent
                                            }
                                        }
                                        Label {
                                            text: tile.entry.path; font.pixelSize: 12; color: Theme.muted
                                            elide: Text.ElideMiddle; Layout.fillWidth: true
                                        }
                                        Label {
                                            text: [tile.entry.indexDetail.split(" · ")[0], tile.entry.watchState].filter(Boolean).join(" · ")
                                            font.pixelSize: 12; color: Theme.muted; elide: Text.ElideRight; Layout.fillWidth: true
                                        }
                                    }
                                    ActionButton {
                                        id: refreshTile
                                        text: "Refresh"; padding: 6; font.pixelSize: 12
                                        Accessible.name: "Refresh " + tile.entry.name + " " + tile.entry.path
                                        Accessible.description: tile.details
                                        ToolTip.visible: hovered || visualFocus; ToolTip.delay: 400; ToolTip.text: tile.details
                                        enabled: !backend.busy; onClicked: backend.refreshLocation(tile.index)
                                    }
                                }
                            }
                        }
                    }
                }
                Loader {
                    id: accessLoader
                    source: backend.mcpPanel
                    Layout.fillWidth: true; Layout.fillHeight: true
                }
            }
        }
    }
    Connections {
        target: backend
        function onCandidatesReady(paths, row) {
            window.candidatePaths = paths; window.candidateRow = row
            const clip = backend.rows[row]
            window.candidateName = clip.name
            window.candidateOriginal = clip.old
            candidates.currentIndex = paths.indexOf(clip.target)
            candidateDialog.open()
        }
    }
    PanelDialog {
        id: candidateDialog
        objectName: "candidateDialog"
        anchors.centerIn: parent; width: Math.min(window.width - 80, 980)
        height: Math.min(window.height - 44, 226 + Math.min(6, window.candidatePaths.length) * 108)
        title: "Choose a source"
        modal: true
        onOpened: {
            candidates.forceActiveFocus()
            backend.loadCandidatePreviews()
        }
        onClosed: backend.cancelCandidatePreviews()
        function useSelection() {
            if (candidates.currentIndex < 0)
                return
            backend.chooseCandidate(window.candidateRow, window.candidatePaths[candidates.currentIndex])
            close()
        }
        footer: Item {
            implicitHeight: sourceActions.implicitHeight + 16
            RowLayout {
                id: sourceActions
                anchors.top: parent.top; anchors.right: parent.right; anchors.rightMargin: 20
                spacing: 8
                ActionButton { text: "Copy selected path"; enabled: candidates.currentIndex >= 0; onClicked: backend.copyPath(window.candidatePaths[candidates.currentIndex]) }
                ActionButton { text: "Cancel"; onClicked: candidateDialog.close() }
                ActionButton { text: "Use selected source"; accent: true; enabled: candidates.currentIndex >= 0; onClicked: candidateDialog.useSelection() }
            }
        }
        ColumnLayout {
            anchors.fill: parent; spacing: 10
            Label {
                text: window.candidatePaths.length + " files named " + window.candidateName + ". Compare folders and file details to verify the source."
                color: Theme.text; Layout.fillWidth: true; elide: Text.ElideRight
            }
            RowLayout {
                Layout.fillWidth: true
                Label { text: "Original"; color: Theme.muted }
                PathField { text: window.candidateOriginal; Accessible.name: "Original source path" }
                ActionButton { text: "Copy original"; padding: 8; onClicked: backend.copyPath(window.candidateOriginal) }
            }
            ListView {
                id: candidates
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true; model: backend.candidateModel; spacing: 6
                Keys.onReturnPressed: candidateDialog.useSelection()
                Keys.onEnterPressed: candidateDialog.useSelection()
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    required property var entry
                    required property int index
                    width: ListView.view.width - 12; height: 100; text: entry.path
                    highlighted: candidates.currentIndex === index
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: highlighted
                    Accessible.name: entry.path
                    Accessible.description: entry.metadata || "Loading file details"
                    hoverEnabled: true
                    indicator: Rectangle {
                        x: 12; anchors.verticalCenter: parent.verticalCenter
                        width: 18; height: 18; radius: 9; color: "transparent"
                        border.color: parent.highlighted ? Theme.accent : Theme.muted
                        Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: Theme.accent; visible: parent.parent.highlighted }
                    }
                    contentItem: Item {
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 30; spacing: 14
                            Rectangle {
                                Layout.preferredWidth: 140; Layout.preferredHeight: 78
                                radius: 4; color: Theme.window; clip: true
                                Image {
                                    id: candidatePreview
                                    anchors.fill: parent; anchors.margins: 2
                                    source: entry.thumbnail; asynchronous: true; fillMode: Image.PreserveAspectFit
                                }
                                Canvas {
                                    anchors.centerIn: parent; width: 44; height: 44
                                    visible: candidatePreview.status !== Image.Ready
                                    anchors.verticalCenterOffset: -8
                                    property string mediaKind: entry.mediaKind
                                    onMediaKindChanged: requestPaint()
                                    onVisibleChanged: if (visible) requestPaint()
                                    Accessible.role: Accessible.Graphic
                                    Accessible.name: ({video: "Video file", audio: "Audio file", image: "Image file", other: "Other file"})[mediaKind]
                                    Accessible.description: entry.loading ? "Preview loading" : ""
                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.reset()
                                        ctx.scale(width / 24, height / 24)
                                        ctx.lineWidth = 1.55
                                        ctx.lineCap = "round"
                                        ctx.lineJoin = "round"
                                        ctx.strokeStyle = ({video: "#9cb9ff", audio: "#a1d4c5", image: "#cfbbec", other: "#b7c1ce"})[mediaKind]

                                        function outline(points, closed) {
                                            ctx.beginPath()
                                            ctx.moveTo(points[0][0], points[0][1])
                                            for (let i = 1; i < points.length; i++)
                                                ctx.lineTo(points[i][0], points[i][1])
                                            if (closed)
                                                ctx.closePath()
                                            ctx.stroke()
                                        }

                                        if (mediaKind === "video") {
                                            ctx.beginPath()
                                            ctx.roundedRect(3, 5, 18, 14, 2, 2)
                                            ctx.stroke()
                                            outline([[8, 5], [8, 19]], false)
                                            outline([[16, 5], [16, 19]], false)
                                            for (const y of [10, 14]) {
                                                outline([[3, y], [8, y]], false)
                                                outline([[16, y], [21, y]], false)
                                            }
                                        } else if (mediaKind === "audio") {
                                            const heights = [2.5, 5, 7.5, 9.5, 6.5, 4.5, 2]
                                            ctx.beginPath()
                                            for (let i = 0; i < heights.length; i++) {
                                                const x = 3 + 3 * i
                                                ctx.moveTo(x, 12 - heights[i])
                                                ctx.lineTo(x, 12 + heights[i])
                                            }
                                            ctx.stroke()
                                        } else if (mediaKind === "image") {
                                            ctx.beginPath()
                                            ctx.roundedRect(2.5, 3.5, 19, 17, 2, 2)
                                            ctx.stroke()
                                            ctx.beginPath()
                                            ctx.arc(8.5, 8.5, 1.7, 0, Math.PI * 2)
                                            ctx.stroke()
                                            outline([[3, 17.2], [8.1, 13], [11, 15.4], [16.6, 10.5], [21, 14.5]], false)
                                        } else {
                                            outline([[5, 2.5], [14, 2.5], [19, 7.5], [19, 21.5], [5, 21.5]], true)
                                            outline([[14, 2.5], [14, 7.5], [19, 7.5]], false)
                                            outline([[8.5, 13], [15.5, 13]], false)
                                            outline([[8.5, 16.5], [14, 16.5]], false)
                                        }
                                    }
                                }
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 5
                                    visible: candidatePreview.status !== Image.Ready
                                    text: entry.loading || candidatePreview.status === Image.Loading ? "Loading preview" : "No preview"
                                    font.pixelSize: 11; color: Theme.muted
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                Label { text: entry.folder; font.weight: Font.DemiBold; color: Theme.text; elide: Text.ElideRight; Layout.fillWidth: true }
                                Label { text: entry.path; color: Theme.muted; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                Label { text: entry.metadata || "Loading file details"; color: Theme.muted; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                        }
                    }
                    background: Rectangle {
                        radius: Theme.radius
                        color: parent.highlighted ? "#35445e" : parent.hovered ? "#353b44" : Theme.card
                        border.color: parent.highlighted || parent.visualFocus ? Theme.accent : Theme.border
                    }
                    onClicked: candidates.currentIndex = index
                    ToolTip.visible: hovered; ToolTip.text: entry.path
                }
            }
        }
    }
    PanelDialog {
        id: detailsDialog
        anchors.centerIn: parent; width: Math.min(window.width - 100, 1000); height: 450
        property bool indexDetails: false
        title: indexDetails ? "Index refresh details" : "Search coverage"
        modal: true; standardButtons: Dialog.Close
        function showDetails(forIndex) {
            indexDetails = forIndex
            open()
        }
        ColumnLayout {
            anchors.fill: parent; spacing: 10
            Label {
                visible: !detailsDialog.indexDetails
                text: "Check that unavailable drives are connected and readable, then search again."
                color: Theme.text; wrapMode: Text.WordWrap; Layout.fillWidth: true
            }
            ScrollView {
                Layout.fillWidth: true; Layout.fillHeight: true
                TextArea {
                    text: detailsDialog.indexDetails ? backend.indexErrors : backend.errors
                    Accessible.name: detailsDialog.title
                    readOnly: true; wrapMode: TextEdit.Wrap; selectByMouse: true; color: Theme.text
                }
            }
        }
    }
    PanelDialog {
        id: pathsDialog
        anchors.centerIn: parent; width: Math.min(window.width - 80, 840)
        height: pathContent.implicitHeight + 164
        modal: true; standardButtons: Dialog.Close
        property var sourceEntry: ({})
        title: sourceEntry.name || "Clip paths"
        ColumnLayout {
            id: pathContent
            anchors.fill: parent; spacing: 8
            Label { text: "Original source"; color: Theme.muted }
            RowLayout {
                Layout.fillWidth: true
                PathField { text: pathsDialog.sourceEntry.old || ""; Accessible.name: "Original source path" }
                ActionButton { text: "Copy"; Accessible.name: "Copy original source path"; onClicked: backend.copyPath(pathsDialog.sourceEntry.old) }
            }
            Label {
                visible: !!destination.text
                text: pathsDialog.sourceEntry.relinkedPath ? "Relinked to" : "Found source"
                color: Theme.muted
            }
            RowLayout {
                Layout.fillWidth: true; visible: !!destination.text
                PathField { id: destination; text: pathsDialog.sourceEntry.relinkedPath || pathsDialog.sourceEntry.target || ""; Accessible.name: "Destination source path" }
                ActionButton { text: "Copy"; Accessible.name: "Copy destination source path"; onClicked: backend.copyPath(destination.text) }
            }
            Label {
                visible: text.length > 0
                text: pathsDialog.sourceEntry.relinkError || ""
                color: Theme.text; wrapMode: Text.Wrap; Layout.fillWidth: true
            }
        }
    }

    ColumnLayout {
        visible: !backend.connected
        anchors.centerIn: parent; width: 490; spacing: 18
        Image {
            source: "assets/brand/mds-lockup.svg"
            Layout.preferredWidth: 265; Layout.preferredHeight: 34
            sourceSize.width: 900; fillMode: Image.PreserveAspectFit
        }
        Label { text: "Standalone mode is off"; color: Theme.text; font.pixelSize: 21; font.weight: Font.DemiBold }
        Label {
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
            text: "In Resolve Studio, open Workspace → Workflow Integrations → MultiDiskSearch. In Settings, turn on Standalone and launch again from Windows."
        }
        ActionButton { text: "Close"; onClicked: window.close() }
    }
    ColumnLayout {
        visible: backend.connected
        anchors.fill: parent; anchors.margins: window.compact ? 14 : 20; spacing: window.compact ? 9 : 12
        RowLayout {
            Layout.fillWidth: true
            Image {
                objectName: "brandMark"
                source: "assets/brand/mds-lockup.svg"
                sourceSize.width: 1536; sourceSize.height: 188
                Layout.preferredWidth: window.compact ? 245 : 318
                Layout.preferredHeight: window.compact ? 31 : 40
                fillMode: Image.PreserveAspectFit
                Accessible.name: "MultiDiskSearch"
            }
            Item { Layout.fillWidth: true }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 8
            ActionButton {
                objectName: "chooseProjects"
                visible: backend.isStandalone; enabled: !backend.busy
                text: backend.selectedProjects.length ? "Projects (" + backend.selectedProjects.length + ")…" : "Choose projects…"
                accent: !backend.selectedProjects.length
                onClicked: queue.open()
            }
            Label { visible: !backend.isStandalone; text: "Scope"; color: Theme.muted }
            ChoiceBox {
                id: scopeChoice
                visible: !backend.isStandalone
                objectName: "scopeChoice"
                Accessible.name: "Search scope"
                Layout.preferredWidth: window.width < 1180 ? 145 : 155
                model: ["Entire project", "Current timeline"]
                currentIndex: backend.searchScope === "timeline" ? 1 : 0
                enabled: !backend.busy
                onActivated: backend.configureSearch(currentIndex === 1 ? "timeline" : "project", backend.searchMethod, backend.maxWorkers)
            }
            Label { text: "Method"; color: Theme.muted }
            ChoiceBox {
                id: methodChoice
                objectName: "methodChoice"
                Accessible.name: "Search method"
                Layout.preferredWidth: window.width < 1180 ? 180 : 195
                model: ["Drives directly", "File index", "Index first, then disks"]
                property var methods: ["direct", "index", "index_first"]
                property string selectedMethod: methods[currentIndex] || "direct"
                implicitWidth: 195
                currentIndex: backend.searchMethod === "index_first" ? 2 : backend.searchMethod === "index" ? 1 : 0
                enabled: !backend.busy
                onActivated: backend.configureSearch(backend.searchScope, selectedMethod, backend.maxWorkers)
            }
            Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }
            ActionButton { text: "Settings"; onClicked: indexDialog.open() }
            ActionButton {
                objectName: "findMedia"
                text: "Find missing media"; accent: enabled && backend.readyCount === 0 && !window.reviewFirst
                enabled: window.canSearch; onClicked: window.runSearch()
            }
            ActionButton {
                text: "Review sources"; visible: window.reviewFirst; accent: true; enabled: !backend.busy
                onClicked: { window.applyFilter("", "Needs review"); statusFilter.forceActiveFocus() }
            }
            ActionButton {
                objectName: "relinkMedia"
                text: "Relink " + backend.readyCount + (backend.readyCount === 1 ? " match" : " matches")
                visible: backend.readyCount > 0; accent: true; enabled: !backend.busy; onClicked: backend.isStandalone ? confirmation.open() : backend.relink()
            }
        }
        Label {
            text: "Timeline search covers direct video and audio sources. Relinking shared media also updates other timelines."
            visible: !backend.isStandalone && (backend.searchScope === "timeline" || backend.timelineName.length > 0)
            color: Theme.muted; wrapMode: Text.WordWrap; Layout.fillWidth: true
        }
        SplitView {
            id: split
            Layout.fillWidth: true; Layout.fillHeight: true
            orientation: Qt.Horizontal
            handle: Rectangle { implicitWidth: 8; color: SplitHandle.hovered ? Theme.accent : Theme.window }
            Rectangle {
                SplitView.preferredWidth: window.compact ? 290 : 330; SplitView.minimumWidth: 260
                color: Theme.panel; radius: Theme.radius
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                    RowLayout {
                        Label { text: "SEARCH LOCATIONS"; font.weight: Font.DemiBold; color: "#bbbbbb" }
                        Item { Layout.fillWidth: true }
                        Label { text: backend.roots.length; color: "#999999" }
                    }
                    ActionButton {
                        objectName: "addLocation"
                        text: "Add disk or folder"; Layout.fillWidth: true; enabled: !backend.busy
                        accent: backend.roots.length === 0; onClicked: folderDialog.open()
                    }
                    ListView {
                        objectName: "searchLocations"
                        Layout.fillWidth: true; Layout.fillHeight: true
                        clip: true; spacing: 7; model: backend.rootsModel
                        ScrollBar.vertical: ScrollBar {}
                        delegate: Rectangle {
                            required property var entry
                            readonly property var modelData: entry
                            required property int index
                            width: ListView.view.width; height: locationCard.implicitHeight + 16
                            radius: Theme.radius; color: Theme.card
                            ColumnLayout {
                                id: locationCard
                                anchors.fill: parent; anchors.margins: 8; spacing: 3
                                RowLayout {
                                    spacing: 6
                                    LocationIcon { id: searchIcon; kind: modelData.locationKind }
                                    Label { text: modelData.name; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Label { text: modelData.scanState; color: Theme.accent; font.pixelSize: 11 }
                                    ActionButton {
                                        text: "Remove"; padding: 5; enabled: !backend.busy
                                        Accessible.name: "Remove search location " + modelData.name
                                        onClicked: backend.removeLocation(index)
                                    }
                                }
                                Label {
                                    text: modelData.path; color: Theme.muted; font.pixelSize: 12
                                    elide: Text.ElideMiddle; Layout.fillWidth: true
                                    ToolTip.visible: locationHover.hovered; ToolTip.text: searchIcon.description + "\n" + modelData.path
                                    HoverHandler { id: locationHover }
                                }
                                RowLayout {
                                    Label {
                                        text: modelData.indexDetail; color: Theme.muted; font.pixelSize: 11
                                        elide: Text.ElideRight; Layout.fillWidth: true
                                        ToolTip.visible: indexHover.hovered; ToolTip.text: modelData.indexDetail
                                        HoverHandler { id: indexHover }
                                    }
                                    ActionButton { text: "Refresh index"; padding: 5; enabled: !backend.busy; onClicked: backend.refreshLocation(index) }
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                SplitView.fillWidth: true; SplitView.minimumWidth: 550
                color: Theme.panel; radius: Theme.radius
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                    RowLayout {
                        Label { text: "MISSING MEDIA"; font.weight: Font.DemiBold; color: Theme.text }
                        Item { Layout.fillWidth: true }
                        Label {
                            objectName: "matchSummary"
                            visible: window.hasResults && !window.relinkComplete && text.length > 0
                            text: [
                                backend.readyCount ? backend.readyCount + " ready" : "",
                                backend.duplicateCount ? backend.duplicateCount + " need review" : "",
                                backend.missingCount ? backend.missingCount + " still missing" : "",
                                backend.relinkedCount ? backend.relinkedCount + " relinked" : ""
                            ].filter(function (label) { return label.length > 0 }).join("  ·  ")
                            color: Theme.muted
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !window.relinkComplete
                                 && (backend.searchState === "complete" || backend.searchState === "incomplete"
                                     || (window.hasResults && (backend.searchState === "stopped" || backend.searchState === "failed")))
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Label {
                                objectName: "coverageStatus"
                                text: ({complete: backend.missingCount ? "Search complete" : "All sources found",
                                        incomplete: "Search coverage limited",
                                        stopped: "Search stopped", failed: "Search failed"})[backend.searchState] || ""
                                color: backend.searchState === "complete" ? Theme.text : Theme.warning
                                font.weight: Font.DemiBold
                            }
                            Label {
                                text: backend.isStandalone ? backend.selectedProjects.length + (backend.selectedProjects.length === 1 ? " project · " : " projects · ") + backend.projectList.location : (backend.timelineName || (backend.lastSearchScope === "timeline" ? "Timeline" : "Entire project"))
                                      + "  ·  " + (backend.lastSearchMethod === "index" ? "File index" : backend.lastSearchMethod === "index_first" ? "Index first, then disks" : "Direct search")
                                      + "  ·  " + backend.searchedLocations + (backend.searchedLocations === 1 ? " location" : " locations")
                                      + (backend.locationSummary ? "  ·  " + backend.locationSummary : "")
                                color: Theme.muted; elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                        ActionButton { text: "Coverage details"; padding: 8; visible: backend.errors.length > 0; onClicked: detailsDialog.showDetails(false) }
                        ActionButton {
                            objectName: "directSearchFallback"
                            text: "Search drives directly"; padding: 8
                            visible: backend.searchState === "incomplete" && backend.lastSearchMethod !== "direct"
                            enabled: window.canSearch
                            onClicked: { backend.configureSearch(backend.lastSearchScope, "direct", backend.maxWorkers); window.runSearch() }
                        }
                    }
                    Rectangle {
                        objectName: "relinkConfirmation"
                        visible: window.relinkComplete
                        Layout.fillWidth: true
                        implicitHeight: relinkConfirmationContent.implicitHeight + 28
                        radius: Theme.radius
                        color: Qt.tint(Theme.panel, Qt.rgba(Theme.success.r, Theme.success.g, Theme.success.b, 0.12))
                        border.color: Qt.tint(Theme.panel, Qt.rgba(Theme.success.r, Theme.success.g, Theme.success.b, 0.45))
                        RowLayout {
                            id: relinkConfirmationContent
                            anchors.fill: parent; anchors.margins: 14; spacing: 16
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                Label {
                                    text: qsTr("All missing clips relinked")
                                    color: Theme.success; font.pixelSize: 17; font.weight: Font.DemiBold
                                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                                }
                                Label {
                                    text: backend.isStandalone ? backend.relinkedCount + " clips verified. All affected projects saved." : qsTr("Resolve verified %1 of %2 clips in this search. Save your project in Resolve.")
                                          .arg(backend.relinkedCount).arg(backend.rows.length)
                                    color: Theme.text; Layout.fillWidth: true; wrapMode: Text.WordWrap
                                }
                            }
                            ActionButton {
                                objectName: "closeAfterRelink"
                                text: qsTr("Close MultiDiskSearch")
                                onClicked: window.close()
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: window.hasResults
                        TextField {
                            id: searchField
                            Accessible.name: "Filter clips or source paths"
                            Layout.fillWidth: true
                            placeholderText: "Filter clips or source paths…"
                            selectByMouse: true
                            color: Theme.text; placeholderTextColor: Theme.muted
                            background: Rectangle { radius: Theme.radius; color: Theme.card; border.color: searchField.activeFocus ? Theme.accent : Theme.border }
                            onTextChanged: backend.setFilter(text, statusFilter.currentText)
                        }
                        ChoiceBox {
                            id: statusFilter
                            Layout.preferredWidth: 155
                            Accessible.name: "Filter by clip status"
                            model: ["All clips", "Ready to relink", "Needs review", "No match", "Relinked"]
                            onActivated: backend.setFilter(searchField.text, currentText)
                        }
                    }
                    ListView {
                        id: media
                        objectName: "missingMedia"
                        Layout.fillWidth: true; Layout.fillHeight: true
                        model: backend.mediaModel; clip: true; spacing: 6
                        ScrollBar.vertical: ScrollBar {}
                        ColumnLayout {
                            anchors.centerIn: parent; width: Math.min(parent.width - 24, 430)
                            visible: media.count === 0; spacing: 8
                            Label {
                                objectName: "mediaEmptyState"
                                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                                text: window.hasResults ? "No clips match these filters"
                                      : backend.searchState === "clear" ? "No missing media"
                                      : backend.searchState === "stopped" ? "Search stopped"
                                      : backend.searchState === "failed" ? "Could not read project media"
                                      : backend.searchState === "searching" ? "Reading project media..."
                                      : !backend.connected ? "Standalone mode is off"
                                      : backend.isStandalone && !backend.selectedProjects.length ? "Choose projects to search"
                                      : backend.roots.length === 0 ? "Add a disk or folder to get started"
                                      : "Ready to find missing media"
                                color: Theme.text; font.weight: Font.DemiBold; font.pixelSize: 16
                            }
                            Label {
                                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                                text: backend.searchState === "clear" ? (backend.isStandalone ? "All selected projects have their source files." : backend.lastSearchScope === "timeline" ? "All sources in the searched timeline are available." : "All sources in the project are available.")
                                      : backend.searchState === "failed" ? backend.status
                                      : !backend.connected ? "In Resolve, open Workspace > Workflow Integrations > MultiDiskSearch and turn on Standalone in Settings."
                                      : backend.isStandalone && !backend.selectedProjects.length ? "Search multiple projects together and review matches before saving."
                                      : backend.roots.length === 0 ? "Choose the locations where your source footage is stored." : ""
                                visible: text.length > 0 && !window.hasResults
                                color: Theme.muted
                            }
                            ActionButton {
                                text: "Clear filters"; Layout.alignment: Qt.AlignHCenter; visible: window.hasResults
                                onClicked: window.applyFilter("", "All clips")
                            }
                        }
                        delegate: Rectangle {
                            required property var entry
                            required property int index
                            width: ListView.view.width; height: window.compact ? 78 : 90; radius: 4
                            color: index % 2 ? "#303030" : "#2c2c2c"
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 8; spacing: 10
                                Rectangle {
                                    Layout.preferredWidth: window.compact ? 96 : 117
                                    Layout.preferredHeight: window.compact ? 58 : 69
                                    color: Theme.window; radius: 3
                                    Image {
                                        id: resultPreview
                                        anchors.fill: parent; anchors.margins: 2
                                        source: entry.thumbnail; fillMode: Image.PreserveAspectFit; asynchronous: true
                                    }
                                    Label {
                                        anchors.centerIn: parent; visible: resultPreview.status !== Image.Ready
                                        text: resultPreview.status === Image.Loading ? "Loading preview" : "No preview"
                                        color: Theme.muted; font.pixelSize: 11
                                    }
                                    Rectangle {
                                        anchors.bottom: parent.bottom; width: parent.width; height: 16; color: "#dd171717"
                                        visible: resultPreview.status === Image.Ready && !!entry.previewLabel
                                        Label {
                                            anchors.fill: parent; text: entry.previewLabel; elide: Text.ElideRight
                                            horizontalAlignment: Text.AlignHCenter; font.pixelSize: 10; color: Theme.text
                                        }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 3
                                    RowLayout {
                                        Label { text: entry.name; font.weight: Font.DemiBold; font.pixelSize: 14; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Label {
                                            text: entry.status === "Choose duplicate" ? "Needs review"
                                                  : entry.status === "Match" ? "Ready to relink"
                                                  : entry.status === "Not found" ? "No match"
                                                  : entry.status
                                            color: entry.status === "Relinked" ? Theme.success : entry.relinkError || entry.status === "Coverage limited" ? Theme.warning : entry.target ? Theme.accent : Theme.muted
                                            elide: Text.ElideRight; Layout.maximumWidth: 135
                                        }
                                    }
                                    Label { text: "Original  " + entry.old; color: Theme.muted; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                    Label {
                                        text: entry.relinkedPath ? "Relinked to  " + entry.relinkedPath
                                              : entry.target ? "Found  " + entry.target
                                              : entry.status === "Coverage limited" ? "No match in searched locations"
                                              : entry.status === "Choose duplicate" ? "Choose a source to continue"
                                              : ""
                                        visible: text.length > 0; color: Theme.muted; elide: Text.ElideMiddle; Layout.fillWidth: true
                                    }
                                }
                                ColumnLayout {
                                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter; spacing: 3
                                    Layout.preferredWidth: 112; Layout.maximumWidth: 112
                                    ActionButton {
                                        text: entry.target ? "Change source" : "Choose source"; padding: 6
                                        Accessible.name: text + " for " + entry.name
                                        visible: (entry.candidateCount || 0) > 1 && entry.status !== "Relinked"
                                        enabled: !backend.busy; onClicked: backend.showCandidates(entry.sourceIndex)
                                        Layout.fillWidth: true
                                    }
                                    ActionButton {
                                        text: entry.relinkError ? "Failure details" : "Paths"; padding: 6
                                        Accessible.name: text + " for " + entry.name
                                        onClicked: { pathsDialog.sourceEntry = entry; pathsDialog.open() }
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 14
            visible: backend.busy || backend.status.length > 0
            ColumnLayout {
                Layout.fillWidth: true; spacing: 5
                RowLayout {
                    visible: backend.busy
                    Label { text: backend.phase; color: "#cccccc" }
                    Item { Layout.fillWidth: true }
                    Label { text: backend.total > 0 ? backend.completed + " / " + backend.total + "  ·  " + Math.floor(100 * backend.completed / backend.total) + "%" : ""; color: "#bcbcbc" }
                }
                ProgressBar {
                    id: progress
                    visible: backend.busy
                    Layout.fillWidth: true; from: 0; to: Math.max(1, backend.total); value: backend.completed
                    indeterminate: backend.busy && backend.total === 0
                    background: Rectangle { implicitHeight: 6; color: "#383838"; radius: 3 }
                    contentItem: Item {
                        implicitHeight: 6
                        Rectangle { width: progress.indeterminate ? parent.width * 0.2 : progress.visualPosition * parent.width; height: parent.height; radius: 3; color: Theme.accent
                            SequentialAnimation on opacity { running: progress.indeterminate; loops: Animation.Infinite; NumberAnimation { to: 0.3; duration: 650 } NumberAnimation { to: 1; duration: 650 } }
                        }
                    }
                }
                Label { text: backend.status; visible: text.length > 0; color: Theme.muted; elide: Text.ElideMiddle; Layout.fillWidth: true }
            }
            ActionButton { text: "Stop"; visible: backend.busy; onClicked: backend.stop() }
        }
    }
}
