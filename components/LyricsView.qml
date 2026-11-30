pragma ComponentBehavior: Bound
import QtQuick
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
    readonly property string message: {
        if (st === LyricsEngine.Loading)
            return "Searching lyrics\u2026";
        if (st === LyricsEngine.NotFound)
            return "No lyrics found";
        if (st === LyricsEngine.Instrumental)
            return "Instrumental";
        if (st === LyricsEngine.Error)
            return "Couldn't load lyrics. Tap to retry";
        return "";
    }

    clip: true

    Text {
        anchors.centerIn: parent
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: root.fgDim
        font.pixelSize: Theme.fsBodyLarge
        text: root.message
        visible: root.message !== ""
        MouseArea {
            anchors.fill: parent
            enabled: root.st === LyricsEngine.Error
            onClicked: Controller.lyrics.retry()
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        visible: root.st === LyricsEngine.Synced
        model: root.st === LyricsEngine.Synced ? Controller.lyrics.lines : []
        currentIndex: Math.max(0, Controller.lyrics.currentLine)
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
        delegate: Text {
            id: row
            required property int index
            required property var modelData
            readonly property bool cur: index === Controller.lyrics.currentLine
            width: list.width
            topPadding: 8
            bottomPadding: 8
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fsHeadline
            font.weight: cur ? Font.Bold : Font.Medium
            color: cur ? root.active : root.fgDim
            opacity: cur ? 1 : 0.7
            text: modelData.text === "" ? "\u266A" : modelData.text
            Behavior on color {
                ColorAnimation {
                    duration: 200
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
        contentHeight: plainText.height + 40
        boundsBehavior: Flickable.StopAtBounds
        Text {
            id: plainText
            y: 20
            width: parent.width
            wrapMode: Text.WordWrap
            color: root.fg
            font.pixelSize: Theme.fsBodyLarge
            lineHeight: 1.3
            text: Controller.lyrics.plain
        }
    }
}
