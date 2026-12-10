import re
from PySide6.QtCore import QObject, Slot, Signal


# Feste Aussprache-Korrekturen, die VOR den Regeln des Nutzers angewendet werden.
# Sie betreffen nur die Sprachausgabe – angezeigt wird weiterhin der Originaltext.
#   - Abkürzungen mit Punkt: die deutsche Stimme buchstabiert sonst ("MR Hublot")
#     bzw. macht nach dem Punkt eine Satzpause.
#   - "Buh": die Windows-Stimme liest das als englisches "but" ("Hui Bat").
BUILTIN_SPEECH_RULES: list[tuple[re.Pattern, str]] = [
    (re.compile(r"\bMrs\.(?=\s|$)"), "Misses"),
    (re.compile(r"\bMr\.(?=\s|$)"), "Mister"),
    (re.compile(r"\bMs\.(?=\s|$)"), "Miss"),
    (re.compile(r"\bDr\.(?=\s|$)"), "Doktor"),
    (re.compile(r"\bProf\.(?=\s|$)"), "Professor"),
    (re.compile(r"\bSt\.(?=\s|$)"), "Sankt"),
    (re.compile(r"\bNr\.(?=\s|$)"), "Nummer"),
    (re.compile(r"\bBd\.(?=\s|$)"), "Band"),
    (re.compile(r"\bvs\.(?=\s|$)"), "versus"),
    (re.compile(r"\bBuh\b"), "Buuh"),
]


def apply_builtin_rules(text: str) -> str:
    for pattern, replacement in BUILTIN_SPEECH_RULES:
        text = pattern.sub(replacement, text)
    return text


class RegexFilter(QObject):
    """Applies a list of regex substitution rules sequentially to TTS text."""

    rules_changed = Signal()

    def __init__(self, settings_manager):
        super().__init__()
        self._sm = settings_manager

    @Slot(str, result=str)
    def apply(self, text: str) -> str:
        text = apply_builtin_rules(text)
        for rule in self._sm.get_regex_rules():
            pattern = rule.get("pattern", "")
            replacement = rule.get("replacement", "")
            if not pattern:
                continue
            try:
                text = re.sub(pattern, replacement, text)
            except re.error:
                pass
        return text

    @Slot(result="QVariantList")
    def get_rules(self) -> list:
        return self._sm.get_regex_rules()

    @Slot(str, str)
    def add_rule(self, pattern: str, replacement: str):
        self._sm.add_regex_rule(pattern, replacement)
        self.rules_changed.emit()

    @Slot(int)
    def remove_rule(self, index: int):
        self._sm.remove_regex_rule(index)
        self.rules_changed.emit()

    @Slot(int, str, str)
    def update_rule(self, index: int, pattern: str, replacement: str):
        self._sm.update_regex_rule(index, pattern, replacement)
        self.rules_changed.emit()

    @Slot(str, result=bool)
    def validate_pattern(self, pattern: str) -> bool:
        try:
            re.compile(pattern)
            return True
        except re.error:
            return False
