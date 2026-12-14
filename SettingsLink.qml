import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."

Button {
    id: control
    required property string stateText
    property color stateColor: Theme.muted
    hoverEnabled: true
    implicitHeight: 40
    horizontalPadding: 13
    Accessible.name: text + ", " + stateText
    contentItem: RowLayout {
        spacing: 9
        Label {
            Layout.fillWidth: true
            text: control.text; color: Theme.text; font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Rectangle { implicitWidth: 7; implicitHeight: 7; radius: 4; color: control.stateColor }
        Label { text: control.stateText; color: control.stateColor }
        Canvas {
            implicitWidth: 12; implicitHeight: 14; Layout.leftMargin: 4
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset(); ctx.strokeStyle = Theme.muted; ctx.lineWidth = 1.6
                ctx.beginPath(); ctx.moveTo(4,2); ctx.lineTo(9,7); ctx.lineTo(4,12); ctx.stroke()
            }
        }
    }
    background: Rectangle {
        radius: Theme.radius
        color: control.down ? "#20242b" : control.hovered ? "#363d47" : Theme.card
        border.width: control.visualFocus ? 2 : 1
        border.color: control.visualFocus ? Theme.accent : control.hovered ? "#606b7b" : Theme.border
    }
}
