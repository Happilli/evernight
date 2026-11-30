pragma ComponentBehavior: Bound
import QtQuick
import Evernight.Extraa
import Evernight

Rectangle {
    id: root

    property real p: 0
    property bool dragging: false
    property real startP: 0
    property real lastVy: 0
    property bool blocked: false
    property real dragX: 0
    property int pendingDir: 0
    property bool lyricsOpen: false
    property real lyricsP: lyricsOpen ? 1 : 0

    signal queueRequested
    signal editRequested

    readonly property int miniHeight: 76
    readonly property int miniMargin: Theme.spaceMd
    readonly property int miniBottom: 16
    readonly property real sideMargin: 20
    readonly property real pw: parent ? parent.width : 0
    readonly property real ph: parent ? parent.height : 0
    readonly property real travel: Math.max(1, ph - miniHeight - miniBottom)
    readonly property real dragTravel: Math.min(travel, 380)
    readonly property real controlsHeight: ctl.height > 0 ? ctl.height : 190
    readonly property real controlsTop: ph - controlsHeight - 24
    readonly property bool expanded: p > 0.5
    readonly property var track: {
        const t = Controller.tracks;
        const c = Controller.current;
        return c >= 0 && c < t.length ? t[c] : null;
    }
    readonly property string nextThumb: expanded ? thumbOf(Controller.tracks, Controller.nextIndex) : ""
    readonly property string prevThumb: expanded ? thumbOf(Controller.tracks, Controller.prevIndex) : ""
    readonly property string titleText: track ? (Controller.info.title || track.title) : ""
    readonly property string subText: track ? [Controller.info.artist || track.artist, Controller.info.album].filter(function (s) {
        return s !== "";
    }).join(" \u00B7 ") : ""
    readonly property string coverUrl: track && track.thumb ? "file://" + track.thumb : ""
    readonly property bool hasCover: coverUrl !== ""

    function thumbOf(list, i) {
        if (i < 0 || i >= list.length)
            return "";
        const t = list[i].thumb;
        return t ? "file://" + t : "";
    }

    function mix(a, b) {
        return a + (b - a) * p;
    }

    function expand() {
        dragging = false;
        p = 1;
    }

    function collapse() {
        dragging = false;
        p = 0;
    }

    function slide(dir) {
        if (settle.running || p < 0.9) {
            dir > 0 ? Controller.next() : Controller.skipPrev();
            return;
        }
        pendingDir = dir;
        settle.to = dir > 0 ? -pw : pw;
        settle.duration = 220;
        settle.start();
    }

    function skip(dir) {
        if (dir > 0 && Controller.player.position > 3000)
            Controller.prev();
        else if (dir > 0)
            slide(-1);
        else
            slide(1);
    }

    visible: Controller.current >= 0
    clip: true
    x: mix(miniMargin, 0)
    y: mix(ph - miniHeight - miniBottom, 0)
    width: mix(pw - 2 * miniMargin, pw)
    height: mix(miniHeight, ph)
    radius: mix(Theme.radiusLg, 0)
    color: Qt.tint(Theme.surfaceContainer, Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, p))

    Binding {
        target: Controller.lyrics
        property: "active"
        value: root.lyricsOpen
    }

    Behavior on p {
        enabled: !root.dragging
        NumberAnimation {
            duration: Theme.durBase
            easing.type: Theme.easeOut
        }
    }

    Behavior on lyricsP {
        NumberAnimation {
            duration: Theme.durBase
            easing.type: Theme.easeOut
        }
    }

    NumberAnimation {
        id: settle
        target: root
        property: "dragX"
        easing.type: Easing.OutCubic
        onFinished: {
            const d = root.pendingDir;
            root.pendingDir = 0;
            if (d > 0)
                Controller.next();
            else if (d < 0)
                Controller.skipPrev();
            root.dragX = 0;
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: !root.blocked
        onClicked: if (root.p < 0.5)
            root.expand()
    }

    DragHandler {
        enabled: !root.blocked && !(root.lyricsOpen && root.p > 0.9)
        target: null
        xAxis.enabled: false
        onActiveChanged: {
            if (active) {
                root.startP = root.p;
                root.lastVy = 0;
                root.dragging = true;
            } else if (root.dragging) {
                root.dragging = false;
                if (Math.abs(root.lastVy) > 200)
                    root.p = root.lastVy < 0 ? 1 : 0;
                else if (root.startP < 0.5)
                    root.p = root.p > 0.15 ? 1 : 0;
                else
                    root.p = root.p < 0.85 ? 0 : 1;
            }
        }
        onTranslationChanged: {
            if (!active)
                return;
            root.lastVy = centroid.velocity.y;
            root.p = Math.max(0, Math.min(1, root.startP - translation.y / root.dragTravel));
        }
    }

    Item {
        id: pager
        x: root.dragX
        y: 0
        width: root.pw
        height: root.pw * 1.55
        opacity: root.p
        visible: root.hasCover && opacity > 0

        Image {
            x: -pager.width
            width: pager.width
            height: pager.height
            source: root.prevThumb
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            visible: root.dragX > 0 && root.prevThumb !== ""

            Rectangle {
                width: parent.width
                height: parent.height * 0.55
                y: parent.height - height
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

        Image {
            id: cover
            width: pager.width
            height: pager.height
            source: root.coverUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            smooth: true

            Rectangle {
                width: parent.width
                height: parent.height * 0.55
                y: parent.height - height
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

        Image {
            x: pager.width
            width: pager.width
            height: pager.height
            source: root.nextThumb
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            visible: root.dragX < 0 && root.nextThumb !== ""

            Rectangle {
                width: parent.width
                height: parent.height * 0.55
                y: parent.height - height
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
    }

    Rectangle {
        x: 0
        y: 0
        width: root.pw
        height: root.ph
        opacity: root.p * root.lyricsP
        visible: opacity > 0
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Qt.alpha(Theme.background, 0.55)
            }
            GradientStop {
                position: Math.max(0.1, Math.min(0.9, root.controlsTop / Math.max(1, root.ph) * 0.6))
                color: Qt.alpha(Theme.background, 0.72)
            }
            GradientStop {
                position: Math.max(0.2, Math.min(0.98, root.controlsTop / Math.max(1, root.ph)))
                color: Qt.alpha(Theme.background, 0.94)
            }
            GradientStop {
                position: 1.0
                color: Theme.background
            }
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.controlsTop / 2 - height / 2
        text: "\u266A"
        font.pixelSize: 120
        color: Theme.onSurfaceVariantColor
        opacity: root.p * (1 - root.lyricsP)
        visible: !root.hasCover && opacity > 0
    }

    Item {
        x: 0
        y: 0
        width: root.pw
        height: root.ph
        enabled: root.p > 0.9 && !settle.running

        DragHandler {
            target: null
            yAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    settle.stop();
                    return;
                }
                const far = Math.abs(root.dragX) > root.pw * 0.3 || Math.abs(centroid.velocity.x) > 800;
                const dir = far && root.dragX !== 0 ? (root.dragX < 0 ? 1 : -1) : 0;
                const to = dir === 0 ? 0 : (dir > 0 ? -root.pw : root.pw);
                root.pendingDir = dir;
                settle.to = to;
                settle.duration = Math.max(120, Math.min(260, Math.abs(to - root.dragX) * 0.45));
                settle.start();
            }
            onTranslationChanged: {
                if (active)
                    root.dragX = translation.x;
            }
        }
    }

    Text {
        id: title
        width: root.pw - 184
        x: 20
        y: 16
        elide: Text.ElideRight
        maximumLineCount: 1
        color: Theme.onSurfaceColor
        font.pixelSize: Theme.fsBodyLarge
        font.weight: Font.Medium
        text: root.titleText
        opacity: Math.max(0, 1 - root.p * 3)
        visible: opacity > 0
    }

    Text {
        width: title.width
        x: title.x
        y: title.y + 20
        elide: Text.ElideRight
        maximumLineCount: 1
        color: Theme.onSurfaceVariantColor
        font.pixelSize: Theme.fsBody
        text: root.subText
        opacity: title.opacity
        visible: opacity > 0
    }

    Row {
        id: miniControls
        anchors.right: parent.right
        anchors.rightMargin: 10
        y: (root.miniHeight - 8 - height) / 2
        spacing: 6
        opacity: Math.max(0, 1 - root.p * 3)
        visible: opacity > 0
        enabled: root.p < 0.3

        MaterialIconButton {
            type: MaterialIconButton.Tonal
            sizeStyle: MaterialIconButton.Small
            color: Theme.secondaryContainer
            iconColor: Theme.onSecondaryContainerColor
            iconSource: "../icons/prev.svg"
            onClicked: Controller.prev()
        }

        MaterialIconButton {
            type: MaterialIconButton.Filled
            sizeStyle: MaterialIconButton.Small
            color: Theme.primary
            iconColor: Theme.onPrimaryColor
            iconSource: Controller.playing ? "../icons/pause.svg" : "../icons/play.svg"
            onClicked: Controller.toggle()
        }

        MaterialIconButton {
            type: MaterialIconButton.Tonal
            sizeStyle: MaterialIconButton.Small
            color: Theme.secondaryContainer
            iconColor: Theme.onSecondaryContainerColor
            iconSource: "../icons/next.svg"
            onClicked: Controller.next()
        }
    }

    Rectangle {
        x: 18
        y: root.miniHeight - 11
        width: root.pw - 2 * root.miniMargin - 36
        height: 3
        radius: 1.5
        color: Theme.surfaceContainerHighest
        opacity: Math.max(0, 1 - root.p * 3)
        visible: opacity > 0

        Rectangle {
            height: parent.height
            radius: parent.radius
            color: Theme.onSurfaceColor
            width: Controller.player.duration > 0 ? parent.width * Math.min(1, Controller.player.position / Controller.player.duration) : 0
        }
    }

    Loader {
        x: 0
        y: 0
        width: root.pw
        height: root.controlsTop
        active: root.lyricsOpen || root.lyricsP > 0.01
        opacity: Math.max(0, root.p * 2 - 1) * root.lyricsP
        visible: opacity > 0
        enabled: root.lyricsOpen && root.p > 0.9

        sourceComponent: LyricsView {
            topInset: 56
            coverMode: root.hasCover
            onEditRequested: root.editRequested()
        }
    }
    NowPlayingActions {
        x: root.pw - root.sideMargin - width + 8
        y: root.controlsTop - height - 8
        coverMode: root.hasCover
        opacity: Math.max(0, root.p * 2 - 1) * (1 - root.lyricsP)
        visible: opacity > 0
        enabled: root.p > 0.6 && !root.lyricsOpen
    }

    Loader {
        id: ctl
        x: root.sideMargin
        y: root.controlsTop
        width: root.pw - 2 * root.sideMargin
        active: root.visible
        asynchronous: true
        opacity: Math.max(0, root.p * 2 - 1)
        visible: opacity > 0
        enabled: root.p > 0.6

        sourceComponent: NowPlayingControls {
            lyricsOpen: root.lyricsOpen
            onLyricsRequested: root.lyricsOpen = !root.lyricsOpen
            pw: root.pw
            sideMargin: root.sideMargin
            coverMode: root.hasCover
            trackUri: root.track ? root.track.uri : ""
            titleText: root.titleText
            subText: root.subText
            onQueueRequested: root.queueRequested()
            onSkipRequested: dir => root.skip(dir)
        }
    }
}
