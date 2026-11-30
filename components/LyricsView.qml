pragma ComponentBehavior: Bound
import QtQuick
import Evernight.Extraa
import Evernight.Shapes
import Evernight

Item {
    id: root
    property bool coverMode: false
    readonly property color accent: Controller.info.thumbAccent
    readonly property color fg: Theme.onSurfaceColor
    readonly property color fgDim: Theme.onSurfaceVariantColor
    readonly property color active: {
        if (!coverMode || accent.hslHue < 0 || accent.hslSaturation < 0.12)
            return Theme.primary;
        return Qt.hsla(accent.hslHue, accent.hslSaturation, Theme.dark ? Math.max(0.65, accent.hslLightness) : Math.min(0.4, accent.hslLightness), 1);
    }
    readonly property int st: Controller.lyrics.state
    readonly property int curLine: Controller.lyrics.currentLine
    readonly property bool showList: st === LyricsEngine.Synced || st === LyricsEngine.Plain
    readonly property string message: {
        if (st === LyricsEngine.Loading)
            return "Searching lyrics\u2026";
        if (st === LyricsEngine.NotFound)
            return "No lyrics found";
        if (st === LyricsEngine.Instrumental)
            return "Instrumental";
        if (st === LyricsEngine.Error)
            return "Couldn't load lyrics";
        return "";
    }

    clip: true

    Column {
        anchors.centerIn: parent
        width: parent.width
        spacing: 16
        visible: root.message !== ""

        MaterialShape {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 56
            height: 56
            color: root.active
            loading: true
            visible: root.st === LyricsEngine.Loading
        }

        MaterialIconButton {
            anchors.horizontalCenter: parent.horizontalCenter
            type: MaterialIconButton.Standard
            sizeStyle: MaterialIconButton.Large
            iconSize: 40
            stateLayer: false
            color: "transparent"
            iconColor: root.fgDim
            iconSource: "../icons/lyrics.svg"
            visible: root.st !== LyricsEngine.Loading
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            color: root.fgDim
            font.pixelSize: Theme.fsBodyLarge
            font.weight: Font.Medium
            text: root.message
        }

        MaterialButton {
            anchors.horizontalCenter: parent.horizontalCenter
            type: MaterialButton.Tonal
            label: "Retry"
            color: Theme.secondaryContainer
            contentColor: Theme.onSecondaryContainerColor
            visible: root.st === LyricsEngine.Error
            onClicked: Controller.lyrics.retry()
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        visible: root.st === LyricsEngine.Synced
        model: root.st === LyricsEngine.Synced ? Controller.lyrics.lines : []
        currentIndex: Math.max(0, root.curLine)
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 350
        preferredHighlightBegin: height / 2 - 40
        preferredHighlightEnd: height / 2 + 40
        highlightRangeMode: free.running || dragging || flicking ? ListView.NoHighlightRange : ListView.StrictlyEnforceRange
        header: Item {
            width: list.width
            height: list.height / 2
        }
        footer: Item {
            width: list.width
            height: list.height / 2
        }
        Timer {
            id: free
            interval: 4000
        }
        onMovementStarted: free.restart()
        onMovementEnded: free.restart()
        delegate: Item {
            id: row
            required property int index
            required property var modelData
            readonly property bool cur: index === root.curLine
            readonly property int dist: Math.abs(index - root.curLine)
            readonly property real fade: cur ? 1 : (index > root.curLine ? Math.max(0.15, 0.6 - (dist - 1) * 0.12) : Math.max(0.12, 0.3 - (dist - 1) * 0.06))
            width: list.width
            height: label.height + 16

            Text {
                id: label
                y: 8
                width: row.width
                wrapMode: Text.WordWrap
                transformOrigin: Item.Left
                scale: row.cur ? 1 : 0.88
                opacity: row.fade
                font.pixelSize: Theme.fsHeadline
                font.weight: Font.Medium
                color: row.cur ? root.active : root.fg
                text: row.modelData.text === "" ? "\u2022 \u2022 \u2022" : row.modelData.text
                Behavior on scale {
                    NumberAnimation {
                        duration: 220
                        easing.type: Theme.easeOut
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        duration: 220
                    }
                }
                Behavior on color {
                    ColorAnimation {
                        duration: 220
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: Controller.player.position = row.modelData.time
            }
        }
    }

    Flickable {
        anchors.fill: parent
        visible: root.st === LyricsEngine.Plain
        contentWidth: width
        contentHeight: plainText.height + 80
        boundsBehavior: Flickable.StopAtBounds
        Text {
            id: plainText
            y: 40
            width: parent.width
            wrapMode: Text.WordWrap
            color: root.fg
            font.pixelSize: Theme.fsBodyLarge
            font.weight: Font.Medium
            lineHeight: 1.3
            text: Controller.lyrics.plain
        }
    }

    Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: 56
        visible: root.showList
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Theme.background
            }
            GradientStop {
                position: 1.0
                color: Qt.alpha(Theme.background, 0)
            }
        }
    }

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 56
        visible: root.showList
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Qt.alpha(Theme.background, 0)
            }
            GradientStop {
                position: 1.0
                color: Theme.background
            }
        }
    }
}
