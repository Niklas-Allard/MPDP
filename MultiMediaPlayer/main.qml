import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia
import QtTextToSpeech

Item {
    id: multiMediaPlayerPage

    property string mediaSource: ""
    property string posterSource: ""
    property bool isPlaying: mediaplayer.playbackState === MediaPlayer.PlayingState
    property bool isAudio: {
        var lower = multiMediaPlayerPage.mediaSource.toLowerCase()
        return lower.endsWith(".mp3") || lower.endsWith(".m4a") || lower.endsWith(".aac") ||
               lower.endsWith(".flac") || lower.endsWith(".ogg") || lower.endsWith(".wav") ||
               lower.endsWith(".wma") || lower.endsWith(".opus") || lower.endsWith(".aiff") ||
               lower.endsWith(".ape")
    }
    // Playlist der Dateien im selben Ordner + Position darin (für autoPlayNext)
    property var playlist: []
    property int playlistIndex: -1
    // aus QSettings, mit sinnvollem Fallback
    property int cursorHideTimeout: settingsManager ? settingsManager.cursorHideTimeout : 5000
    // true, solange wir auf das Ende der TTS-Ansage warten, um dann das Video zu starten
    property bool pendingPlay: false
    // Beim Öffnen über "Fortführen": Titel ansagen, danach abspielen
    property bool announceOnStart: false

    onMediaSourceChanged: {
        var path = multiMediaPlayerPage.mediaSource.replace("file:///", "")
        if (path && typeof fileManager !== "undefined") {
            multiMediaPlayerPage.posterSource = fileManager.get_file_thumbnail(path)
        }
    }

    Component.onCompleted: {
        if (typeof media_DB !== "undefined") {
            media_DB.add_to_history(mediaSource.replace("file:///", ""))
        }
    }

    Component.onDestruction: tts.stop()

    // Sprachausgabe für die Ansage der nächsten Folge
    TextToSpeech {
        id: tts
        // Windows: WinRT-Stimmen, Linux: speech-dispatcher
        engine: Qt.platform.os === "windows" ? "winrt" : "speechd"
        volume: settingsManager ? settingsManager.ttsVolume : 1.0
        rate: settingsManager ? settingsManager.ttsRate : 0.0
        Component.onCompleted: multiMediaPlayerPage.applyTtsVoice()

        onSayingWord: function(word, id, start, length) { multiMediaPlayerPage._onSayingWord(start, length) }
        onStateChanged: {
            if (state === TextToSpeech.Speaking || state === TextToSpeech.Synthesizing)
                multiMediaPlayerPage._skipNextReady = false
            // Ready aus einer gewollten Unterbrechung (_advanceEarly) ignorieren
            if (state === TextToSpeech.Ready && multiMediaPlayerPage._skipNextReady) {
                multiMediaPlayerPage._skipNextReady = false
                return
            }
            if (state === TextToSpeech.Ready || state === TextToSpeech.Error) {
                // Erst die Queue abarbeiten (Stimmwechsel)
                if (multiMediaPlayerPage._ttsQueue.length > 0) {
                    multiMediaPlayerPage.speakNextFromQueue()
                    return
                }
                // Queue leer: Video starten wenn Ansage abgeschlossen
                if (multiMediaPlayerPage.pendingPlay) {
                    multiMediaPlayerPage.pendingPlay = false
                    mediaplayer.play()
                }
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
        var rest = multiMediaPlayerPage._currentSegText.substring(start + length)
        if (/[0-9A-Za-zÀ-ÖØ-öø-ÿ]/.test(rest)) return   // nicht das letzte Wort
        if (!(multiMediaPlayerPage._ttsQueue.length > 0 || multiMediaPlayerPage.pendingPlay)) return
        var r = tts.rate
        var speed = r >= 0 ? 1 + r : 1 + r * 0.5
        earlyNextTimer.interval = Math.round((100 + 70 * Math.max(1, length)) / speed)
        earlyNextTimer.restart()
    }

    Timer {
        id: earlyNextTimer
        repeat: false
        onTriggered: multiMediaPlayerPage._advanceEarly()
    }

    function _advanceEarly() {
        if (multiMediaPlayerPage._ttsQueue.length > 0) {
            multiMediaPlayerPage._skipNextReady = true
            multiMediaPlayerPage.speakNextFromQueue()
        } else if (multiMediaPlayerPage.pendingPlay) {
            // Letztes Teilstück: Wiedergabe ohne die angehängte Stille starten
            tts.stop()   // → onStateChanged(Ready) → mediaplayer.play()
        }
    }

    // Spricht eine Ansage (mit Aussprache-Liste und "-"-Pause). Ist pendingPlay
    // gesetzt, startet die Wiedergabe erst nach der Ansage.
    function announce(text) {
        earlyNextTimer.stop()
        multiMediaPlayerPage._skipNextReady = false
        tts.stop()
        multiMediaPlayerPage._ttsQueue = []
        var wordProns = []
        try { wordProns = JSON.parse(settingsManager.wordPronunciations || "[]") } catch (e) {}
        text = regexFilter.apply(text)
        if (settingsManager.ttsDashPauseEnabled && text.indexOf(" - ") >= 0) {
            var sep = settingsManager.ttsDashPauseLevel === "long" ? ". " : ", "
            text = text.split(" - ").join(sep)
        }
        multiMediaPlayerPage._ttsQueue = multiMediaPlayerPage.buildTtsSegments(text, wordProns)
        if (multiMediaPlayerPage._ttsQueue.length > 0) {
            multiMediaPlayerPage.speakNextFromQueue()
        } else if (multiMediaPlayerPage.pendingPlay) {
            multiMediaPlayerPage.pendingPlay = false
            mediaplayer.play()
        }
    }

    // Dateiname ohne Endung (für Ansagen)
    function titleFromSource(src) {
        var name = multiMediaPlayerPage.fileNameFromSource(src)
        var dot = name.lastIndexOf(".")
        return dot > 0 ? name.substring(0, dot) : name
    }
    property var _cachedVoices: null

    Connections {
        target: settingsManager
        function onTtsVoiceChanged() { multiMediaPlayerPage.applyTtsVoice() }
    }

    // availableVoices() liefert nur Stimmen der aktuell gesetzten Locale (Default: Systemsprache) –
    // hier werden die Stimmen aller installierten Sprachen eingesammelt.
    // Wird gecacht, da das Durchlaufen aller Locales (pro Aufruf) mehrere hundert ms dauern kann
    // und sonst bei jedem gesprochenen Segment (auch nach der " - "-Pause) erneut ausgeführt würde.
    function getAllVoices() {
        if (multiMediaPlayerPage._cachedVoices !== null) return multiMediaPlayerPage._cachedVoices
        var savedLocale = tts.locale
        var locales = tts.availableLocales()
        var all = []
        for (var i = 0; i < locales.length; i++) {
            tts.locale = locales[i]
            all = all.concat(tts.availableVoices())
        }
        tts.locale = savedLocale
        multiMediaPlayerPage._cachedVoices = all
        return all
    }

    // Übernimmt die in den Einstellungen gewählte Stimme (auch bei späterer Änderung)
    function applyTtsVoice() {
        if (settingsManager && settingsManager.ttsVoice) {
            var voices = multiMediaPlayerPage.getAllVoices()
            for (var i = 0; i < voices.length; i++) {
                if (voices[i].name === settingsManager.ttsVoice) {
                    tts.voice = voices[i]
                    return
                }
            }
        }
    }

    function applyVoiceByName(voiceName) {
        var voices = multiMediaPlayerPage.getAllVoices()
        for (var i = 0; i < voices.length; i++) {
            if (voices[i].name === voiceName) {
                tts.voice = voices[i]
                return
            }
        }
    }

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
        if (multiMediaPlayerPage._ttsQueue.length === 0) return
        earlyNextTimer.stop()
        var item = multiMediaPlayerPage._ttsQueue.shift()
        multiMediaPlayerPage._currentSegText = item.text
        if (item.voice) {
            multiMediaPlayerPage.applyVoiceByName(item.voice)
        } else {
            multiMediaPlayerPage.applyTtsVoice()
        }
        tts.say(item.text)
    }

    // Liefert den reinen Dateinamen aus einer "file:///..."-Quelle
    function fileNameFromSource(src) {
        var s = decodeURIComponent(src.replace(/^file:\/{3}/, ""))
        var parts = s.split("/")
        return parts[parts.length - 1]
    }

    Timer {
        id: progressTimer
        interval: 5000
        repeat: true
        // Fortschritt immer mitschreiben, damit "Fortsetzen" später greifen kann
        running: true
        onTriggered: {
            if (typeof media_DB !== "undefined") {
                media_DB.set_progress(multiMediaPlayerPage.mediaSource.replace("file:///", ""), Math.floor(mediaplayer.position / 1000))
            }
        }
    }

    MediaPlayer {
        id: mediaplayer
        source: multiMediaPlayerPage.mediaSource
        audioOutput: AudioOutput {
            id: audioOutput
            muted: true
            volume: settingsManager ? settingsManager.defaultVolume : 1.0
        }
        videoOutput: videoOutput
        position: {
            if (settingsManager && settingsManager.resumePlayback && typeof media_DB !== "undefined") {
                var pos = media_DB.get_progress(multiMediaPlayerPage.mediaSource.replace("file:///", ""))
                if (pos !== null) {
                    return pos * 1000
                }
            }
            return 0
        }
        // Wiedergabe wird bewusst manuell gesteuert (Initial-Timer bzw. nach TTS-Ansage)
        autoPlay: false

        // "Nächste Datei automatisch": am Ende zum nächsten Eintrag der Playlist springen
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.EndOfMedia &&
                    settingsManager && settingsManager.autoPlayNext &&
                    multiMediaPlayerPage.playlistIndex >= 0 &&
                    multiMediaPlayerPage.playlistIndex < multiMediaPlayerPage.playlist.length - 1) {
                multiMediaPlayerPage.playlistIndex++
                multiMediaPlayerPage.mediaSource = multiMediaPlayerPage.playlist[multiMediaPlayerPage.playlistIndex]
                if (typeof media_DB !== "undefined") {
                    media_DB.add_to_history(multiMediaPlayerPage.mediaSource.replace("file:///", ""))
                }

                if (settingsManager && settingsManager.ttsEnabled && settingsManager.announceNextFile) {
                    multiMediaPlayerPage.pendingPlay = !settingsManager || settingsManager.autoPlayOnOpen
                    multiMediaPlayerPage.announce("Nächste Folge: " +
                            multiMediaPlayerPage.fileNameFromSource(multiMediaPlayerPage.mediaSource))
                } else if (!settingsManager || settingsManager.autoPlayOnOpen) {
                    // Ohne Ansage: direkt weiterspielen
                    mediaplayer.play()
                }
            }
        }
    }

    // loads the saved position after a short delay to ensure media is ready
    Timer {
        interval: 200
        repeat: false
        running: true
        onTriggered: {
            mediaplayer.pause()
            if (settingsManager && settingsManager.resumePlayback && typeof media_DB !== "undefined") {
                var pos = media_DB.get_progress(multiMediaPlayerPage.mediaSource.replace("file:///", ""))
                if (pos !== null) {
                    mediaplayer.position = pos * 1000
                }
            }
            audioOutput.muted = false
            var autoPlay = !settingsManager || settingsManager.autoPlayOnOpen
            if (multiMediaPlayerPage.announceOnStart && settingsManager
                    && settingsManager.ttsEnabled && settingsManager.announceOnResume) {
                // Erst den Titel vorlesen, dann (falls erlaubt) abspielen
                multiMediaPlayerPage.pendingPlay = autoPlay
                multiMediaPlayerPage.announce(
                        multiMediaPlayerPage.titleFromSource(multiMediaPlayerPage.mediaSource))
            } else if (autoPlay) {
                // Nur sofort starten, wenn die Einstellung es erlaubt – sonst pausiert lassen
                mediaplayer.play()
            }
        }
    }

    VideoOutput {
        id: videoOutput
        anchors.fill: parent
        visible: !multiMediaPlayerPage.isAudio
    }

    Rectangle {
        id: audioPosterArea
        anchors.fill: parent
        color: "#111111"
        visible: multiMediaPlayerPage.isAudio

        Image {
            id: audioPosterImage
            anchors.centerIn: parent
            source: multiMediaPlayerPage.posterSource
            fillMode: Image.PreserveAspectFit
            width: Math.min(parent.width * 0.75, parent.height * 0.75)
            height: width
            visible: status === Image.Ready && source !== ""
        }

        Text {
            anchors.centerIn: parent
            text: "♪"
            font.pixelSize: 120
            color: "#444444"
            visible: !audioPosterImage.visible
        }
    }

    MouseArea {
        id: mediaPlayerMouseArea
        anchors.fill: parent
        onClicked: {
            if (mediaplayer.playbackState === MediaPlayer.PlayingState) {
                mediaplayer.pause()
            } else {
                mediaplayer.play()
            }
        }
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor 

        Timer {
            id: cursorHideTimer
            interval: multiMediaPlayerPage.cursorHideTimeout
            repeat: false
            onTriggered: {
                mediaPlayerMouseArea.cursorShape = Qt.BlankCursor
            }
        }

        onPositionChanged: {
            mediaPlayerMouseArea.cursorShape = Qt.ArrowCursor
            cursorHideTimer.restart()
        }
        onPressed: {
            mediaPlayerMouseArea.cursorShape = Qt.ArrowCursor
            cursorHideTimer.restart()
        }
        onEntered: {
            mediaPlayerMouseArea.cursorShape = Qt.ArrowCursor
            cursorHideTimer.restart()
        }
        onExited: {
            // Wenn du willst, beim Verlassen sofort wieder normaler Cursor
            mediaPlayerMouseArea.cursorShape = Qt.ArrowCursor
            cursorHideTimer.stop()
        }
    }

    Rectangle {
        id: controlBar
        // Bewusst kräftig dunkel (liegt über Video bzw. Fensterhintergrund),
        // damit die hellen Icons/Texte in jedem Theme lesbar bleiben.
        color: "#D8000000"
        radius: 10
        height: 60
        visible: mediaplayer.playbackState !== MediaPlayer.PlayingState || multiMediaPlayerPage.isAudio

        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 10

        MouseArea {
            id: controlBarMouseArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            propagateComposedEvents: false
            onClicked: (mouse) => { mouse.accepted = true }
            onPressed: (mouse) => { mouse.accepted = true }
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 10

            Button {
                icon.source: "../icons/back.svg"
                icon.width: 24
                icon.height: 24
                onClicked: multiMediaPlayerPage.StackView.view.pop()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
            Button {
                icon.source: "../icons/home.svg"
                icon.width: 24
                icon.height: 24
                onClicked: multiMediaPlayerPage.StackView.view.pop(null)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }

            // OFFIZIELLER QT SLIDER (funktioniert garantiert)
            Slider {
                id: positionSlider
                Layout.fillWidth: true
                from: 0
                to: 1.0
                value: mediaplayer.duration > 0 ? mediaplayer.position / mediaplayer.duration : 0.0
                enabled: mediaplayer.seekable && mediaplayer.duration > 0

                onMoved: {
                    mediaplayer.position = value * mediaplayer.duration
                }
            }

            Text {
                text: {
                    var posM = Math.floor(mediaplayer.position / 60000)
                    var posS = Math.floor((mediaplayer.position % 60000) / 1000)
                    var durM = Math.floor(mediaplayer.duration / 60000)
                    var durS = Math.floor((mediaplayer.duration % 60000) / 1000)
                    return posM + ":" + (posS < 10 ? "0" : "") + posS + 
                        " / " + durM + ":" + (durS < 10 ? "0" : "") + durS
                }
                color: "white"
            }
        }
    }
}