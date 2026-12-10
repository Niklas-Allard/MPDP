import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ScrollView {
    id: root
    clip: true
    contentWidth: availableWidth

    readonly property real labelWidth: Math.round(font.pixelSize * 18.67)

    // Anzeigename eines Monitors, z. B. "Monitor 1 – DELL S2722DGM (2560 × 1440, Hauptmonitor)"
    function screenLabel(s, i, primaryName) {
        var name = s.model || s.name || "Unbekannt"
        var txt = "Monitor " + (i + 1) + " – " + name + "  (" + s.width + " × " + s.height
        if (s.name === primaryName) txt += ", Hauptmonitor"
        return txt + ")"
    }

    // Hauptmonitor = der, auf dem das Fenster beim Start lag (siehe main.qml)
    readonly property string primaryName: {
        var w = Window.window
        return (w && w._primaryScreenName !== undefined && w._primaryScreenName !== "")
               ? w._primaryScreenName
               : (Qt.application.screens.length > 0 ? Qt.application.screens[0].name : "")
    }

    // Modell der Monitor-Auswahl; aktualisiert sich, wenn Monitore an-/abgesteckt werden
    readonly property var screenModel: {
        var list = [{ label: "Hauptmonitor", value: "" }]
        var screens = Qt.application.screens
        for (var i = 0; i < screens.length; ++i)
            list.push({ label: screenLabel(screens[i], i, primaryName), value: screens[i].name })
        return list
    }

    // Index eines Werts in einem Modell-Array (unabhängig vom Ladezustand der ComboBox)
    function indexIn(list, value) {
        for (var i = 0; i < list.length; ++i)
            if (list[i].value === value) return i
        return -1
    }

    readonly property var modeModel: [
        { label: "Vollbild (ohne Titelleiste)", value: "fullscreen" },
        { label: "Vollbild mit Titelleiste",    value: "maximized" },
        { label: "Fenster mit eigener Größe",   value: "windowed" }
    ]

    ColumnLayout {
        width: parent.width   // parent = Inhaltsfläche der ScrollView (Breite = availableWidth)
        spacing: 12

        // ---- Anzeigemodus ---------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Label {
                HoverHandler { id: ttModeHover }
                text: "Anzeigemodus"
                Layout.preferredWidth: root.labelWidth
                Layout.alignment: Qt.AlignVCenter
                wrapMode: Text.WordWrap
                ToolTip {
                    visible: ttModeHover.hovered
                    delay: 500
                    text: "• Vollbild: ganzer Bildschirm, ohne Windows-Titelleiste\n• Vollbild mit Titelleiste: maximiertes Fenster, Taskleiste und Titelleiste bleiben sichtbar\n• Fenster: normales Fenster mit fester Größe, frei verschiebbar"
                }
            }
            ComboBox {
                id: modeCombo
                Layout.fillWidth: true
                textRole: "label"
                valueRole: "value"
                model: root.modeModel
                currentIndex: Math.max(0, root.indexIn(root.modeModel, settingsManager.windowMode))
                onActivated: settingsManager.windowMode = currentValue
            }
        }

        // ---- Fenstergröße (nur im Fenster-Modus) ----------------------------
        RowLayout {
            Layout.fillWidth: true
            enabled: settingsManager.windowMode === "windowed"
            opacity: enabled ? 1.0 : 0.5
            Label {
                text: "Fensterbreite"
                Layout.preferredWidth: root.labelWidth
                Layout.alignment: Qt.AlignVCenter
                wrapMode: Text.WordWrap
            }
            SpinBox {
                id: widthBox
                from: 640; to: 7680; stepSize: 10
                editable: true
                value: settingsManager.windowWidth
                onValueModified: settingsManager.windowWidth = value
                textFromValue: function(v) { return v + " px" }
                valueFromText: function(t) { return parseInt(t) || from }
                Layout.preferredWidth: Math.round(root.font.pixelSize * 12)
            }
            Item { Layout.fillWidth: true }
        }

        RowLayout {
            Layout.fillWidth: true
            enabled: settingsManager.windowMode === "windowed"
            opacity: enabled ? 1.0 : 0.5
            Label {
                text: "Fensterhöhe"
                Layout.preferredWidth: root.labelWidth
                Layout.alignment: Qt.AlignVCenter
                wrapMode: Text.WordWrap
            }
            SpinBox {
                id: heightBox
                from: 480; to: 4320; stepSize: 10
                editable: true
                value: settingsManager.windowHeight
                onValueModified: settingsManager.windowHeight = value
                textFromValue: function(v) { return v + " px" }
                valueFromText: function(t) { return parseInt(t) || from }
                Layout.preferredWidth: Math.round(root.font.pixelSize * 12)
            }
            Item { Layout.fillWidth: true }
        }

        // Schnellauswahl gängiger Größen
        RowLayout {
            Layout.fillWidth: true
            enabled: settingsManager.windowMode === "windowed"
            opacity: enabled ? 1.0 : 0.5
            Label { text: ""; Layout.preferredWidth: root.labelWidth }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [ [1024, 768], [1280, 800], [1600, 900], [1920, 1080] ]
                    delegate: Button {
                        required property var modelData
                        text: modelData[0] + " × " + modelData[1]
                        onClicked: {
                            settingsManager.windowWidth = modelData[0]
                            settingsManager.windowHeight = modelData[1]
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
            }
        }

        // ---- Monitor ---------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Label {
                HoverHandler { id: ttScreenHover }
                text: "Monitor"
                Layout.preferredWidth: root.labelWidth
                Layout.alignment: Qt.AlignVCenter
                wrapMode: Text.WordWrap
                ToolTip {
                    visible: ttScreenHover.hovered
                    delay: 500
                    text: "Auf welchem Bildschirm das Programm erscheint.\nIst der gewählte Monitor beim Start nicht angeschlossen,\nwird der Hauptmonitor verwendet."
                }
            }
            ComboBox {
                id: screenCombo
                Layout.fillWidth: true
                textRole: "label"
                valueRole: "value"
                model: root.screenModel
                currentIndex: Math.max(0, root.indexIn(root.screenModel, settingsManager.windowScreen))
                onActivated: settingsManager.windowScreen = currentValue
            }
        }

        // Gewählter Monitor ist gerade nicht angeschlossen
        Label {
            Layout.fillWidth: true
            Layout.leftMargin: root.labelWidth + 6
            visible: settingsManager.windowScreen !== ""
                     && root.indexIn(root.screenModel, settingsManager.windowScreen) < 0
            text: "Der gespeicherte Monitor „" + settingsManager.windowScreen
                  + "“ ist nicht angeschlossen – es wird der Hauptmonitor verwendet."
            wrapMode: Text.WordWrap
            color: settingsManager.colorAccent
        }

        // ---- Immer im Vordergrund -------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Label {
                HoverHandler { id: ttTopHover }
                text: "Immer im Vordergrund"
                Layout.preferredWidth: root.labelWidth
                Layout.alignment: Qt.AlignVCenter
                wrapMode: Text.WordWrap
                ToolTip {
                    visible: ttTopHover.hovered
                    delay: 500
                    text: "Das Programm bleibt über allen anderen Fenstern,\nauch wenn ein anderes Programm angeklickt wird."
                }
            }
            Switch {
                checked: settingsManager.windowAlwaysOnTop
                onToggled: settingsManager.windowAlwaysOnTop = checked
            }
            Item { Layout.fillWidth: true }
        }

        Label {
            Layout.fillWidth: true
            Layout.topMargin: 8
            text: "Tipp: Mit F11 wechselst du jederzeit zwischen Vollbild und dem eingestellten Modus."
            wrapMode: Text.WordWrap
            font.italic: true
            opacity: 0.75
        }
    }
}
