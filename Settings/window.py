from PySide6.QtCore import Signal, Property


class WindowMixin:
    """Fenster-Einstellungen: Anzeigemodus, Größe, Monitor, Vordergrund."""

    # "fullscreen" = Vollbild ohne Titelleiste (Standard)
    # "maximized"  = bildschirmfüllend mit Windows-Titelleiste
    # "windowed"   = normales Fenster mit eingestellter Größe
    WINDOW_MODES = ("fullscreen", "maximized", "windowed")

    windowModeChanged = Signal()
    windowWidthChanged = Signal()
    windowHeightChanged = Signal()
    windowScreenChanged = Signal()
    windowAlwaysOnTopChanged = Signal()

    @Property(str, notify=windowModeChanged)
    def windowMode(self):
        mode = self._get("windowMode", str)
        return mode if mode in self.WINDOW_MODES else "fullscreen"

    @windowMode.setter
    def windowMode(self, value):
        value = str(value)
        if value not in self.WINDOW_MODES:
            value = "fullscreen"
        self._set("windowMode", value, self.windowModeChanged)

    @Property(int, notify=windowWidthChanged)
    def windowWidth(self):
        return self._get("windowWidth", int)

    @windowWidth.setter
    def windowWidth(self, value):
        self._set("windowWidth", max(640, int(value)), self.windowWidthChanged)

    @Property(int, notify=windowHeightChanged)
    def windowHeight(self):
        return self._get("windowHeight", int)

    @windowHeight.setter
    def windowHeight(self, value):
        self._set("windowHeight", max(480, int(value)), self.windowHeightChanged)

    # Name des Monitors (QScreen.name), leer = Hauptmonitor
    @Property(str, notify=windowScreenChanged)
    def windowScreen(self):
        return self._get("windowScreen", str)

    @windowScreen.setter
    def windowScreen(self, value):
        self._set("windowScreen", str(value), self.windowScreenChanged)

    @Property(bool, notify=windowAlwaysOnTopChanged)
    def windowAlwaysOnTop(self):
        return self._get("windowAlwaysOnTop", bool)

    @windowAlwaysOnTop.setter
    def windowAlwaysOnTop(self, value):
        self._set("windowAlwaysOnTop", bool(value), self.windowAlwaysOnTopChanged)
