import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ApplicationWindow {
    id: window
    width: 800
    height: 600
    visible: true
    title: "MPDP"

    // Zentrales Farbschema (aus den Einstellungen). Der Material-Stil themt damit
    // Buttons, ComboBoxen, ausgewählte Einträge usw. konsistent (inkl. Dark Mode).
    Material.theme: settingsManager.theme === "light" ? Material.Light : Material.Dark
    Material.background: settingsManager.colorBackground
    Material.foreground: settingsManager.colorText
    Material.accent: settingsManager.colorAccent

    // palette zusätzlich für reine Text-Elemente / Stil-Fallbacks
    color: settingsManager.colorBackground
    palette.window: settingsManager.colorBackground
    palette.windowText: settingsManager.colorText
    palette.base: settingsManager.colorBase
    palette.text: settingsManager.colorText
    palette.button: settingsManager.colorButton
    palette.buttonText: settingsManager.colorText
    palette.highlight: settingsManager.colorAccent
    palette.highlightedText: settingsManager.colorBackground
    palette.mid: settingsManager.colorCardBorder
    palette.placeholderText: settingsManager.colorText

    // ---- Fenster (Modus, Größe, Monitor) -----------------------------------

    // Name des Hauptmonitors (beim Start liegt das Fenster immer dort)
    property string _primaryScreenName: ""
    // F11 schaltet vorübergehend zwischen Vollbild und eingestelltem Modus um
    property bool _tempFullscreenToggle: false

    // Monitor aus den Einstellungen; ist er nicht (mehr) angeschlossen → Hauptmonitor
    function targetScreen() {
        var screens = Qt.application.screens
        var wanted = settingsManager.windowScreen || _primaryScreenName
        for (var i = 0; i < screens.length; ++i)
            if (screens[i].name === wanted) return screens[i]
        for (var j = 0; j < screens.length; ++j)
            if (screens[j].name === _primaryScreenName) return screens[j]
        return screens.length > 0 ? screens[0] : null
    }

    function applyWindowSettings() {
        if (_primaryScreenName === "" && window.screen)
            _primaryScreenName = window.screen.name

        var mode = settingsManager.windowMode
        if (_tempFullscreenToggle)
            mode = (mode === "fullscreen") ? "windowed" : "fullscreen"

        var f = Qt.Window
        if (settingsManager.windowAlwaysOnTop) f |= Qt.WindowStaysOnTopHint
        if (window.flags !== f) window.flags = f

        var s = targetScreen()

        // Erst in den Normalzustand, sonst lässt sich das Fenster
        // nicht auf einen anderen Monitor verschieben
        window.showNormal()
        if (s) window.screen = s

        var sx = s ? s.virtualX : 0
        var sy = s ? s.virtualY : 0
        var sw = s ? s.desktopAvailableWidth  : 1280
        var sh = s ? s.desktopAvailableHeight : 800
        // desktopAvailable* gilt für den ganzen Desktop – auf den Monitor begrenzen
        if (s) { sw = Math.min(sw, s.width); sh = Math.min(sh, s.height) }

        if (mode === "windowed") {
            var w = Math.min(settingsManager.windowWidth,  sw)
            var h = Math.min(settingsManager.windowHeight, sh - 40)   // Platz für die Taskleiste
            window.width = w
            window.height = h
            window.x = sx + Math.round((sw - w) / 2)
            window.y = sy + Math.max(0, Math.round((sh - h) / 2))
        } else {
            // Mittig auf den Zielmonitor setzen, damit Maximieren/Vollbild dort passiert
            window.width = Math.min(1280, sw)
            window.height = Math.min(800, sh)
            window.x = sx + Math.round((sw - window.width) / 2)
            window.y = sy + Math.round((sh - window.height) / 2)
            if (mode === "maximized") window.showMaximized()
            else                       window.showFullScreen()
        }
    }

    // Kurz verzögert anwenden: mehrere Änderungen (z. B. beim Zurücksetzen
    // oder beim Schieben der Größe) werden zusammengefasst
    Timer {
        id: applyWindowTimer
        interval: 150
        onTriggered: window.applyWindowSettings()
    }

    Connections {
        target: settingsManager
        function onWindowModeChanged()        { window._tempFullscreenToggle = false; applyWindowTimer.restart() }
        function onWindowWidthChanged()       { applyWindowTimer.restart() }
        function onWindowHeightChanged()      { applyWindowTimer.restart() }
        function onWindowScreenChanged()      { applyWindowTimer.restart() }
        function onWindowAlwaysOnTopChanged() { applyWindowTimer.restart() }
    }

    Shortcut {
        sequence: "F11"
        context: Qt.ApplicationShortcut
        onActivated: {
            window._tempFullscreenToggle = !window._tempFullscreenToggle
            window.applyWindowSettings()
        }
    }

    // ---- Bildschirmschoner --------------------------------------------------

    Timer {
        id: idleTimer
        interval: settingsManager.screensaverTimeout
        repeat: false
        onTriggered: {
            if (!settingsManager.screensaverEnabled) return
            // Nicht aktivieren wenn Medien gerade abspielen
            var current = stack.currentItem
            if (current && current.isPlaying) {
                idleTimer.restart()
                return
            }
            screensaverLoader.active = true
        }
    }

    // Aktivität (Maus/Taste) → Bildschirmschoner beenden + Timer zurücksetzen
    Connections {
        target: activityMonitor
        function onActivity_detected() {
            if (screensaverLoader.active) {
                screensaverLoader.active = false
            }
            if (settingsManager.screensaverEnabled) {
                idleTimer.restart()
            } else {
                idleTimer.stop()
            }
        }
    }

    // Wenn Bildschirmschoner aktiviert/deaktiviert wird oder Timeout sich ändert
    Connections {
        target: settingsManager
        function onScreensaverEnabledChanged() {
            if (settingsManager.screensaverEnabled) {
                idleTimer.restart()
            } else {
                idleTimer.stop()
                screensaverLoader.active = false
            }
        }
        function onScreensaverTimeoutChanged() {
            idleTimer.interval = settingsManager.screensaverTimeout
            if (settingsManager.screensaverEnabled) {
                idleTimer.restart()
            }
        }
    }

    // Bildschirmschoner-Overlay (höchste Z-Ebene)
    Loader {
        id: screensaverLoader
        anchors.fill: parent
        z: 9999
        active: false
        source: active ? "Screensaver/main.qml" : ""
    }

    Component.onCompleted: {
        if (settingsManager.screensaverEnabled) {
            idleTimer.start()
        }
    }

    StackView {
        id: stack
        anchors.fill: parent

        initialItem: null

        Component.onCompleted: {
            stack.push("StartPage/main.qml")
            window.applyWindowSettings()
        }
    }

    // AltGr + S öffnet die Einstellungen.
    // Hinweis: Windows liefert AltGr als Ctrl+Alt, daher die Sequenz "Ctrl+Alt+S".
    Shortcut {
        sequences: ["Ctrl+Alt+S"]
        context: Qt.ApplicationShortcut
        onActivated: {
            // Mehrfaches Pushen vermeiden
            var current = stack.currentItem
            if (!current || String(current.objectName) !== "settingsPage") {
                stack.push("Settings/main.qml")
            }
        }
    }
}