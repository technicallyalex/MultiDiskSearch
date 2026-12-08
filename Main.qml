import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "."

ApplicationWindow {
    id: window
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
    readonly property bool canSearch: backend.connected && !backend.busy && backend.roots.length > 0
    readonly property bool hasResults: backend.rows.length > 0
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

    FolderDialog { id: folderDialog; title: "Choose a media disk or folder"; onAccepted: backend.addLocation(selectedFolder) }
    FolderDialog { id: indexFolderDialog; title: "Choose a local folder for the file index"; onAccepted: backend.setIndexFolder(selectedFolder) }
    PanelDialog {
        id: indexDialog
        objectName: "indexDialog"
        title: "Settings"
        anchors.centerIn: parent; width: Math.min(window.width - 60, 920); height: Math.min(window.height - 60, 740)
        padding: window.compact ? 12 : 20
        modal: true; standardButtons: Dialog.Close
        onOpened: backend.refreshIndexUsage()
        Timer { interval: 2000; running: indexDialog.visible; repeat: true; onTriggered: backend.refreshIndexUsage() }
        ColumnLayout {
            anchors.fill: parent; spacing: window.compact ? 6 : 10
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Label { text: "Version " + backend.appVersion; color: Theme.text }
                Label {
                    text: backend.updateStatus; color: Theme.muted; font.pixelSize: 12
                    Layout.fillWidth: true; elide: Text.ElideRight
                    Accessible.ignored: text.length === 0
                    ToolTip.visible: updateStatusHover.hovered && text.length > 0
                    ToolTip.text: text
                    HoverHandler { id: updateStatusHover }
                }
                ActionButton {
                    text: backend.updateChecking ? "Checking…" : "Check for updates"
                    enabled: !backend.updateChecking
                    onClicked: backend.checkForUpdates()
                }
                ActionButton {
                    text: "View release"; visible: backend.updateUrl.length > 0
                    onClicked: Qt.openUrlExternally(backend.updateUrl)
                }
            }
            RowLayout {
                spacing: 10
                Label { text: "Multiple matches"; color: Theme.text }
                ChoiceBox {
                    id: duplicateChoice
                    objectName: "duplicateChoice"
                    Layout.preferredWidth: 200
                    model: ["Review manually", "Pick closest path"]
                    currentIndex: backend.duplicatePolicy === "closest" ? 1 : 0
                    enabled: !backend.busy
                    Accessible.name: "Multiple matches"
                    ToolTip.visible: hovered && !popup.visible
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
                    Layout.preferredWidth: 100
                    ToolTip.visible: hovered && !popup.visible
                    ToolTip.text: "Auto balances searches across disks and network shares. A number sets a manual limit."
                    onActivated: backend.configureSearch(backend.searchScope, backend.searchMethod, currentIndex)
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
            Label { text: "INDEX FOLDER"; font.pixelSize: 12; color: Theme.muted }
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
            Label {
                objectName: "indexDiskUsage"
                text: "Index size on disk: " + backend.indexDiskSize
                color: Theme.text; font.pixelSize: 12
                ToolTip.visible: diskUsageHover.hovered
                ToolTip.text: "Includes the database, SQLite working files and recovery backups in the selected index folder."
                HoverHandler { id: diskUsageHover }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 12
                CheckBox {
                text: "Keep index up to date while MultiDiskSearch is open"
                checked: backend.autoIndexEnabled
                onToggled: backend.setAutoIndex(checked)
                padding: 0; implicitHeight: 32
                indicator: Rectangle {
                    width: 18; height: 18; radius: 4; y: (parent.height - height) / 2
                    color: parent.checked ? Theme.accent : Theme.card
                    border.color: parent.visualFocus ? Theme.accent : Theme.border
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
                Label { text: "INDEXED LOCATIONS"; font.pixelSize: 12; color: Theme.muted }
                Item { Layout.fillWidth: true }
                Label { text: backend.roots.length + " locations"; font.pixelSize: 12; color: Theme.muted }
            }
            RowLayout {
                ActionButton { text: "Refresh all"; accent: true; enabled: !backend.busy; onClicked: backend.refreshIndex() }
                ActionButton { text: "Rebuild index"; enabled: !backend.busy; onClicked: backend.rebuildIndex() }
                ActionButton { text: "Stop"; enabled: backend.busy; onClicked: backend.stop() }
                ActionButton { text: "Index refresh details"; visible: backend.indexErrors.length > 0; onClicked: detailsDialog.showDetails(true) }
            }
            ListView {
                id: indexedLocations
                objectName: "indexedLocations"
                Layout.fillWidth: true; Layout.fillHeight: true; model: backend.rootsModel; clip: true; spacing: 7
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AlwaysOn }
                delegate: Rectangle {
                    required property var entry
                    readonly property var modelData: entry
                    required property int index
                    width: ListView.view.width - 12; height: window.compact ? 60 : 70; radius: Theme.radius; color: Theme.card
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 8; spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Label { text: modelData.name; font.weight: Font.DemiBold; color: Theme.text; elide: Text.ElideRight; Layout.fillWidth: true }
                            Label { text: modelData.path; font.pixelSize: 12; color: Theme.muted; elide: Text.ElideMiddle; Layout.fillWidth: true }
                            Label { text: modelData.indexDetail + (modelData.watchState ? " · " + modelData.watchState : ""); font.pixelSize: 12; color: Theme.muted; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        ColumnLayout {
                            Label { text: modelData.scanState; color: Theme.accent; font.pixelSize: 11; Layout.alignment: Qt.AlignRight }
                            ActionButton { text: "Refresh"; padding: 4; enabled: !backend.busy; onClicked: backend.refreshLocation(index) }
                        }
                    }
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
            Label { text: "Scope"; color: Theme.muted }
            ChoiceBox {
                id: scopeChoice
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
                visible: backend.readyCount > 0; accent: true; enabled: !backend.busy; onClicked: backend.relink()
            }
        }
        Label {
            text: "Timeline search covers direct video and audio sources. Relinking shared media also updates other timelines."
            visible: backend.searchScope === "timeline" || backend.timelineName.length > 0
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
                                    ToolTip.visible: locationHover.hovered; ToolTip.text: modelData.path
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
                    Label { text: "Locations are saved automatically"; color: Theme.muted; font.pixelSize: 11; Layout.fillWidth: true }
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
                            visible: window.hasResults && text.length > 0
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
                        visible: backend.searchState === "complete" || backend.searchState === "incomplete"
                                 || (window.hasResults && (backend.searchState === "stopped" || backend.searchState === "failed"))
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
                                text: (backend.timelineName || (backend.lastSearchScope === "timeline" ? "Timeline" : "Entire project"))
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
                                      : !backend.connected ? "Open MultiDiskSearch from Resolve Studio"
                                      : backend.roots.length === 0 ? "Add a disk or folder to get started"
                                      : "Ready to find missing media"
                                color: Theme.text; font.weight: Font.DemiBold; font.pixelSize: 16
                            }
                            Label {
                                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                                text: backend.searchState === "clear" ? (backend.lastSearchScope === "timeline" ? "All sources in the searched timeline are available." : "All sources in the project are available.")
                                      : backend.searchState === "failed" ? backend.status
                                      : !backend.connected ? "Use Workspace > Workflow Integrations > MultiDiskSearch."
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
