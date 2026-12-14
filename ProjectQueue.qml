import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import "."

PanelDialog {
    id: queue
    objectName: "projectQueue"
    title: "Choose projects"
    width: Math.min(1220, parent.width - 48)
    height: connected ? Math.min(810, parent.height - 42) : 260
    anchors.centerIn: parent
    modal: true; focus: true
    footer: null
    padding: 16
    property var library: backend.projectList
    readonly property bool connected: !!library.location
    property var selected: []
    property var active: null
    property int anchorIndex: -1
    property bool gallery: true
    property bool ascending: false
    property string navigation: ""
    property string child: ""
    readonly property var entries: library.entries || []
    readonly property var results: {
        const term = query.text.trim().toLowerCase()
        const filter = category.currentIndex
        const sort = order.currentIndex
        const direction = ascending ? 1 : -1
        const chosen = filter === 1 ? selected : []
        const rows = entries.filter(e => {
            if (term && !(e.name + " " + e.notes).toLowerCase().includes(term)) return false
            if (filter === 1) return !e.folder && chosen.includes(e.name)
            if (filter === 2) return e.available
            if (filter === 3) return !!e.notes
            if (filter === 4) return e.folder
            return true
        })
        return rows.sort((a,b) => {
            if (a.folder !== b.folder) return a.folder ? -1 : 1
            if (sort === 2) return direction * (a.rank - b.rank)
            const x = sort === 0 ? a.modified : a.created
            const y = sort === 0 ? b.modified : b.created
            if (!!x !== !!y) return x ? -1 : 1
            return direction * (x - y) || a.rank - b.rank
        })
    }
    readonly property var shown: results.filter(e => e.available).map(e => e.name)
    readonly property var detail: preview(active ? active.name : "", backend.previewVersion)
    property string coverError: ""
    onActiveChanged: coverError = ""
    FileDialog {
        id: coverFile
        title: "Choose project cover"
        nameFilters: ["Images (*.jpg *.jpeg *.png *.webp *.bmp *.tif *.tiff)"]
        property string projectName: ""
        onAccepted: queue.coverError = backend.chooseProjectCover(projectName, selectedFile)
    }
    function preview(name, revision) { return name ? backend.projectPreview(name) : ({}) }
    function initials(name) {
        const words = name.trim().split(/\s+/)
        const last = words[words.length - 1]
        if (/^[0-9]{1,4}$/.test(last)) return last
        return (words.length > 1 ? words[0][0] + last[0] : name.slice(0,2)).toUpperCase()
    }
    function browse(action, folder) {
        navigation = action
        child = folder
        if (action !== "connect" && (selected.length || backend.selectedProjects.length))
            changeFolder.open()
        else backend.browseProjects(action, folder)
    }
    function choose(index, range) {
        const item = results[index]
        if (!item || backend.busy) return
        if (item.folder) { browse("folder", item.name); return }
        active = item
        if (!item.available) return
        if (range && anchorIndex >= 0) {
            const block = results.slice(Math.min(anchorIndex,index),Math.max(anchorIndex,index)+1)
            selected = selected.concat(block.filter(e => e.available && !selected.includes(e.name)).map(e => e.name))
        } else {
            anchorIndex = index
            selected = selected.includes(item.name) ? selected.filter(n => n !== item.name) : selected.concat([item.name])
        }
    }
    onResultsChanged: {
        anchorIndex = -1
        if (active && !results.some(e => !e.folder && e.name === active.name)) active = null
    }
    onLibraryChanged: {
        if (!library.same) {
            selected = []; query.clear(); category.currentIndex = 0
        } else selected = selected.filter(n => library.entries.some(e => e.available && e.name === n))
        active = null
    }
    onOpened: {
        selected = backend.selectedProjects.slice()
        query.clear(); category.currentIndex = 0
        active = entries.find(e => !e.folder && selected.includes(e.name)) || null
        if (connected) query.forceActiveFocus()
    }
    PanelDialog {
        id: changeFolder
        title: "Change folders?"
        parent: Overlay.overlay; anchors.centerIn: parent
        width: 410; modal: true; footer: null
        contentItem: ColumnLayout {
            spacing: 18
            Label { text: "This clears the current project selection and results."; color: Theme.text }
            RowLayout {
                Item { Layout.fillWidth: true }
                ActionButton { text: "Cancel"; onClicked: changeFolder.close() }
                ActionButton {
                    text: "Change folder"; accent: true
                    onClicked: { changeFolder.close(); backend.browseProjects(queue.navigation, queue.child) }
                }
            }
        }
    }
    component Cover: Rectangle {
        required property var entry
        property var info: queue.preview(entry && !entry.folder ? entry.name : "", backend.previewVersion)
        readonly property bool hasImage: !!info.image && still.status === Image.Ready
        radius: 5
        color: entry && entry.folder ? "#29394b" : ["#263548","#34334a","#24403f","#44353b","#39404b"][entry ? entry.rank % 5 : 0]
        Image {
            id: still; source: parent.info.image || ""
            anchors.fill: parent; asynchronous: true; fillMode: Image.PreserveAspectFit
        }
        Rectangle {
            visible: !parent.hasImage && !!parent.entry && parent.entry.folder
            anchors.centerIn: parent; width: Math.min(47,parent.width*0.44); height: width*0.62
            color: "#8db4ec"; radius: 3
            Rectangle { width: parent.width*0.42; height: 6; y: -4; radius: 2; color: parent.color }
        }
        Label {
            anchors.centerIn: parent; visible: !parent.hasImage && !!parent.entry && !parent.entry.folder
            text: parent.entry ? queue.initials(parent.entry.name) : ""
            font.pixelSize: Math.min(30, parent.height*0.43, parent.width / 3.2); font.weight: Font.DemiBold
            color: "#b9cbe6"
        }
    }
    PanelDialog {
        id: previewConfirm
        title: "Load " + queue.selected.length + " previews?"
        parent: Overlay.overlay; anchors.centerIn: parent
        width: 410; modal: true; footer: null
        contentItem: ColumnLayout {
            spacing: 16
            Label {
                text: "Resolve will open each selected project in turn without saving. You can stop between projects."
                color: Theme.text; wrapMode: Text.Wrap; Layout.fillWidth: true
            }
            RowLayout {
                Item { Layout.fillWidth: true }
                ActionButton { text: "Cancel"; onClicked: previewConfirm.close() }
                ActionButton {
                    text: "Load previews"; accent: true
                    onClicked: { previewConfirm.close(); backend.loadProjectPreviews(queue.selected) }
                }
            }
        }
    }
    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            visible: queue.connected
            ActionButton { visible: !!queue.library.parent; text: "Up a folder"; padding: 9; enabled: !backend.busy; onClicked: queue.browse("parent","") }
            Label { text: queue.library.location || ""; color: Theme.text; font.weight: Font.DemiBold; elide: Text.ElideMiddle; Layout.fillWidth: true }
            ActionButton { text: "Refresh"; padding: 9; enabled: !backend.busy; onClicked: queue.browse("connect","") }
            ActionButton { objectName: "projectGrid"; text: "Grid"; padding: 9; accent: queue.gallery; onClicked: queue.gallery = true }
            ActionButton { objectName: "projectList"; text: "List"; padding: 9; accent: !queue.gallery; onClicked: queue.gallery = false }
        }
        RowLayout {
            visible: queue.connected; spacing: 8
            TextField {
                id: query; objectName: "projectQuery"; Layout.fillWidth: true; padding: 10; rightPadding: 34
                placeholderText: "Search names and notes"; selectByMouse: true; color: Theme.text
                background: Rectangle { radius: 5; color: Theme.window; border.color: query.activeFocus ? Theme.accent : Theme.border }
                ActionButton {
                    visible: !!query.text; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    padding: 6; text: "×"; Accessible.name: "Clear search"; onClicked: query.clear()
                }
            }
            ChoiceBox {
                id: category; objectName: "projectFilter"; Accessible.name: "Filter projects"
                model: ["All items","Selected","Single-user","With notes","Folders"]
                Layout.preferredWidth: 135
            }
            Label { text: "Sort by"; color: Theme.muted }
            ChoiceBox {
                id: order; objectName: "projectSort"; Accessible.name: "Sort projects"
                model: ["Last modified","Date created","Name"]
                onActivated: queue.ascending = currentIndex === 2
            }
            ActionButton {
                objectName: "projectDirection"; text: queue.ascending ? "Ascending" : "Descending"
                padding: 10; Layout.preferredWidth: 100; onClicked: queue.ascending = !queue.ascending
            }
        }
        RowLayout {
            visible: queue.connected
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12
            Rectangle {
                Layout.fillWidth: true; Layout.fillHeight: true; color: Theme.window; radius: 6
                GridView {
                    id: grid; objectName: "projectItems"
                    anchors.fill: parent; anchors.margins: 7; clip: true
                    model: queue.results
                    cellWidth: (width-14) / (queue.gallery ? Math.max(1,Math.floor((width-14)/185)) : 1)
                    cellHeight: queue.gallery ? Math.round(cellWidth*0.49)+66 : 56
                    ScrollBar.vertical: ScrollBar {}
                    keyNavigationEnabled: true
                    onCurrentIndexChanged: {
                        const item = queue.results[currentIndex]
                        if (activeFocus && item && !item.folder) queue.active = item
                    }
                    Keys.onSpacePressed: event => queue.choose(currentIndex, event.modifiers & Qt.ShiftModifier)
                    Keys.onReturnPressed: event => queue.choose(currentIndex, event.modifiers & Qt.ShiftModifier)
                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property var item: modelData
                        readonly property bool marked: item.available && queue.selected.includes(item.name)
                        width: grid.cellWidth-6; height: grid.cellHeight-5; radius: 5
                        color: marked ? "#273b59" : pointer.containsMouse ? "#343b45" : Theme.panel
                        border.color: marked || (grid.activeFocus && GridView.isCurrentItem) ? Theme.accent : "transparent"
                        Accessible.name: item.name
                        Accessible.role: Accessible.ListItem
                        Accessible.selected: marked
                        Accessible.onPressAction: queue.choose(index,false)
                        Cover {
                            id: cover; entry: tile.item; x: 6; y: 6
                            width: queue.gallery ? tile.width-12 : 68
                            height: queue.gallery ? tile.height-57 : tile.height-12
                        }
                        Label {
                            id: nameLabel
                            x: queue.gallery ? 10 : 85; y: queue.gallery ? cover.height+11 : 7
                            width: tile.width-x-(queue.gallery ? 18 : 40)
                            text: tile.item.name; textFormat: Text.PlainText; elide: Text.ElideRight
                            font.weight: Font.DemiBold; color: tile.item.folder ? Theme.accent : Theme.text
                        }
                        Label {
                            x: nameLabel.x; y: nameLabel.y+19; width: nameLabel.width; elide: Text.ElideRight
                            text: tile.item.folder ? "Folder" : !tile.item.available ? "Unavailable for batch" :
                                  (order.currentIndex === 1 ? tile.item.added : tile.item.edited) || "Project"
                            font.pixelSize: 12; color: Theme.muted
                        }
                        Rectangle {
                            visible: tile.item.available
                            x: tile.width-31; y: queue.gallery ? 11 : 16; width: 19; height: 19; radius: 4
                            color: tile.marked ? "#456fc7" : "#dd191b1e"; border.color: tile.marked ? Theme.accent : Theme.muted
                            Item {
                                anchors.centerIn: parent; visible: tile.marked
                                width: 11; height: 7; rotation: -45
                                Rectangle { width: 2; height: 7; color: "white" }
                                Rectangle { y: 5; width: 11; height: 2; color: "white" }
                            }
                        }
                        MouseArea {
                            id: pointer; anchors.fill: parent; hoverEnabled: true; enabled: !backend.busy
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                grid.currentIndex = tile.index
                                grid.forceActiveFocus()
                                if (mouse.button === Qt.RightButton && !tile.item.folder) queue.active = tile.item
                                else queue.choose(tile.index, mouse.modifiers & Qt.ShiftModifier)
                            }
                        }
                        ToolTip.visible: pointer.containsMouse && nameLabel.truncated
                        ToolTip.text: tile.item.name
                        ToolTip.delay: 500
                    }
                }
                Label { anchors.centerIn: parent; visible: !grid.count; text: "No matching items"; color: Theme.muted }
            }
            Rectangle {
                Layout.fillHeight: true; Layout.preferredWidth: Math.min(270,queue.width*0.25)
                color: Theme.card; radius: 6
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 12; spacing: 9
                    Label { text: "Project cover"; color: Theme.muted }
                    Cover {
                        entry: queue.active
                        Layout.fillWidth: true; Layout.preferredHeight: Math.min(width*0.5625, parent.height*0.31)
                        Label { anchors.centerIn: parent; visible: !queue.active; text: "Select a project"; color: Theme.muted }
                    }
                    Label {
                        Layout.fillWidth: true; text: queue.active ? queue.active.name : ""; color: Theme.text
                        textFormat: Text.PlainText; elide: Text.ElideMiddle; font.weight: Font.DemiBold
                    }
                    Label {
                        visible: !!queue.active; Layout.fillWidth: true; color: Theme.muted
                        text: queue.active ? "Modified   " + (queue.active.edited || "—") + "\nCreated    " + (queue.active.added || "—") : ""
                        font.pixelSize: 12
                    }
                    Label {
                        Layout.fillWidth: true; visible: !!queue.detail.source || queue.detail.count !== undefined
                        text: queue.detail.count === undefined ? queue.detail.source || ""
                              : (queue.detail.source || "No still available") + " · " + queue.detail.count + (queue.detail.count === 1 ? " timeline" : " timelines")
                        color: Theme.muted; elide: Text.ElideRight
                    }
                    Label {
                        visible: !!queue.active && !!queue.active.notes; text: queue.active ? queue.active.notes : ""
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0
                        wrapMode: Text.Wrap; elide: Text.ElideRight; clip: true; textFormat: Text.PlainText; color: Theme.text
                    }
                    Item { Layout.fillHeight: true; visible: !queue.active || !queue.active.notes }
                    Label {
                        visible: queue.coverError.length > 0
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: queue.coverError; color: Theme.warning
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        ActionButton {
                            objectName: "loadProjectPreview"; text: "Load preview"; padding: 8; Layout.fillWidth: true
                            enabled: !backend.busy && !!queue.active && queue.active.available
                            ToolTip.visible: hovered || visualFocus
                            ToolTip.text: "Temporarily opens this project in Resolve without saving."
                            onClicked: backend.loadProjectPreviews([queue.active.name])
                        }
                        ActionButton {
                            id: coverActions
                            objectName: "projectCoverActions"
                            text: "Cover…"; padding: 8
                            Accessible.name: "Project cover options"
                            enabled: !backend.busy && !!queue.active && !!queue.active.coverKey
                            onClicked: coverMenu.open()
                            Menu {
                                id: coverMenu
                                width: 164; x: coverActions.width - width; y: -height - 4
                                background: Rectangle { color: Theme.panel; radius: Theme.radius; border.color: Theme.border }
                                MenuItem {
                                    text: "Choose image…"
                                    onTriggered: { coverFile.projectName = queue.active.name; coverFile.open() }
                                }
                                MenuItem {
                                    text: "Use preview as cover"
                                    enabled: !!queue.detail.image && !queue.detail.custom
                                    onTriggered: queue.coverError = backend.pinProjectPreview(queue.active.name)
                                }
                                MenuItem {
                                    text: "Remove custom cover"
                                    enabled: !!queue.detail.custom
                                    onTriggered: queue.coverError = backend.clearProjectCover(queue.active.name)
                                }
                            }
                        }
                    }
                }
            }
        }
        Label {
            visible: !queue.connected && !backend.busy
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
            text: "Save and close your active project before connecting. The queue opens and closes one project at a time in Resolve. Leave Resolve idle while it runs."
        }
        Label {
            visible: backend.busy || !!backend.status && backend.phase === "Error"
            text: backend.busy ? backend.phase + (backend.total ? "   " + backend.completed + " / " + backend.total : "…") : backend.status
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: backend.busy ? Theme.muted : Theme.warning
        }
        RowLayout {
            Label { visible: queue.connected; text: queue.selected.length + " selected   ·   " + grid.count + " shown"; color: Theme.muted }
            ActionButton {
                visible: queue.connected
                objectName: "selectAllProjects"; text: "Select shown"; padding: 9; enabled: !backend.busy && queue.shown.length > 0
                onClicked: queue.selected = queue.selected.concat(queue.shown.filter(n => !queue.selected.includes(n)))
            }
            ActionButton { visible: queue.connected; text: "Clear"; padding: 9; enabled: !backend.busy && queue.selected.length; onClicked: queue.selected = [] }
            ActionButton {
                visible: queue.connected && queue.selected.length > 1 && !backend.busy
                objectName: "previewSelected"; text: "Preview selected"; padding: 9
                onClicked: previewConfirm.open()
            }
            Item { Layout.fillWidth: true }
            ActionButton { visible: backend.busy; text: "Stop"; onClicked: backend.stop() }
            ActionButton { text: "Close"; onClicked: queue.close() }
            ActionButton {
                objectName: "connectProjects"; visible: !queue.connected
                text: "Connect to Resolve"; accent: true; enabled: !backend.busy
                onClicked: queue.browse("connect","")
            }
            ActionButton {
                objectName: "useProjects"; visible: queue.connected
                text: "Use selected projects"; enabled: !backend.busy && queue.selected.length > 0; accent: true
                onClicked: { backend.selectProjects(queue.selected); queue.close() }
            }
        }
    }
}
