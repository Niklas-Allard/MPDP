import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtTextToSpeech

Item {
    id: startPage

    // Damit das Grid genauso wie im FileBrowser funktioniert:
    property var folderData: null
    property int minCardWidth: settingsManager.cardMinWidth
    property int minCardHeight: settingsManager.cardMinHeight
    property int currentPage: 0

    Component.onDestruction: {
        tts.stop()
    }

    TextToSpeech {
        id: tts
        // Windows: WinRT-Stimmen, Linux: speech-dispatcher
        engine: Qt.platform.os === "windows" ? "winrt" : "speechd"
        volume: settingsManager.ttsVolume
        rate: settingsManager.ttsRate
        Component.onCompleted: startPage.applyTtsVoice()
        onSayingWord: function(word, id, start, length) { startPage._onSayingWord(start, length) }
        onStateChanged: {
            if (state === TextToSpeech.Speaking || state === TextToSpeech.Synthesizing)
                startPage._skipNextReady = false
            // Ready aus einer gewollten Unterbrechung (_advanceEarly) ignorieren
            if (state === TextToSpeech.Ready && startPage._skipNextReady) {
                startPage._skipNextReady = false
                return
            }
            if ((state === TextToSpeech.Ready || state === TextToSpeech.Error)
                    && startPage._ttsQueue.length > 0) {
                startPage.speakNextFromQueue()
            }
        }
    }

    property var _ttsQueue: []

    // ── Pausen zwischen Teilstücken verkürzen ────────────────────────────────
    // Die Windows-Stimme hängt an jede Ausgabe ca. 0,9 s Stille an. Bei
    // Wörtern mit eigener Stimme (Aussprache-Liste) wird der Text in mehrere
    // Ausgaben zerlegt – dadurch entstanden lange Pausen. Sobald das letzte Wort
    // eines Teilstücks gesprochen wird, startet das nächste nach der geschätzten
    // Wortdauer und unterbricht so die angehängte Stille.
    property string _currentSegText: ""
    property bool _skipNextReady: false

    function _onSayingWord(start, length) {
        var rest = startPage._currentSegText.substring(start + length)
        if (/[0-9A-Za-zÀ-ÖØ-öø-ÿ]/.test(rest)) return   // nicht das letzte Wort
        if (!(startPage._ttsQueue.length > 0)) return
        var r = tts.rate
        var speed = r >= 0 ? 1 + r : 1 + r * 0.5
        earlyNextTimer.interval = Math.round((100 + 70 * Math.max(1, length)) / speed)
        earlyNextTimer.restart()
    }

    Timer {
        id: earlyNextTimer
        repeat: false
        onTriggered: startPage._advanceEarly()
    }

    function _advanceEarly() {
        if (startPage._ttsQueue.length === 0) return
        startPage._skipNextReady = true
        startPage.speakNextFromQueue()
    }
    property var _cachedVoices: null

    // availableVoices() liefert nur Stimmen der aktuell gesetzten Locale (Default: Systemsprache) –
    // hier werden die Stimmen aller installierten Sprachen eingesammelt.
    // Wird gecacht, da das Durchlaufen aller Locales (pro Aufruf) mehrere hundert ms dauern kann
    // und sonst bei jedem gesprochenen Segment (auch nach der " - "-Pause) erneut ausgeführt würde.
    function getAllVoices() {
        if (startPage._cachedVoices !== null) return startPage._cachedVoices
        var savedLocale = tts.locale
        var locales = tts.availableLocales()
        var all = []
        for (var i = 0; i < locales.length; i++) {
            tts.locale = locales[i]
            all = all.concat(tts.availableVoices())
        }
        tts.locale = savedLocale
        startPage._cachedVoices = all
        return all
    }

    // Übernimmt die in den Einstellungen gewählte Stimme (auch bei späterer Änderung)
    function applyTtsVoice() {
        if (settingsManager.ttsVoice) {
            var voices = startPage.getAllVoices()
            for (var i = 0; i < voices.length; i++) {
                if (voices[i].name === settingsManager.ttsVoice) {
                    tts.voice = voices[i]
                    return
                }
            }
        }
    }

    function applyVoiceByName(voiceName) {
        var voices = startPage.getAllVoices()
        for (var i = 0; i < voices.length; i++) {
            if (voices[i].name === voiceName) {
                tts.voice = voices[i]
                return
            }
        }
    }

    // Segmentiert Text anhand der Wortaussprache-Liste in {text, voice}-Objekte.
    function buildTtsSegments(text, wordProns) {
        var segs = [{text: text, voice: null}]
        for (var i = 0; i < wordProns.length; i++) {
            var entry = wordProns[i]
            var escaped = entry.word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
            var re = new RegExp("\\b(" + escaped + ")\\b", "gi")
            var newSegs = []
            for (var j = 0; j < segs.length; j++) {
                var seg = segs[j]
                if (seg.voice !== null) { newSegs.push(seg); continue }
                var src = seg.text
                var lastIdx = 0
                var m
                re.lastIndex = 0
                while ((m = re.exec(src)) !== null) {
                    if (m.index > lastIdx)
                        newSegs.push({text: src.slice(lastIdx, m.index), voice: null})
                    newSegs.push({text: m[0], voice: entry.voice})
                    lastIdx = re.lastIndex
                }
                if (lastIdx < src.length)
                    newSegs.push({text: src.slice(lastIdx), voice: null})
            }
            segs = newSegs
        }
        var result = []
        for (var k = 0; k < segs.length; k++) {
            if (segs[k].text.trim().length === 0) continue
            result.push(segs[k])
        }
        return result
    }

    function speakNextFromQueue() {
        if (startPage._ttsQueue.length === 0) return
        earlyNextTimer.stop()
        var item = startPage._ttsQueue.shift()
        startPage._currentSegText = item.text
        if (item.voice) {
            startPage.applyVoiceByName(item.voice)
        } else {
            startPage.applyTtsVoice()
        }
        tts.say(item.text)
    }

    Connections {
        target: settingsManager
        function onTtsVoiceChanged() { startPage.applyTtsVoice() }
    }

    function speakIfEnabled(text) {
        if (!settingsManager.ttsEnabled) return
        text = regexFilter.apply(text)
        earlyNextTimer.stop()
        startPage._skipNextReady = false
        tts.stop()
        startPage._ttsQueue = []

        var wordProns = []
        try { wordProns = JSON.parse(settingsManager.wordPronunciations || "[]") } catch (e) {}

        if (settingsManager.ttsDashPauseEnabled && text.indexOf(" - ") >= 0) {
            var sep = settingsManager.ttsDashPauseLevel === "long" ? ". " : ", "
            text = text.split(" - ").join(sep)
        }
        startPage._ttsQueue = startPage.buildTtsSegments(text, wordProns)

        if (startPage._ttsQueue.length > 0) startPage.speakNextFromQueue()
    }

    // Ordner erst öffnen, wenn die Ansage hörbar begonnen hat. Das Laden des
    // Ordners blockiert kurz die Oberfläche – vorher gestartet, würde die
    // Ansage erst nach dem Seitenwechsel kommen.
    property string _pendingOpenPath: ""
    property int _openWaitMs: 0
    property bool _waitForSpeech: false

    function openFolder(path, waitForSpeech) {
        startPage._pendingOpenPath = path
        startPage._openWaitMs = 0
        startPage._waitForSpeech = waitForSpeech
        openDelayTimer.restart()
    }

    Timer {
        id: openDelayTimer
        interval: 25
        repeat: true
        onTriggered: {
            startPage._openWaitMs += interval
            var speechStarted = tts.state === TextToSpeech.Speaking
                    || tts.state === TextToSpeech.Error
            // Spätestens nach 1,5 s öffnen, falls die Sprachausgabe hängt
            if (!startPage._waitForSpeech || speechStarted || startPage._openWaitMs >= 1500) {
                stop()
                var path = startPage._pendingOpenPath
                startPage._pendingOpenPath = ""
                if (path)
                    startPage.StackView.view.push("../FileBrowser/main.qml",
                        { folderData: fileManager.path_to_dict(path) })
            }
        }
    }

    // Header mit aktuellem Pfad/Namen
    Text {
        id: headerText
        text: startPage.folderData ? startPage.folderData.name : "..."
        font.pixelSize: 20 * settingsManager.fontScale
        font.bold: true
        color: settingsManager.colorText
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 10

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: startPage.speakIfEnabled(headerText.text)
        }
    }

    GridLayout {
        id: grid
        anchors.top: headerText.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 10
        anchors.bottomMargin: 60

        columns: Math.max(1, Math.floor(width / minCardWidth))
        rows: Math.max(1, Math.floor(height / minCardHeight))
        property int cardsPerPage: columns * rows

        Repeater {
            model: mainDirs

            delegate: Rectangle {
                id: card
                Layout.fillWidth: true
                Layout.fillHeight: true
                // Cover-Verhältnis 2:3 (Bild ist 2 breit zu 3 hoch).
                // Greift nur, wenn die Karte sonst schlanker als 2:3 würde
                // (z. B. einzelne Reihe, die sich über die volle Grid-Höhe streckt).
                Layout.maximumHeight: width * 1.5
                Layout.alignment: Qt.AlignTop

                visible: index >= startPage.currentPage * grid.cardsPerPage &&
                         index < (startPage.currentPage + 1) * grid.cardsPerPage

                Component.onCompleted: {
                    console.log("Delegate created for", modelData)
                }

                radius: 10
                color: settingsManager.colorCardDirectory
                border.color: settingsManager.colorCardBorder
                clip: true

                Image {
                    id: bgImage
                    anchors.fill: parent
                    source: modelData.thumbnail || ""
                    fillMode: Image.PreserveAspectCrop
                    visible: status === Image.Ready
                }

                MouseArea {
                    id: mouseAreaCard
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: settingsManager.speakTrigger === "hover" || settingsManager.openTrigger === "hover"
                    property string pendingSpeak: ""

                    function openItem() {
                        // Ausstehende Ansage SOFORT sprechen – nicht erst, nachdem der
                        // (evtl. große) Ordner geladen und die Seite gewechselt wurde.
                        var waitForSpeech = false
                        if (speakTimer.running) {
                            speakTimer.stop()
                            startPage.speakIfEnabled(mouseAreaCard.pendingSpeak)
                            waitForSpeech = settingsManager.ttsEnabled
                        }
                        startPage.openFolder(modelData.path, waitForSpeech)
                    }

                    Timer {
                        id: speakTimer
                        interval: settingsManager.clickSpeakDelay
                        repeat: false
                        onTriggered: startPage.speakIfEnabled(mouseAreaCard.pendingSpeak)
                    }

                    // Hover-Timers laufen nur, solange die Maus über der Karte ist
                    Timer {
                        id: hoverSpeakTimer
                        interval: settingsManager.hoverDelay
                        repeat: false
                        onTriggered: startPage.speakIfEnabled(mouseAreaCard.pendingSpeak)
                    }

                    Timer {
                        id: hoverOpenTimer
                        interval: settingsManager.hoverDelay
                        repeat: false
                        onTriggered: openItem()
                    }

                    onContainsMouseChanged: {
                        if (containsMouse) {
                            if (settingsManager.speakTrigger === "hover") {
                                mouseAreaCard.pendingSpeak = modelData.name
                                hoverSpeakTimer.restart()
                            }
                            if (settingsManager.openTrigger === "hover") {
                                hoverOpenTimer.restart()
                            }
                        } else {
                            hoverSpeakTimer.stop()
                            hoverOpenTimer.stop()
                        }
                    }

                    onClicked: {
                        if (settingsManager.speakTrigger === "singleClick") {
                            mouseAreaCard.pendingSpeak = modelData.name
                            speakTimer.restart()
                        }
                        if (settingsManager.openTrigger === "singleClick") {
                            openItem()
                        }
                    }

                    onDoubleClicked: {
                        speakTimer.stop()
                        hoverSpeakTimer.stop()
                        hoverOpenTimer.stop()
                        if (settingsManager.speakTrigger === "doubleClick") {
                            mouseAreaCard.pendingSpeak = modelData.name
                            speakTimer.restart()
                        }
                        if (settingsManager.openTrigger === "doubleClick") {
                            openItem()
                        }
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    visible: !bgImage.visible
                    Text {
                        text: "📁"
                        font.pixelSize: 40 * settingsManager.fontScale
                        Layout.alignment: Qt.AlignHCenter
                        color: settingsManager.colorCardText
                    }
                    Text {
                        text: modelData.name
                        font.bold: true
                        font.pixelSize: 14 * settingsManager.fontScale
                        Layout.alignment: Qt.AlignHCenter
                        elide: Text.ElideRight
                        // Breite der Karte (nicht der ColumnLayout selbst – die richtet
                        // sich nach ihrem Inhalt, sodass "Hörspiele" auf Emoji-Breite
                        // gekürzt wurde)
                        Layout.maximumWidth: card.width - 10
                        color: settingsManager.colorCardText
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: nameLabel.height + 10
                    color: "#80000000"
                    visible: bgImage.visible

                    Text {
                        id: nameLabel
                        text: modelData.name
                        color: "white"
                        font.bold: true
                        font.pixelSize: 14 * settingsManager.fontScale
                        anchors.centerIn: parent
                        elide: Text.ElideRight
                        width: parent.width - 10
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    RowLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.margins: 10

        Button {
            icon.source: "../icons/arrow_left.svg"
            icon.width: 24
            icon.height: 24
            enabled: startPage.currentPage > 0
            // Unsichtbar machen, wenn deaktiviert und Einstellung aktiv – Platz bleibt erhalten
            opacity: (!enabled && settingsManager.hideDisabledNavButtons) ? 0 : 1
            onClicked: startPage.currentPage--
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }

        Text {
            id: pageIndicator
            property int totalItems: startPage.folderData && startPage.folderData.children
                                     ? startPage.folderData.children.length : 0
            text: (startPage.currentPage + 1) + " / " + Math.max(1, Math.ceil(totalItems / grid.cardsPerPage))
            color: settingsManager.colorText
            font.pixelSize: 16 * settingsManager.fontScale
            font.bold: true

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    startPage.speakIfEnabled("Seite " + (startPage.currentPage + 1) + " von " +
                            Math.max(1, Math.ceil(pageIndicator.totalItems / grid.cardsPerPage)))
                }
            }
        }

        Button {
            icon.source: "../icons/arrow_forward.png"
            icon.width: 24
            icon.height: 24
            property int totalItems: startPage.folderData && startPage.folderData.children
                                     ? startPage.folderData.children.length : 0
            enabled: startPage.currentPage < Math.ceil(totalItems / grid.cardsPerPage) - 1
            // Unsichtbar machen, wenn deaktiviert und Einstellung aktiv – Platz bleibt erhalten
            opacity: (!enabled && settingsManager.hideDisabledNavButtons) ? 0 : 1
            onClicked: startPage.currentPage++
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
    }
}
