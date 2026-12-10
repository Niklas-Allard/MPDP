import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ScrollView {
    id: root
    clip: true
    contentWidth: availableWidth

    property bool showKey: false
    property bool bulkRunning: false
    property real bulkProgress: 0.0
    property string bulkCurrent: ""
    property string bulkSummary: ""

    property bool   analyzing:     false
    property int    analysisTotal:  0
    property int    analysisFound:  0
    property var    missingList:    []
    property string bulkMessage:    ""      // letzte Statusmeldung des Massen-Downloads
    property bool   analysisRun:    false   // wurde Analyse schon einmal ausgeführt?

    readonly property var posterSizeKeys: ["w92", "w154", "w185", "w342", "w500", "w780", "original"]
    readonly property var posterSizeLabels: [
        "w92  – sehr klein (~7 KB)",
        "w154 – klein     (~15 KB)",
        "w185 – klein     (~20 KB)",
        "w342 – mittel    (~50 KB)",
        "w500 – empfohlen (~90 KB)",
        "w780 – groß      (~200 KB)",
        "original – maximale Qualität"
    ]

    Component.onCompleted: {
        apiKeyField.text = tmdbManager.get_api_key()
        var idx = posterSizeKeys.indexOf(settingsManager.tmdbPosterQuality)
        qualityCombo.currentIndex = idx >= 0 ? idx : 4
    }

    Connections {
        target: tmdbManager

        function onStatus_changed(msg) {
            apiKeyStatus.text = msg
            if (root.bulkRunning) root.bulkMessage = msg
        }

        function onBulk_progress(current, total, name) {
            root.bulkRunning = true
            root.bulkProgress = total > 0 ? current / total : 0
            root.bulkCurrent = current + " / " + total + "  –  " + name
        }

        function onBulk_finished(downloaded, skipped, errors) {
            root.bulkRunning = false
            root.bulkProgress = 1.0
            root.bulkCurrent = ""
            root.bulkSummary =
                downloaded + " heruntergeladen,  " +
                skipped    + " übersprungen,  " +
                errors     + " nicht gefunden."
        }

        function onBulk_cancelled() {
            root.bulkRunning = false
            root.bulkCurrent = ""
            root.bulkSummary = "Abgebrochen."
        }

        function onAnalysis_ready(total, found, missing) {
            root.analyzing     = false
            root.analysisTotal = total
            root.analysisFound = found
            root.missingList   = missing
            root.analysisRun   = true
        }
    }

    ColumnLayout {
        width: parent.width   // parent = Inhaltsfläche der ScrollView (Breite = availableWidth)
        spacing: 20

        // API-Key
        GroupBox {
            Layout.fillWidth: true
            title: "TMDB API-Key"

            ColumnLayout {
                anchors.fill: parent
                spacing: 10

                Label {
                    id: ttHost1
                    HoverHandler { id: ttHost1Hover }
                    text: "Kostenlosen API-Key auf themoviedb.org/settings/api erstellen."
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    color: settingsManager.colorText
                    ToolTip {
                        visible: ttHost1Hover.hovered
                        delay: 500
                        text: "TMDB (The Movie Database) ist eine kostenlose Filmdatenbank.\nMit einem API-Key können automatisch Poster/Cover für Serien und Filme\nheruntergeladen werden. Die Registrierung ist kostenlos."
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: apiKeyField
                        Layout.fillWidth: true
                        placeholderText: "API-Key (v3) oder Lese-Token (v4) eingeben…"
                        echoMode: root.showKey ? TextInput.Normal : TextInput.Password
                        onAccepted: tmdbManager.save_api_key(text)
                    }

                    Button {
                        text: root.showKey ? "Verbergen" : "Anzeigen"
                        onClicked: root.showKey = !root.showKey
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }

                    Button {
                        text: "Speichern"
                        enabled: apiKeyField.text.length > 0
                        onClicked: tmdbManager.save_api_key(apiKeyField.text)
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }

                    Button {
                        text: "Verbindung testen"
                        enabled: tmdbManager.hasApiKey
                        onClicked: tmdbManager.test_connection()
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }

                    Button {
                        text: "Löschen"
                        visible: apiKeyField.text.length > 0
                        onClicked: {
                            apiKeyField.text = ""
                            tmdbManager.save_api_key("")
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }

                Label {
                    id: apiKeyStatus
                    text: ""
                    color: settingsManager.colorAccent
                    font.pixelSize: Math.round(root.font.pixelSize * 0.85)
                }

                Label {
                    text: "Der API-Key wird sicher im Windows Credential Manager gespeichert."
                    color: settingsManager.colorText
                    opacity: 0.65
                    font.pixelSize: Math.round(root.font.pixelSize * 0.85)
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }

        // Poster-Qualität
        GroupBox {
            Layout.fillWidth: true
            title: "Poster-Qualität"

            ColumnLayout {
                anchors.fill: parent
                spacing: 10

                Label {
                    id: ttHost2
                    HoverHandler { id: ttHost2Hover }
                    text: "Qualität der heruntergeladenen Poster. Höhere Qualität = größere Dateigröße."
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    color: settingsManager.colorText
                    ToolTip {
                        visible: ttHost2Hover.hovered
                        delay: 500
                        text: "Bestimmt die Auflösung der heruntergeladenen Poster-Bilder.\nEmpfohlen: w500 (~90 KB) – gutes Verhältnis aus Qualität und Dateigröße.\nw342 reicht für kleine Kacheln, 'original' nur bei sehr großen Bildschirmen nötig."
                    }
                }

                ComboBox {
                    id: qualityCombo
                    model: root.posterSizeLabels
                    Layout.fillWidth: true
                    onActivated: {
                        settingsManager.tmdbPosterQuality = root.posterSizeKeys[currentIndex]
                    }
                    ToolTip {
                        visible: qualityCombo.hovered
                        delay: 500
                        text: "Auflösung der Poster:\n• w92–w185: klein, schnell, wenig Speicher\n• w342: mittel, für normale Kachelgrößen empfohlen\n• w500: hoch, Standardempfehlung\n• w780/original: sehr hoch, für große Displays"
                    }
                }
            }
        }

        // Massen-Download
        GroupBox {
            Layout.fillWidth: true
            title: "Alle Poster auf einmal herunterladen"

            ColumnLayout {
                anchors.fill: parent
                spacing: 10

                Label {
                    text: "Durchsucht alle konfigurierten Hauptverzeichnisse und lädt für jeden " +
                          "Unterordner das erste TMDB-Ergebnis herunter. " +
                          "Ordner mit vorhandenem Poster werden übersprungen."
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    color: settingsManager.colorText
                }

                Button {
                    id: bulkDownloadButton
                    text: root.bulkRunning ? "Abbrechen" : "Alle Poster herunterladen"
                    enabled: tmdbManager.hasApiKey
                    ToolTip {
                        visible: !tmdbManager.hasApiKey && bulkDownloadButton.hovered
                        text: "Bitte zuerst einen API-Key eingeben."
                    }
                    onClicked: {
                        if (root.bulkRunning) {
                            tmdbManager.cancel_bulk_download()
                        } else {
                            root.bulkSummary  = ""
                            root.bulkMessage  = ""
                            root.bulkProgress = 0.0
                            root.bulkCurrent  = ""
                            root.bulkRunning  = true
                            tmdbManager.start_bulk_download()
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }

                ProgressBar {
                    Layout.fillWidth: true
                    visible: root.bulkRunning || root.bulkProgress > 0
                    value: root.bulkProgress
                    // Unbestimmter Modus solange noch kein Fortschritt gemeldet
                    indeterminate: root.bulkRunning && root.bulkProgress === 0
                }

                Label {
                    visible: root.bulkCurrent.length > 0
                    text: root.bulkCurrent
                    color: settingsManager.colorText
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Label {
                    visible: root.bulkMessage.length > 0
                    text: root.bulkMessage
                    color: settingsManager.colorText
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                Label {
                    visible: root.bulkSummary.length > 0
                    text: root.bulkSummary
                    color: settingsManager.colorAccent
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }

        // Poster-Analyse
        GroupBox {
            Layout.fillWidth: true
            title: "Fehlende Poster analysieren"

            ColumnLayout {
                anchors.fill: parent
                spacing: 10

                Label {
                    text: "Zeigt an, welche Ordner in den Hauptverzeichnissen noch kein Poster haben."
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    color: settingsManager.colorText
                }

                RowLayout {
                    spacing: 8

                    Button {
                        text: "Analyse starten"
                        enabled: !root.analyzing && !root.bulkRunning
                        onClicked: {
                            root.analyzing   = true
                            root.analysisRun = false
                            root.missingList = []
                            tmdbManager.analyze_missing_posters()
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }

                    BusyIndicator {
                        running: root.analyzing
                        visible: root.analyzing
                        width: root.font.pixelSize * 1.6; height: width
                    }
                }

                // Zusammenfassung
                Label {
                    visible: root.analysisRun
                    font.bold: true
                    color: root.missingList.length === 0
                           ? settingsManager.colorAccent
                           : settingsManager.colorText
                    text: {
                        if (!root.analysisRun) return ""
                        var miss = root.missingList.length
                        if (miss === 0)
                            return "✓  Alle " + root.analysisTotal + " Ordner haben ein Poster."
                        return miss + " von " + root.analysisTotal +
                               " Ordnern haben kein Poster."
                    }
                    Layout.fillWidth: true
                }

                // Liste der fehlenden Ordner
                Rectangle {
                    visible: root.analysisRun && root.missingList.length > 0
                    Layout.fillWidth: true
                    height: Math.min(root.missingList.length, 8) * Math.round(root.font.pixelSize * 2.2) + 2
                    color: settingsManager.colorBase
                    border.color: settingsManager.colorCardBorder
                    radius: 4
                    clip: true

                    ListView {
                        id: missingListView
                        anchors.fill: parent
                        model: root.missingList
                        clip: true

                        ScrollBar.vertical: ScrollBar {}

                        delegate: Rectangle {
                            width: missingListView.width
                            height: Math.round(root.font.pixelSize * 2.2)
                            color: index % 2 === 0
                                   ? "transparent"
                                   : Qt.rgba(0, 0, 0, settingsManager.theme === "dark" ? 0.15 : 0.04)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 0

                                Label {
                                    text: modelData.name
                                    color: settingsManager.colorText
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Label {
                                    text: modelData.parent
                                    color: settingsManager.colorText
                                    opacity: 0.5
                                    font.pixelSize: Math.round(root.font.pixelSize * 0.85)
                                    Layout.preferredWidth: Math.round(font.pixelSize * 6.67)
                                    horizontalAlignment: Text.AlignRight
                                    elide: Text.ElideLeft
                                }
                            }
                        }
                    }
                }

                // Hinweis + Button zum direkten Herunterladen
                RowLayout {
                    visible: root.analysisRun && root.missingList.length > 0
                    spacing: 12

                    Label {
                        text: "Direkt alle fehlenden Poster herunterladen:"
                        color: settingsManager.colorText
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                    }

                    Button {
                        text: root.bulkRunning ? "Läuft…" : "Herunterladen"
                        enabled: !root.bulkRunning && !root.analyzing && tmdbManager.hasApiKey
                        onClicked: {
                            root.bulkSummary  = ""
                            root.bulkMessage  = ""
                            root.bulkProgress = 0.0
                            root.bulkCurrent  = ""
                            root.bulkRunning  = true
                            tmdbManager.start_bulk_download()
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}