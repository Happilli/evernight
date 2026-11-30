import QtQuick
import Evernight.Extraa
import Evernight

MaterialSheet {
    id: sheet

    property int sel: -1
    property bool syncing: false
    property bool moveRest: false
    property bool looping: false
    property real spanFrom: 0
    property real spanTo: 20000

    readonly property var rows: Controller.lyrics.lines
    readonly property int offset: Controller.lyrics.offset
    readonly property bool edited: Controller.lyrics.edited
    readonly property bool dirty: edited || offset !== 0
    readonly property real selTime: sel >= 0 && sel < rows.length ? rows[sel].time : 0
    readonly property real selPlay: selTime + offset
    readonly property real stamp: Controller.player.position - offset
    readonly property bool loopMode: playMode.currentIndex === 1
    readonly property real lineEnd: {
        if (sel < 0)
            return 0;
        const e = sel + 1 < rows.length ? rows[sel + 1].time + offset : selPlay + 8000;
        return e - selPlay < 500 ? selPlay + 2000 : e;
    }
    property real reveal: sel >= 0 ? 1 : 0
    readonly property var nudges: [-500, -100, 100, 500]
    readonly property string offsetText: (offset > 0 ? "+" : "") + (offset / 1000).toFixed(1) + " s"

    component Chip: MaterialChip {
        color: "transparent"
        selectedColor: Theme.secondaryContainer
        contentColor: Theme.onSurfaceVariantColor
        selectedContentColor: Theme.onSecondaryContainerColor
        iconColor: Theme.onSurfaceVariantColor
        borderColor: Theme.outline
        borderWidth: selected ? 0 : 1
    }

    component Slider: MaterialSlider {
        color: Theme.primary
        trackColor: Theme.secondaryContainer
        handleColor: Theme.primary
        indicatorColor: Theme.inverseSurface
        indicatorTextColor: Theme.inverseOnSurface
        showStops: false
        showValueIndicator: false
    }

    component Field: MaterialTextField {
        color: "transparent"
        contentColor: Theme.onSurfaceColor
        labelColor: Theme.onSurfaceVariantColor
        accentColor: Theme.primary
        errorColor: Theme.error
        outlineColor: Theme.outline
        selectionColor: Qt.alpha(Theme.primary, 0.35)
    }

    component HelpTitle: Text {
        width: parent.width
        wrapMode: Text.WordWrap
        color: Theme.onSurfaceColor
        font.pixelSize: Theme.fsBodyLarge
        font.weight: Font.Medium
    }

    component HelpBody: Text {
        width: parent.width
        wrapMode: Text.WordWrap
        color: Theme.onSurfaceVariantColor
        font.pixelSize: Theme.fsBody
        lineHeight: 1.2
    }

    function fmt(ms) {
        const v = Math.max(0, ms);
        const m = Math.floor(v / 60000);
        const s = (v % 60000) / 1000;
        return m + ":" + (s < 10 ? "0" : "") + s.toFixed(2);
    }

    function resetSpan() {
        spanFrom = Math.max(0, selPlay - 10000);
        spanTo = selPlay + 10000;
    }

    function move(delta) {
        if (sel < 0)
            return;
        if (moveRest)
            Controller.lyrics.shiftFrom(sel, delta);
        else
            Controller.lyrics.setLineTime(sel, selTime + delta);
        resetSpan();
    }

    function playLine() {
        if (sel < 0)
            return;
        Controller.player.position = selPlay;
        if (!Controller.playing)
            Controller.toggle();
        looping = loopMode;
    }

    function act(k) {
        const L = Controller.lyrics;
        if (sel < 0)
            return;
        if (k === "play")
            playLine();
        else if (k === "now") {
            L.setLineTime(sel, stamp);
            resetSpan();
        } else if (k === "anchor") {
            L.anchorLine(sel, stamp);
            resetSpan();
            Snack.show("Anchored, drift redistributed");
        } else if (k === "text") {
            field.text = rows[sel].text;
            textDialog.open = true;
        }
    }

    onOpenChanged: {
        looping = false;
        if (!open) {
            sel = -1;
            syncing = false;
            textDialog.open = false;
            resetDialog.open = false;
            helpDialog.open = false;
            return;
        }
        Qt.callLater(function () {
            const max = Math.max(0, flick.contentHeight - flick.height);
            flick.contentY = Math.min(max, Math.max(0, (Controller.lyrics.currentLine - 2) * 72));
        });
    }
    onSelChanged: {
        looping = false;
        resetSpan();
    }
    onOffsetChanged: resetSpan()
    onLoopModeChanged: if (!loopMode)
        looping = false

    Behavior on reveal {
        SpringAnimation {
            spring: 2.4
            damping: 0.22
            epsilon: 0.005
        }
    }

    Connections {
        target: Controller.player
        function onPositionChanged() {
            if (sheet.looping && sheet.open && sheet.sel >= 0 && Controller.playing && Controller.player.position >= sheet.lineEnd - 250)
                Controller.player.position = sheet.selPlay;
        }
    }

    edge: MaterialSheet.FromBottom
    extent: height
    modal: true
    draggable: false
    showHandle: false
    radius: 0
    color: Theme.background
    scrimColor: Theme.scrim

    Item {
        width: parent.width
        height: parent.height

        MaterialAppBar {
            id: appBar
            anchors.top: parent.top
            anchors.topMargin: 32
            width: parent.width
            type: MaterialAppBar.Small
            title: "Edit lyrics"
            subtitle: sheet.syncing ? "Tap the line being sung" : (sheet.edited ? "Edited" : "")
            navigation: MaterialAppBar.Back
            navigationIconSource: "../icons/arrow_back.svg"
            color: Theme.background
            titleColor: Theme.onSurfaceColor
            subtitleColor: Theme.onSurfaceVariantColor
            iconColor: Theme.onSurfaceColor
            onNavigationClicked: sheet.open = false
        }

        MaterialIconButton {
            id: helpBtn
            z: 2
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: appBar.y + (appBar.height - height) / 2
            type: MaterialIconButton.Standard
            sizeStyle: MaterialIconButton.Small
            iconSize: 24
            stateLayer: false
            color: "transparent"
            iconColor: Theme.onSurfaceVariantColor
            iconSource: "../icons/info.svg"
            onClicked: helpDialog.open = true
        }
        Flow {
            id: chips
            anchors.top: appBar.bottom
            anchors.topMargin: 4
            x: 16
            width: parent.width - 32
            spacing: 8

            Chip {
                type: MaterialChip.Filter
                label: "Sync to line"
                selected: sheet.syncing
                showCheck: true
                onClicked: sheet.syncing = !sheet.syncing
            }

            Chip {
                type: MaterialChip.Assist
                label: "Offset " + sheet.offsetText
                visible: sheet.offset !== 0
                onClicked: Controller.lyrics.setOffset(0)
            }

            Chip {
                type: MaterialChip.Assist
                label: "Reset to LRCLIB"
                visible: sheet.dirty
                onClicked: resetDialog.open = true
            }
        }

        Flickable {
            id: flick
            anchors.top: chips.bottom
            anchors.topMargin: 8
            anchors.bottom: panel.top
            width: parent.width
            clip: true
            contentWidth: width
            contentHeight: list.height + 16
            boundsBehavior: Flickable.StopAtBounds

            MaterialList {
                id: list
                x: 16
                width: flick.width - 32
                variant: MaterialList.Standard
                selectionMode: MaterialList.Single
                selectedColor: Theme.secondaryContainer
                textColor: Theme.onSurfaceColor
                selectedTextColor: Theme.onSurfaceColor
                supportingColor: Theme.onSurfaceVariantColor
                avatarColor: Theme.secondaryContainer
                avatarTextColor: Theme.onSurfaceColor
                dividerColor: Theme.outlineVariant
                checkedIndices: sheet.sel >= 0 ? [sheet.sel] : []
                model: sheet.open ? sheet.rows.map(function (l, i) {
                    return {
                        headline: l.text === "" ? "\u2022 \u2022 \u2022" : l.text,
                        supporting: sheet.fmt(l.time + sheet.offset),
                        avatarText: String(i + 1)
                    };
                }) : []
                onClicked: (index, item) => {
                    if (sheet.syncing) {
                        Controller.lyrics.syncLine(index, Controller.player.position);
                        sheet.syncing = false;
                        Snack.show("Lyrics synced to this line");
                        return;
                    }
                    if (sheet.sel === index) {
                        sheet.sel = -1;
                        return;
                    }
                    sheet.sel = index;
                    Controller.player.position = sheet.rows[index].time + sheet.offset;
                }
            }
        }

        Rectangle {
            id: panel
            anchors.bottom: parent.bottom
            width: parent.width
            height: panelCol.height + 32
            topLeftRadius: Theme.radiusLg
            topRightRadius: Theme.radiusLg
            color: Theme.surfaceContainerHigh

            Column {
                id: panelCol
                x: 16
                y: 16
                width: parent.width - 32
                spacing: 0

                Item {
                    width: parent.width
                    height: 40

                    MaterialIconButton {
                        id: playBtn
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        type: MaterialIconButton.Filled
                        sizeStyle: MaterialIconButton.Small
                        color: Theme.primary
                        iconColor: Theme.onPrimaryColor
                        iconSource: Controller.playing ? "../icons/pause.svg" : "../icons/play.svg"
                        onClicked: Controller.toggle()
                    }

                    Text {
                        id: posLabel
                        anchors.left: playBtn.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.onSurfaceVariantColor
                        font.pixelSize: Theme.fsLabel
                        text: sheet.fmt(Controller.player.position)
                    }

                    Slider {
                        anchors.left: posLabel.right
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        from: 0
                        to: Math.max(1, Controller.player.duration)
                        value: Controller.player.position
                        onMoved: Controller.player.position = value
                    }
                }

                Item {
                    width: parent.width
                    height: editCol.height * Math.max(0, sheet.reveal)
                    clip: true
                    opacity: Math.min(1, Math.max(0, sheet.reveal))
                    enabled: sheet.sel >= 0

                    Column {
                        id: editCol
                        width: parent.width
                        topPadding: 10
                        spacing: 10

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            color: Theme.onSurfaceColor
                            font.pixelSize: Theme.fsBodyLarge
                            font.weight: Font.Medium
                            text: "Line " + (sheet.sel + 1) + " \u00B7 plays at " + sheet.fmt(sheet.selPlay)
                        }

                        Slider {
                            width: parent.width
                            from: sheet.spanFrom
                            to: sheet.spanTo
                            value: sheet.selPlay
                            onMoved: {
                                const d = value - sheet.selPlay;
                                if (sheet.moveRest)
                                    Controller.lyrics.shiftFrom(sheet.sel, d);
                                else
                                    Controller.lyrics.setLineTime(sheet.sel, value - sheet.offset);
                            }
                        }

                        MaterialButtonGroup {
                            variant: MaterialButtonGroup.Connected
                            sizeStyle: MaterialButtonGroup.Small
                            selectionMode: MaterialButtonGroup.NoSelection
                            labels: ["\u22120.5", "\u22120.1", "+0.1", "+0.5"]
                            color: Theme.secondaryContainer
                            textColor: Theme.onSecondaryContainerColor
                            onClicked: i => sheet.move(sheet.nudges[i])
                        }

                        Chip {
                            type: MaterialChip.Filter
                            label: "Move following lines too"
                            selected: sheet.moveRest
                            showCheck: true
                            onClicked: sheet.moveRest = !sheet.moveRest
                        }

                        MaterialSegmentedButton {
                            id: playMode
                            width: parent.width
                            labels: ["Play once", "Loop line"]
                            selectionMode: MaterialSegmentedButton.Single
                            currentIndex: 0
                            fillWidth: true
                            color: "transparent"
                            checkedColor: Theme.secondaryContainer
                            textColor: Theme.onSurfaceColor
                            checkedTextColor: Theme.onSecondaryContainerColor
                            borderColor: Theme.outline
                        }

                        Flow {
                            width: parent.width
                            spacing: 8

                            MaterialButton {
                                type: MaterialButton.Tonal
                                sizeStyle: MaterialButton.Small
                                label: sheet.looping ? "Looping" : "Play line"
                                color: Theme.secondaryContainer
                                contentColor: Theme.onSecondaryContainerColor
                                onClicked: sheet.act("play")
                            }

                            MaterialButton {
                                type: MaterialButton.Tonal
                                sizeStyle: MaterialButton.Small
                                label: "Set to now"
                                color: Theme.secondaryContainer
                                contentColor: Theme.onSecondaryContainerColor
                                onClicked: sheet.act("now")
                            }

                            MaterialButton {
                                type: MaterialButton.Filled
                                sizeStyle: MaterialButton.Small
                                label: "Anchor"
                                color: Theme.primary
                                contentColor: Theme.onPrimaryColor
                                onClicked: sheet.act("anchor")
                            }

                            MaterialButton {
                                type: MaterialButton.Text
                                sizeStyle: MaterialButton.Small
                                label: "Edit text"
                                iconSource: "../icons/edit.svg"
                                contentColor: Theme.primary
                                onClicked: sheet.act("text")
                            }
                        }
                    }
                }
            }
        }

        MaterialDialog {
            id: textDialog
            anchors.fill: parent
            title: "Edit line"
            confirmText: "Save"
            cancelText: "Cancel"
            color: Theme.surfaceContainerHigh
            scrimColor: Theme.scrim
            titleColor: Theme.onSurfaceColor
            textColor: Theme.onSurfaceVariantColor
            actionColor: Theme.primary
            onAccepted: {
                Controller.lyrics.editText(sheet.sel, field.text);
                sheet.resetSpan();
            }

            Field {
                id: field
                width: parent ? parent.width : 280
                type: MaterialTextField.Outlined
                label: "Line text"
            }
        }

        MaterialDialog {
            id: resetDialog
            anchors.fill: parent
            title: "Reset to LRCLIB?"
            text: "All timing edits, text edits and the offset for this song will be removed and the original LRCLIB timestamps restored."
            confirmText: "Reset"
            cancelText: "Cancel"
            destructive: true
            color: Theme.surfaceContainerHigh
            scrimColor: Theme.scrim
            titleColor: Theme.onSurfaceColor
            textColor: Theme.onSurfaceVariantColor
            actionColor: Theme.primary
            dangerColor: Theme.error
            onAccepted: {
                Controller.lyrics.resetEdits();
                Controller.lyrics.setOffset(0);
                sheet.looping = false;
                sheet.resetSpan();
                Snack.show("Restored original LRCLIB lyrics");
            }
        }

        MaterialDialog {
            id: helpDialog
            anchors.fill: parent
            title: "How the editor works"
            confirmText: "Got it"
            cancelText: ""
            color: Theme.surfaceContainerHigh
            scrimColor: Theme.scrim
            titleColor: Theme.onSurfaceColor
            textColor: Theme.onSurfaceVariantColor
            actionColor: Theme.primary

            Flickable {
                width: parent ? parent.width : 280
                height: Math.min(contentHeight, sheet.height * 0.55)
                contentWidth: width
                contentHeight: helpCol.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: helpCol
                    width: parent.width
                    spacing: 6

                    HelpTitle {
                        text: "Times shown"
                    }
                    HelpBody {
                        text: "Every time in the list is when that line will actually play. It already includes the offset, so what you see is what you hear."
                    }

                    HelpTitle {
                        text: "Sync to line"
                    }
                    HelpBody {
                        text: "Use this when the whole song is early or late by the same amount. Turn it on, wait until the singer starts any line, then tap that line. Every line shifts together so that line plays right when you tapped. The shift is stored as the offset."
                    }

                    HelpTitle {
                        text: "Offset chip"
                    }
                    HelpBody {
                        text: "Appears when the offset is not zero. Tap it to set the offset back to zero."
                    }

                    HelpTitle {
                        text: "Selecting a line"
                    }
                    HelpBody {
                        text: "Tap a line to select it. Playback jumps to it and the timing controls slide up. Tap the same line again to deselect it and hide the controls."
                    }

                    HelpTitle {
                        text: "Play and seek bar"
                    }
                    HelpBody {
                        text: "The round button plays or pauses the song. The bar next to it seeks. The song keeps playing while you edit."
                    }

                    HelpTitle {
                        text: "Timing slider and \u22120.5 / \u22120.1 / +0.1 / +0.5"
                    }
                    HelpBody {
                        text: "Move only the selected line earlier or later. Minus moves it earlier, plus moves it later. The slider covers 10 seconds either way. A line cannot go before the previous line or after the next one."
                    }

                    HelpTitle {
                        text: "Move following lines too"
                    }
                    HelpBody {
                        text: "When on, the nudge buttons and the slider move the selected line and every line after it by the same amount. Use it when everything from some point on is off."
                    }

                    HelpTitle {
                        text: "Play once / Loop line"
                    }
                    HelpBody {
                        text: "Chooses what Play line does. Play once jumps to the line and keeps playing. Loop line repeats the selected line, from its start until the next line begins, so you can nudge it and hear the result straight away. The loop stops when you select another line, choose Play once or close the editor. The loop point can be up to half a second late."
                    }

                    HelpTitle {
                        text: "Play line"
                    }
                    HelpBody {
                        text: "Jumps to the selected line and starts playing if the song was paused."
                    }

                    HelpTitle {
                        text: "Set to now"
                    }
                    HelpBody {
                        text: "Pause or play until the singer starts the selected line, then press this. Only that line takes the current playback time."
                    }

                    HelpTitle {
                        text: "Anchor"
                    }
                    HelpBody {
                        text: "Fixes drift, where lyrics are right at the start but get worse later. Select the first line and press Anchor when it is sung. Then select a line near the end and press Anchor when it is sung. Lines between two anchors are spread evenly. Lines before the first anchor and after the last one move by the same amount as that anchor."
                    }

                    HelpTitle {
                        text: "Edit text"
                    }
                    HelpBody {
                        text: "Change the words of the selected line."
                    }

                    HelpTitle {
                        text: "Reset to LRCLIB"
                    }
                    HelpBody {
                        text: "Appears when there is something to undo. After you confirm, all edits and the offset for this song are removed and the original LRCLIB timestamps return."
                    }

                    HelpTitle {
                        text: "Saving"
                    }
                    HelpBody {
                        text: "Edits are saved automatically for this song. Fetching the lyrics again will not overwrite them as long as the fetched lyrics are identical."
                    }
                }
            }
        }
    }
}
