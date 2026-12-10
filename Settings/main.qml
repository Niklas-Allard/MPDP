import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

// Control statt Item: Die Schriftgröße (font) wird an alle Labels, Buttons,
// Eingabefelder usw. in den Tabs vererbt.
Control {
    id: settingsPage
    objectName: "settingsPage"
    padding: 0
    background: null

    font.pixelSize: Math.round(15 * settingsManager.fontScale)

    // Vergrößerung für große Bildschirme: Die Seite wird in einer "logischen"
    // Größe aufgebaut und dann als Ganzes skaliert. So wachsen Schrift,
    // Schalter, Eingabefelder und Abstände gleichmäßig mit.
    // 1.0 bis ca. 1400 px Fensterbreite, höchstens 1.8.
    readonly property real zoom: Math.max(1.0, Math.min(width / 1400, height / 800, 1.8))

    // Maximale Breite des Inhalts (logische Pixel) – mittig statt am linken Rand
    readonly property real contentMaxWidth: 1000 * settingsManager.fontScale

    // Popups (Ausklapplisten, Tooltips) werden im Overlay gezeichnet und erben
    // die Skalierung nicht. Darum hier allen Popups der Seite den Zoom geben.
    // Läuft regelmäßig, damit auch später erzeugte Listeneinträge erfasst werden.
    property var _zoomedPopups: []
    function _zoomPopup(p, origin) {
        if (!p || _zoomedPopups.indexOf(p) >= 0) return
        _zoomedPopups.push(p)
        p.transformOrigin = origin
        p.scale = Qt.binding(function() { return settingsPage.zoom })
    }
    function _applyPopupZoom(o) {
        if (!o) return
        if (o.popup !== undefined && o.popup !== null && o.popup.opened !== undefined)
            _zoomPopup(o.popup, Popup.TopLeft)                  // ComboBox
        else if (o.delay !== undefined && o.timeout !== undefined && o.opened !== undefined)
            _zoomPopup(o, Popup.Bottom)                         // ToolTip (über dem Element)
        var kids = o.children
        if (kids) for (var i = 0; i < kids.length; ++i) _applyPopupZoom(kids[i])
        var res = o.resources
        if (res) for (var j = 0; j < res.length; ++j) _applyPopupZoom(res[j])
        if (o.contentItem && o.contentItem !== o && kids && Array.prototype.indexOf.call(kids, o.contentItem) < 0)
            _applyPopupZoom(o.contentItem)
    }
    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: settingsPage.visible
        onTriggered: settingsPage._applyPopupZoom(zoomArea)
    }

    Item {
        id: zoomArea
        width: settingsPage.width / settingsPage.zoom
        height: settingsPage.height / settingsPage.zoom
        scale: settingsPage.zoom
        transformOrigin: Item.TopLeft

        Text {
            id: headerText
            text: "Einstellungen"
            font.pixelSize: Math.round(26 * settingsManager.fontScale)
            font.bold: true
            color: settingsManager.colorText
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 16
        }

        TabBar {
            id: tabBar
            anchors.top: headerText.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 10
            // Reiter so breit wie ihr Text (nichts wird abgekürzt)
            width: Math.min(parent.width - 32, implicitWidth)

            TabButton { text: "Darstellung"; width: implicitWidth + 24 }
            TabButton { text: "Sprachausgabe"; width: implicitWidth + 24 }
            TabButton { text: "Aussprache"; width: implicitWidth + 24 }
            TabButton { text: "Navigation"; width: implicitWidth + 24 }
            TabButton { text: "Wiedergabe"; width: implicitWidth + 24 }
            TabButton { text: "Verzeichnisse"; width: implicitWidth + 24 }
            TabButton { text: "Bildschirmschoner"; width: implicitWidth + 24 }
            TabButton { text: "Text-Filter"; width: implicitWidth + 24 }
            TabButton { text: "Shuffle"; width: implicitWidth + 24 }
            TabButton { text: "TMDB"; width: implicitWidth + 24 }
            TabButton { text: "Fenster"; width: implicitWidth + 24 }
        }

        StackLayout {
            anchors.top: tabBar.bottom
            anchors.bottom: footer.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 20
            anchors.bottomMargin: 10
            width: Math.min(parent.width - 32, settingsPage.contentMaxWidth)
            currentIndex: tabBar.currentIndex

            TabAppearance          {}
            TabSpeech              {}
            TabWordPronunciation   {}
            TabNavigation          {}
            TabPlayback            {}
            TabDirectories         {}
            TabScreensaver         {}
            TabTextFilter          {}
            TabShuffle             {}
            TabTMDB                {}
            TabWindow              {}
        }

        RowLayout {
            id: footer
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 10
            spacing: 16

            Button {
                text: "Zurück"
                onClicked: settingsPage.StackView.view.pop()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }

            Button {
                text: "Auf Standardwerte zurücksetzen"
                onClicked: resetDialog.open()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }

            Label {
                id: resetInfo
                text: "✓ Einstellungen zurückgesetzt"
                color: settingsManager.colorAccent
                visible: resetInfoTimer.running
            }

            Timer { id: resetInfoTimer; interval: 4000 }
        }
    }

    // Sicherheitsabfrage – Zurücksetzen lässt sich nicht rückgängig machen
    Dialog {
        id: resetDialog
        objectName: "resetDialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        // Popups liegen außerhalb der skalierten Fläche – daher hier selbst
        // mit dem Zoom-Faktor vergrößern
        width: 560 * settingsManager.fontScale * settingsPage.zoom
        font.pixelSize: Math.round(15 * settingsManager.fontScale * settingsPage.zoom)
        modal: true
        focus: true

        // Überschrift im Inhalt statt "title": der Material-Titel erzeugt
        // zusammen mit der festen Breite eine Binding-Loop-Warnung
        Column {
            width: resetDialog.availableWidth
            spacing: 16

            Label {
                width: parent.width
                text: "Alle Einstellungen zurücksetzen?"
                font.bold: true
                font.pixelSize: Math.round(20 * settingsManager.fontScale * settingsPage.zoom)
                wrapMode: Text.WordWrap
            }

            Label {
                width: parent.width
                text: "Darstellung, Sprachausgabe, Navigation, Wiedergabe, Bildschirmschoner und Fenster " +
                      "werden auf die Standardwerte gesetzt.\n\n" +
                      "Verzeichnisse, Aussprache-Liste, Text-Filter und Shuffle-Ordner bleiben erhalten.\n\n" +
                      "Das lässt sich nicht rückgängig machen."
                wrapMode: Text.WordWrap
            }
        }

        standardButtons: Dialog.Cancel | Dialog.Ok

        Component.onCompleted: {
            standardButton(Dialog.Ok).text = "Zurücksetzen"
            standardButton(Dialog.Cancel).text = "Abbrechen"
        }

        // Abbrechen bekommt den Fokus, damit Enter nicht versehentlich zurücksetzt
        onOpened: standardButton(Dialog.Cancel).forceActiveFocus()

        onAccepted: {
            settingsManager.reset_to_defaults()
            resetInfoTimer.restart()
        }
    }
}
