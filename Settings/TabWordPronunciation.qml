import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtTextToSpeech

ScrollView {
    id: root
    clip: true
    contentWidth: availableWidth

    TextToSpeech {
        id: ttsProbe
        // Windows: WinRT-Stimmen, Linux: speech-dispatcher
        engine: Qt.platform.os === "windows" ? "winrt" : "speechd"
        volume: settingsManager.ttsVolume
        rate: settingsManager.ttsRate
        onStateChanged: {
            if (state === TextToSpeech.Ready || state === TextToSpeech.Error) {
                // Engine ist erst nach dem Start bereit – Listen dann einmalig füllen
                if (altLangCombo.localeList.length === 0) altLangCombo.refresh()
                // Wartenden Test erst sprechen, wenn die vorige Ausgabe wirklich beendet ist
                if (root._pendingProbe !== null) root._flushProbe()
            }
        }
    }

    // Probe-Ausgabe: Stimme und Text werden erst gesetzt, wenn die Engine
    // bereit ist. Schnelles Mehrfachklicken überschreibt nur den wartenden
    // Auftrag, statt Stimme/Sprache mitten in einer laufenden Ausgabe zu ändern
    // (das führte zu falscher Stimme und gelegentlich zum Absturz).
    property var _pendingProbe: null

    function probe(voice, text) {
        if (!voice || !text) return
        root._pendingProbe = { voice: voice, text: text }
        if (ttsProbe.state === TextToSpeech.Ready || ttsProbe.state === TextToSpeech.Error) {
            root._flushProbe()
        } else {
            ttsProbe.stop()   // → onStateChanged(Ready) → _flushProbe()
        }
    }

    function _flushProbe() {
        var p = root._pendingProbe
        root._pendingProbe = null
        if (!p) return
        ttsProbe.voice = p.voice
        ttsProbe.say(p.text)
    }

    function voiceByName(name) {
        var voices = root.getAllVoices()
        for (var i = 0; i < voices.length; i++) {
            if (voices[i].name === name) return voices[i]
        }
        return null
    }

    property var entries: []
    property var displayEntries: []
    property string filterText: ""
    property int sortMode: 0 // 0 = Wort A-Z, 1 = Wort Z-A, 2 = Stimme A-Z

    function updateDisplayEntries() {
        var list = root.entries.slice()
        var f = root.filterText.trim().toLowerCase()
        if (f.length > 0) {
            list = list.filter(function(e) {
                return e.word.toLowerCase().indexOf(f) !== -1 ||
                       e.voice.toLowerCase().indexOf(f) !== -1
            })
        }
        list.sort(function(a, b) {
            if (root.sortMode === 1) return b.word.localeCompare(a.word)
            if (root.sortMode === 2) return a.voice.localeCompare(b.voice)
            return a.word.localeCompare(b.word)
        })
        root.displayEntries = list
    }

    onFilterTextChanged: updateDisplayEntries()
    onSortModeChanged: updateDisplayEntries()

    // availableVoices() liefert nur Stimmen der aktuell gesetzten Locale (Default: Systemsprache) –
    // hier werden die Stimmen aller installierten Sprachen eingesammelt.
    // Gecacht: Das Durchschalten der Locales setzt die Stimme der Engine jedes
    // Mal auf die Standardstimme der Sprache zurück (z. B. David statt Zira).
    // Passiert das während eines Tests, spricht die falsche Stimme.
    property var _cachedVoices: null

    function getAllVoices(forceReload) {
        if (!forceReload && root._cachedVoices !== null && root._cachedVoices.length > 0)
            return root._cachedVoices
        var savedLocale = ttsProbe.locale
        var savedVoice = ttsProbe.voice
        var locales = ttsProbe.availableLocales()
        var all = []
        for (var i = 0; i < locales.length; i++) {
            ttsProbe.locale = locales[i]
            all = all.concat(ttsProbe.availableVoices())
        }
        ttsProbe.locale = savedLocale
        ttsProbe.voice = savedVoice
        root._cachedVoices = all
        return all
    }

    function loadEntries() {
        try {
            root.entries = JSON.parse(settingsManager.wordPronunciations || "[]")
        } catch (e) {
            root.entries = []
        }
        root.updateDisplayEntries()
    }

    Component.onCompleted: {
        root.loadEntries()
        altLangCombo.refresh()
    }

    Connections {
        target: settingsManager
        function onWordPronunciationsChanged() { root.loadEntries() }
    }

    ColumnLayout {
        width: parent.width   // parent = Inhaltsfläche der ScrollView (Breite = availableWidth)
        spacing: 12

        Label {
            text: "Bestimmte Wörter in einer anderen Stimme aussprechen"
            font.bold: true
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        Label {
            text: "Wenn ein Wort unten eingetragen ist, wird es beim Vorlesen mit der " +
                  "gewählten Stimme gesprochen. Der Rest bleibt in der Standard-Stimme."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        Label {
            text: "Tipp: Weitere Sprachen erscheinen hier erst, nachdem du sie unter " +
                  "Windows-Einstellungen → Zeit & Sprache → Sprache → Sprachpakete installierst. " +
                  "Nutze den Button \„Weitere Stimmen installieren\" unten."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: 0.6
            font.italic: true
        }

        // ── Eingabe für neuen Eintrag ──────────────────────────────────────────
        GroupBox {
            title: "Neues Wort hinzufügen"
            Layout.fillWidth: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        id: ttHost1
                        HoverHandler { id: ttHost1Hover }
                        text: "Wort"
                        Layout.preferredWidth: Math.round(font.pixelSize * 8)
                        ToolTip {
                            visible: ttHost1Hover.hovered
                            delay: 500
                            text: "Das Wort, das beim Vorlesen in einer anderen Stimme gesprochen werden soll.\nNur exakte Wortübereinstimmung (Groß-/Kleinschreibung egal)."
                        }
                    }
                    TextField {
                        id: wordField
                        Layout.fillWidth: true
                        placeholderText: "z. B. Hello"
                    }
                }

                // ── Sprache ───────────────────────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "Sprache"; Layout.preferredWidth: Math.round(font.pixelSize * 8) }
                    ComboBox {
                        id: altLangCombo
                        Layout.fillWidth: true

                        property var localeList: []

                        function refresh(forceReload) {
                            var voices = root.getAllVoices(forceReload === true)
                            if (voices.length === 0) return

                            // Aktuell gewählte Sprache merken, damit ein erneuter refresh()
                            // (z. B. nach dem Probehören) die Auswahl nicht zurücksetzt.
                            var prevLocaleName = (localeList.length > 0 && currentIndex >= 0 &&
                                    currentIndex < localeList.length) ? localeList[currentIndex].name : ""

                            var seen = {}
                            var locales = []
                            for (var i = 0; i < voices.length; i++) {
                                var lname = voices[i].locale.name
                                if (!seen[lname]) {
                                    seen[lname] = true
                                    locales.push(voices[i].locale)
                                }
                            }
                            localeList = locales

                            var names = []
                            for (var j = 0; j < locales.length; j++) {
                                var l = locales[j]
                                var display = l.nativeLanguageName
                                if (l.nativeTerritoryName && l.nativeTerritoryName !== l.nativeLanguageName)
                                    display += " (" + l.nativeTerritoryName + ")"
                                names.push(display)
                            }
                            model = names

                            var restoredIndex = -1
                            for (var ri = 0; ri < locales.length; ri++) {
                                if (locales[ri].name === prevLocaleName) { restoredIndex = ri; break }
                            }

                            if (restoredIndex >= 0) {
                                currentIndex = restoredIndex
                            } else {
                                // Vorauswahl: erste Sprache, die nicht der Standardsprache entspricht
                                var defVoice = settingsManager.ttsVoice
                                var defLocale = ""
                                for (var v = 0; v < voices.length; v++) {
                                    if (voices[v].name === defVoice) {
                                        defLocale = voices[v].locale.name
                                        break
                                    }
                                }
                                currentIndex = 0
                                for (var li = 0; li < locales.length; li++) {
                                    if (locales[li].name !== defLocale) { currentIndex = li; break }
                                }
                            }
                            altVoiceCombo.refresh()
                        }

                        onActivated: altVoiceCombo.refresh()
                    }
                }

                // ── Stimme ────────────────────────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "Stimme"; Layout.preferredWidth: Math.round(font.pixelSize * 8) }
                    ComboBox {
                        id: altVoiceCombo
                        Layout.fillWidth: true

                        property var voiceList: []

                        function refresh() {
                            if (altLangCombo.localeList.length === 0) return
                            var selectedLocale = altLangCombo.localeList[altLangCombo.currentIndex]
                            if (!selectedLocale) return

                            // Aktuell gewählte Stimme merken, damit ein erneuter refresh()
                            // (z. B. nach dem Probehören) die Auswahl nicht zurücksetzt.
                            var prevVoiceName = (currentIndex >= 0 && currentIndex < voiceList.length)
                                    ? voiceList[currentIndex].name : ""

                            var voices = root.getAllVoices()
                            var filtered = []
                            for (var i = 0; i < voices.length; i++) {
                                if (voices[i].locale.name === selectedLocale.name)
                                    filtered.push(voices[i])
                            }
                            voiceList = filtered

                            var names = []
                            for (var j = 0; j < filtered.length; j++) names.push(filtered[j].name)
                            model = names

                            var idx = names.indexOf(prevVoiceName)
                            currentIndex = idx >= 0 ? idx : 0
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Button {
                        id: ttHost2
                        text: "Hinzufügen"
                        enabled: wordField.text.trim().length > 0 && altVoiceCombo.count > 0
                        onClicked: {
                            settingsManager.addWordPronunciation(
                                wordField.text.trim(), altVoiceCombo.currentText)
                            wordField.text = ""
                        }
                        ToolTip {
                            visible: ttHost2.hovered
                            delay: 500
                            text: "Fügt das eingegebene Wort mit der gewählten Stimme zur Liste hinzu.\nBeim Vorlesen wird dieses Wort künftig mit der alternativen Stimme gesprochen."
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                    Button {
                        id: ttHost3
                        text: "Probehören"
                        enabled: wordField.text.trim().length > 0 && altVoiceCombo.count > 0
                        onClicked: {
                            if (altVoiceCombo.currentIndex >= 0 &&
                                    altVoiceCombo.currentIndex < altVoiceCombo.voiceList.length) {
                                root.probe(altVoiceCombo.voiceList[altVoiceCombo.currentIndex],
                                           wordField.text.trim())
                            }
                        }
                        ToolTip {
                            visible: ttHost3.hovered
                            delay: 500
                            text: "Spricht das eingegebene Wort mit der gewählten Stimme vor,\nohne es zur Liste hinzuzufügen. Zum Testen vor dem Speichern."
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                    Button {
                        id: ttHost4
                        text: "Stimmen aktualisieren"
                        onClicked: altLangCombo.refresh(true)
                        ToolTip {
                            visible: ttHost4.hovered
                            delay: 500
                            text: "Lädt die Liste verfügbarer Stimmen neu.\nNützlich nach dem Installieren neuer Windows-Sprachpakete."
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                    Button {
                        id: ttHost5
                        text: "Weitere Stimmen installieren …"
                        // Öffnet die Windows-Sprachpakete – gibt es nur unter Windows
                        visible: Qt.platform.os === "windows"
                        onClicked: Qt.openUrlExternally("ms-settings:speech")
                        ToolTip {
                            visible: ttHost5.hovered
                            delay: 500
                            text: "Öffnet die Windows-Spracheinstellungen zum Installieren\nweiterer Sprachpakete und Stimmen."
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
            }
        }

        // ── Eintrags-Liste ────────────────────────────────────────────────────
        GroupBox {
            title: "Eingetragene Wörter"
            Layout.fillWidth: true
            visible: root.entries.length > 0

            ColumnLayout {
                anchors.fill: parent
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: filterField
                        Layout.fillWidth: true
                        placeholderText: "Filtern nach Wort oder Stimme …"
                        text: root.filterText
                        onTextChanged: root.filterText = text
                    }

                    Label { text: "Sortieren:" }
                    ComboBox {
                        id: sortCombo
                        Layout.preferredWidth: Math.round(font.pixelSize * 10.67)
                        model: ["Wort (A-Z)", "Wort (Z-A)", "Stimme (A-Z)"]
                        currentIndex: root.sortMode
                        onActivated: root.sortMode = currentIndex
                    }
                }

                Label {
                    text: "Keine Treffer für den Filter."
                    visible: root.entries.length > 0 && root.displayEntries.length === 0
                    opacity: 0.6
                }

                Repeater {
                    model: root.displayEntries

                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Label {
                            text: modelData.word
                            font.bold: true
                            Layout.preferredWidth: Math.round(font.pixelSize * 10.67)
                            elide: Text.ElideRight
                        }
                        Label {
                            text: modelData.voice
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.7
                        }
                        Button {
                            text: "Test"
                            onClicked: root.probe(root.voiceByName(modelData.voice), modelData.word)
                        }
                        Button {
                            text: "Entfernen"
                            onClicked: settingsManager.removeWordPronunciation(modelData.word)
                        }
                    }
                }
            }
        }

        Label {
            text: "Keine Wörter eingetragen."
            visible: root.entries.length === 0
            opacity: 0.6
        }

        Item { Layout.fillHeight: true }
    }
}
