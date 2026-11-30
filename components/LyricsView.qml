pragma ComponentBehavior: Bound
import QtQuick
import Evernight.Extraa
import Evernight.Shapes
import Evernight

Item {
    id: root

    property bool coverMode: false
    property real topInset: 0
    property real padLeft: 28
    property real padRight: 24

    signal editRequested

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
    readonly property int offset: Controller.lyrics.offset
    readonly property bool synced: st === LyricsEngine.Synced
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
        width: parent.width - root.padLeft - root.padRight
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

        property bool browsing: false

        anchors.fill: parent
        visible: root.synced
        model: root.synced ? Controller.lyrics.lines : []
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600

        function follow() {
            if (browsing || !Controller.playing || root.curLine < 0)
                return;
            const from = contentY;
            positionViewAtIndex(root.curLine, ListView.Center);
            const to = contentY;
            contentY = from;
            scrollAnim.to = to;
            scrollAnim.restart();
        }

        header: Item {
            width: list.width
            height: list.height / 2 - 30
        }

        footer: Item {
            width: list.width
            height: list.height / 2
        }

        NumberAnimation {
            id: scrollAnim
            target: list
            property: "contentY"
            duration: 450
            easing.type: Easing.OutQuart
        }

        Timer {
            id: resume
            interval: 4000
            onTriggered: {
                list.browsing = false;
                list.follow();
            }
        }

        Connections {
            target: root
            function onCurLineChanged() {
                list.follow();
            }
        }

        onMovementStarted: {
            browsing = true;
            scrollAnim.stop();
            resume.stop();
        }
        onMovementEnded: resume.restart()

        Component.onCompleted: {
            if (root.curLine >= 0)
                positionViewAtIndex(root.curLine, ListView.Center);
        }

        delegate: Item {
            id: row

            required property int index
            required property var modelData

            readonly property bool cur: index === root.curLine
            readonly property int dist: Math.abs(index - root.curLine)
            readonly property real mid: y + height / 2 - list.contentY
            readonly property real fromCenter: mid - list.height / 2
            readonly property real edge: Math.max(0, Math.min(1, Math.min(mid - root.topInset * 0.4, list.height - mid) / 110))
            readonly property real fade: cur ? 1 : (root.curLine < 0 ? 0.55 : Math.max(0.18, 0.62 - (dist - 1) * 0.12))
            readonly property real shift: Math.max(-22, Math.min(22, -fromCenter * 0.09))

            width: list.width
            height: label.height + 26
            opacity: edge

            Text {
                id: label
                x: root.padLeft
                y: 13 + row.shift
                width: row.width - root.padLeft - root.padRight
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignLeft
                transformOrigin: Item.Left
                scale: row.cur ? 1 : 0.9
                opacity: row.fade
                font.pixelSize: Math.round(Theme.fsHeadline * 1.3)
                font.weight: row.cur ? Font.Bold : Font.DemiBold
                lineHeight: 1.1
                color: row.cur ? root.active : root.fg
                text: row.modelData.text === "" ? "\u2022 \u2022 \u2022" : row.modelData.text

                Behavior on scale {
                    NumberAnimation {
                        duration: 320
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on opacity {
                    NumberAnimation {
                        duration: 320
                    }
                }

                Behavior on color {
                    ColorAnimation {
                        duration: 320
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: Controller.player.position = row.modelData.time + root.offset
            }
        }
    }

    Flickable {
        anchors.fill: parent
        anchors.leftMargin: root.padLeft
        anchors.rightMargin: root.padRight
        visible: root.st === LyricsEngine.Plain
        contentWidth: width
        contentHeight: plainText.height + root.topInset + 80
        boundsBehavior: Flickable.StopAtBounds

        Text {
            id: plainText
            y: root.topInset
            width: parent.width
            wrapMode: Text.WordWrap
            color: root.fg
            font.pixelSize: Theme.fsHeadline
            font.weight: Font.Medium
            lineHeight: 1.25
            text: Controller.lyrics.plain
        }
    }

    MaterialIconButton {
        anchors.top: parent.top
        anchors.topMargin: Math.max(8, root.topInset - 8)
        anchors.right: parent.right
        anchors.rightMargin: 12
        type: MaterialIconButton.Standard
        sizeStyle: MaterialIconButton.Small
        iconSize: 24
        stateLayer: false
        color: "transparent"
        iconColor: root.fgDim
        iconSource: "../icons/edit.svg"
        visible: root.synced
        onClicked: root.editRequested()
    }
}
