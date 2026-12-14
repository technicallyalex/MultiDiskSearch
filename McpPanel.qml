import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."

RowLayout {
    id: panel
    objectName: "mcpSettings"
    spacing: 20
    property bool confirmingWrites: false
    property bool copyFailed: false
    onVisibleChanged: if (!visible) {
        confirmingWrites = false
        copyFailed = false
        copyButton.text = "Copy prompt"
        resetCopy.stop()
    }

    component AccessSwitch: Switch {
        id: control
        checkable: false
        hoverEnabled: true
        padding: 4; spacing: 9
        indicator: Rectangle {
            opacity: control.enabled ? 1 : 0.45
            implicitWidth: 36; implicitHeight: 20; radius: 10
            x: control.leftPadding; y: (control.height - height) / 2
            color: control.checked ? "#456fc7" : "#454c56"
            border.color: control.visualFocus ? Theme.accent : color
            Rectangle {
                width: 14; height: 14; radius: 7; y: 3
                x: control.checked ? 19 : 3
                color: Theme.text
            }
        }
        contentItem: Text {
            leftPadding: control.indicator.width + control.spacing
            text: control.text
            font: control.font; color: control.enabled ? Theme.text : Theme.muted
            verticalAlignment: Text.AlignVCenter
        }
    }

    ColumnLayout {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 440
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Label { text: "Connection"; color: Theme.text; font.weight: Font.DemiBold; Layout.fillWidth: true }
            AccessSwitch {
                id: mcpToggle
                objectName: "mcpToggle"
                text: "Enable MCP"
                enabled: !backend.mcpReadError
                checked: backend.mcpEnabled
                onClicked: backend.setMcpEnabled(!backend.mcpEnabled)
            }
        }
        Label {
            Layout.fillWidth: true; visible: text.length > 0
            text: backend.mcpReadError
                ? "Can’t read MCP settings. Access is blocked. Check that the settings file is readable. This panel retries automatically."
                : backend.mcpError
            color: Theme.warning; wrapMode: Text.Wrap
        }
        Label {
            Layout.fillWidth: true; color: Theme.muted; wrapMode: Text.Wrap
            text: !backend.mcpEnabled ? "Enable MCP, then paste this setup prompt into your agent."
                  : backend.mcpBlocked ? "Paste this read-only setup prompt into your agent."
                  : "Reconnect your agent with this prompt to allow relinking."
        }
        ScrollView {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 70; Layout.maximumHeight: 260
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            TextArea {
                id: prompt
                objectName: "mcpPrompt"
                Accessible.name: "Agent setup prompt"
                readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                padding: 12; rightPadding: 20
                color: Theme.text; selectionColor: Theme.accent
                text: "Configure multidisksearch as a local " + (backend.mcpBlocked ? "read-only " : "") + "MCP server over stdio. Keep other servers.\n\n"
                    + "Command: " + backend.mcpCommand + "\n"
                    + (backend.mcpBlocked ? "Argument: mcp" : "Arguments: mcp --allow-apply")
                    + "\n\nAfter connecting, run identity and report the computer, current Resolve project and effective access without making changes. "
                    + "With read-only access, prepare a list of proposed clip-to-file matches and flag duplicates for me to review and relink in MultiDiskSearch. "
                    + "Never bypass restrictions or change permissions. Ask me before relinking."
                background: Rectangle {
                    radius: Theme.radius; color: Theme.window
                    border.color: prompt.activeFocus ? Theme.accent : Theme.border
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                visible: panel.copyFailed
                text: "Copy failed. Press Ctrl+C to copy the selected prompt."
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.warning
            }
            Item { Layout.fillWidth: true; visible: !panel.copyFailed }
            ActionButton {
                id: copyButton
                objectName: "copyMcpPrompt"
                Layout.minimumWidth: 118
                text: "Copy prompt"; accent: true
                onClicked: {
                    panel.copyFailed = !backend.copyMcpPrompt(prompt.text)
                    if (panel.copyFailed) {
                        resetCopy.stop()
                        text = "Copy prompt"
                        prompt.forceActiveFocus()
                        prompt.selectAll()
                    } else {
                        text = "Copied"
                        resetCopy.restart()
                    }
                }
                Timer { id: resetCopy; interval: 2200; onTriggered: copyButton.text = "Copy prompt" }
            }
        }
        Item { Layout.fillHeight: true }
    }
    Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: Theme.border }
    ScrollView {
        id: accessDetails
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 380
        contentWidth: availableWidth
        rightPadding: 12
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            width: accessDetails.availableWidth
            spacing: 10
            Label { text: "Project permissions"; color: Theme.text; font.weight: Font.DemiBold }
            Label {
                id: protectionText
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: backend.mcpBlocked ? Theme.muted : Theme.warning
                text: !backend.mcpEnabled
                    ? "Enable MCP to change project permissions."
                    : backend.mcpBlocked
                        ? "Turning off protection lets write-enabled agents relink media in the open project."
                        : "Write-enabled agents can relink media in the open project."
            }
            AccessSwitch {
                id: protection
                objectName: "mcpBlockWrites"
                text: "Block project changes"
                enabled: backend.mcpEnabled
                checked: backend.mcpBlocked
                onEnabledChanged: if (!enabled) panel.confirmingWrites = false
                onClicked: {
                    if (backend.mcpBlocked) {
                        panel.confirmingWrites = true
                        cancelWrites.forceActiveFocus()
                    } else {
                        backend.setMcpBlocked(true)
                    }
                }
                Accessible.description: protectionText.text
            }
            Label {
                visible: backend.mcpBlocked && backend.mcpEnabled
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.muted
                text: "The agent can prepare proposed matches. Relinking is blocked. Run a search in MultiDiskSearch to review the sources and start the relink yourself."
            }
            RowLayout {
                visible: panel.confirmingWrites && backend.mcpEnabled && backend.mcpBlocked
                ActionButton {
                    id: cancelWrites
                    objectName: "cancelMcpWrites"
                    text: "Cancel"; padding: 8
                    onClicked: { protection.forceActiveFocus(); panel.confirmingWrites = false }
                }
                ActionButton {
                    objectName: "confirmMcpWrites"
                    text: "Allow relinking"; padding: 8; accent: true
                    onClicked: {
                        protection.forceActiveFocus()
                        panel.confirmingWrites = false
                        backend.refreshMcpAccess()
                        if (backend.mcpEnabled && backend.mcpBlocked)
                            backend.setMcpBlocked(false)
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
            Label { text: "Privacy and scope"; color: Theme.text; font.weight: Font.DemiBold }
            Label {
                Layout.fillWidth: true; color: Theme.muted; wrapMode: Text.Wrap
                text: "The server runs locally without a network port or footage uploads. Your agent may send your computer, project, timeline and clip names, file paths, and storage locations to its AI provider."
            }
            Label {
                Layout.fillWidth: true; color: Theme.muted; wrapMode: Text.Wrap
                text: "Protection applies to this MCP server. Resolve, direct CLI commands, and other tools keep their existing access. Turning off MCP blocks new calls and restores write protection. A relink already in progress can finish."
            }
        }
    }
}
