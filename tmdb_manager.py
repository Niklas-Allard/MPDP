"""TMDB-Anbindung (Poster-Download) über die REST-API.

Nutzt bewusst nur die Standardbibliothek (urllib/json), damit keine
Zusatzpakete im EXE-Build fehlen können. Unterstützt sowohl den v3-API-Key
(32 Hex-Zeichen) als auch den v4-Lesezugriffs-Token ("eyJ…").
"""

import json
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from PySide6.QtCore import QObject, Signal, Slot, Property


class TmdbError(Exception):
    """Fehler mit einer für den Nutzer lesbaren Meldung."""


class TmdbManager(QObject):
    search_results_ready = Signal(list)
    download_finished = Signal(str)
    download_error = Signal(str)
    status_changed = Signal(str)
    apiKeyChanged = Signal()

    # current, total, folder_name
    bulk_progress = Signal(int, int, str)
    # downloaded, skipped, errors
    bulk_finished = Signal(int, int, int)
    bulk_cancelled = Signal()

    # total_folders, folders_with_poster, list of {"name", "parent"} dicts
    analysis_ready = Signal(int, int, list)

    _KEYRING_SERVICE = "MPDP_TMDB"
    _KEYRING_USER = "api_key"
    _SUPPORTED_EXTS = ['.jpg', '.jpeg', '.png', '.webp', '.bmp', '.ico']

    _API_BASE = "https://api.themoviedb.org/3"
    _IMAGE_BASE = "https://image.tmdb.org/t/p"
    _LANGUAGE = "de-DE"
    _TIMEOUT = 15
    _USER_AGENT = "MPDP/1.0"

    def __init__(self, settings_manager=None):
        super().__init__()
        self._settings_manager = settings_manager
        self._api_key = self._load_api_key()
        self._bulk_running = False
        self._cancel_bulk = False

    # ── API-Key ──────────────────────────────────────────────────────────────

    def _load_api_key(self) -> str:
        try:
            import keyring
            key = keyring.get_password(self._KEYRING_SERVICE, self._KEYRING_USER)
            if key:
                return key
        except Exception:
            pass
        from PySide6.QtCore import QSettings
        return QSettings("MPDP", "MediaPlayer").value("tmdb_api_key_fb", "", type=str)

    @Slot(result=str)
    def get_api_key(self) -> str:
        return self._api_key

    @Slot(str)
    def save_api_key(self, key: str):
        key = key.strip()
        saved = False
        try:
            import keyring
            if key:
                keyring.set_password(self._KEYRING_SERVICE, self._KEYRING_USER, key)
            else:
                try:
                    keyring.delete_password(self._KEYRING_SERVICE, self._KEYRING_USER)
                except Exception:
                    pass
            saved = True
        except Exception:
            pass
        from PySide6.QtCore import QSettings
        s = QSettings("MPDP", "MediaPlayer")
        if saved:
            # Keine Klartext-Kopie in der Registry liegen lassen
            s.remove("tmdb_api_key_fb")
        else:
            s.setValue("tmdb_api_key_fb", key)
        s.sync()
        changed = key != self._api_key
        self._api_key = key
        if changed:
            self.apiKeyChanged.emit()
        self.status_changed.emit("API-Key gespeichert." if key else "API-Key gelöscht.")

    @Slot(result=bool)
    def has_api_key(self) -> bool:
        return bool(self._api_key)

    @Property(bool, notify=apiKeyChanged)
    def hasApiKey(self) -> bool:
        return bool(self._api_key)

    # ── HTTP-Hilfsmethoden ───────────────────────────────────────────────────

    def _is_bearer_token(self) -> bool:
        # v4-Lesetoken sind JWTs und beginnen mit "eyJ"
        return self._api_key.startswith("eyJ")

    def _api_get(self, path: str, **params) -> dict:
        if not self._api_key:
            raise TmdbError("Kein API-Key gesetzt. Bitte unter Einstellungen → TMDB eintragen.")

        headers = {"Accept": "application/json", "User-Agent": self._USER_AGENT}
        if self._is_bearer_token():
            headers["Authorization"] = f"Bearer {self._api_key}"
        else:
            params["api_key"] = self._api_key

        url = f"{self._API_BASE}{path}"
        if params:
            url += "?" + urllib.parse.urlencode(params)

        req = urllib.request.Request(url, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=self._TIMEOUT) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            if e.code == 401:
                raise TmdbError("API-Key ungültig (TMDB meldet 401). Bitte Key prüfen.") from e
            if e.code == 429:
                raise TmdbError("Zu viele Anfragen an TMDB – bitte kurz warten.") from e
            raise TmdbError(f"TMDB-Fehler HTTP {e.code}.") from e
        except urllib.error.URLError as e:
            raise TmdbError(f"Keine Verbindung zu TMDB ({e.reason}).") from e
        except TimeoutError as e:
            raise TmdbError("Zeitüberschreitung bei der Verbindung zu TMDB.") from e

    def _download_image(self, poster_path: str, quality: str, dest: Path):
        url = f"{self._IMAGE_BASE}/{quality}{poster_path}"
        req = urllib.request.Request(url, headers={"User-Agent": self._USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=self._TIMEOUT) as resp:
                data = resp.read()
        except urllib.error.URLError as e:
            raise TmdbError(f"Bild-Download fehlgeschlagen ({e}).") from e
        # Erst vollständig laden, dann schreiben – keine halben Dateien bei Abbruch
        tmp = dest.with_suffix(dest.suffix + ".part")
        tmp.write_bytes(data)
        tmp.replace(dest)

    def _quality(self) -> str:
        if self._settings_manager:
            return getattr(self._settings_manager, "tmdbPosterQuality", "w500") or "w500"
        return "w500"

    def _image_dir(self) -> str:
        if self._settings_manager:
            return self._settings_manager.get_global_image_directory()
        return ""

    @Slot(str, result=str)
    def poster_preview_url(self, poster_path: str) -> str:
        if not poster_path:
            return ""
        return f"{self._IMAGE_BASE}/w185{poster_path}"

    # ── Verbindungstest ──────────────────────────────────────────────────────

    @Slot()
    def test_connection(self):
        self.status_changed.emit("Verbindung wird geprüft…")
        threading.Thread(target=self._do_test_connection, daemon=True).start()

    def _do_test_connection(self):
        try:
            self._api_get("/configuration")
            kind = "Lese-Token (v4)" if self._is_bearer_token() else "API-Key (v3)"
            self.status_changed.emit(f"✓ Verbindung zu TMDB funktioniert ({kind}).")
        except TmdbError as e:
            self.status_changed.emit(str(e))
        except Exception as e:
            self.status_changed.emit(f"Unerwarteter Fehler: {e}")

    # ── Suche ────────────────────────────────────────────────────────────────

    @Slot(str, str)
    def search(self, query: str, media_type: str):
        """media_type: 'movie' | 'tv' | 'multi'"""
        self.status_changed.emit("Suche läuft…")
        threading.Thread(
            target=self._do_search, args=(query.strip(), media_type), daemon=True
        ).start()

    @staticmethod
    def _to_result(r: dict, media_type: str) -> dict:
        if media_type == "movie":
            title = r.get("title") or r.get("original_title") or ""
            year = (r.get("release_date") or "")[:4]
        else:
            title = r.get("name") or r.get("original_name") or ""
            year = (r.get("first_air_date") or "")[:4]
        return {
            "id": int(r.get("id", 0)),
            "title": str(title),
            "poster_path": str(r.get("poster_path") or ""),
            "media_type": media_type,
            "year": str(year),
        }

    def _do_search(self, query: str, media_type: str):
        results: list[dict] = []
        try:
            if media_type in ("movie", "multi"):
                data = self._api_get("/search/movie", query=query, language=self._LANGUAGE)
                results += [self._to_result(r, "movie") for r in data.get("results", [])[:15]]
            if media_type in ("tv", "multi"):
                data = self._api_get("/search/tv", query=query, language=self._LANGUAGE)
                results += [self._to_result(r, "tv") for r in data.get("results", [])[:15]]

            self.search_results_ready.emit(results[:30])
            n = len(results)
            self.status_changed.emit(
                f"{n} Ergebnis{'se' if n != 1 else ''} gefunden." if n else "Keine Ergebnisse."
            )
        except Exception as e:
            self.status_changed.emit(f"Suchfehler: {e}")
            self.search_results_ready.emit([])

    # ── Download ─────────────────────────────────────────────────────────────

    @Slot(int, str, str)
    def download_poster(self, tmdb_id: int, media_type: str, target_name: str):
        self.status_changed.emit("Poster wird heruntergeladen…")
        threading.Thread(
            target=self._do_download,
            args=(tmdb_id, media_type, target_name),
            daemon=True,
        ).start()

    def _do_download(self, tmdb_id: int, media_type: str, target_name: str):
        image_dir = self._image_dir()
        if not image_dir:
            self.download_error.emit(
                "Kein Bilderverzeichnis konfiguriert (Einstellungen → Verzeichnisse)."
            )
            return

        try:
            kind = "movie" if media_type == "movie" else "tv"
            details = self._api_get(f"/{kind}/{int(tmdb_id)}", language=self._LANGUAGE)
            poster_path = details.get("poster_path")
            if not poster_path:
                self.download_error.emit("Kein Poster für diesen Titel verfügbar.")
                return

            dest = Path(image_dir) / f"{target_name}.jpg"
            self._download_image(poster_path, self._quality(), dest)
            self.download_finished.emit(str(dest))
            self.status_changed.emit(f"Gespeichert: {dest.name}")
        except Exception as e:
            self.download_error.emit(f"Download fehlgeschlagen: {e}")

    # ── Massen-Download ──────────────────────────────────────────────────────

    @Slot()
    def start_bulk_download(self):
        if self._bulk_running:
            return
        self._cancel_bulk = False
        self._bulk_running = True
        threading.Thread(target=self._do_bulk_download, daemon=True).start()

    @Slot()
    def cancel_bulk_download(self):
        self._cancel_bulk = True

    def _collect_folders(self) -> list[Path]:
        """Gibt alle Unterordner aus allen Hauptverzeichnissen zurück."""
        sm = self._settings_manager
        if not sm:
            return []
        folders: list[Path] = []
        for d in sm.get_main_directories():
            p = Path(d.get("path", ""))
            try:
                if p.is_dir():
                    for sub in sorted(p.iterdir()):
                        if sub.is_dir():
                            folders.append(sub)
            except OSError:
                continue
        return folders

    def _poster_exists(self, image_dir: str, name: str) -> bool:
        return any(
            (Path(image_dir) / f"{name}{ext}").exists()
            for ext in self._SUPPORTED_EXTS
        )

    def _do_bulk_download(self):
        try:
            self._run_bulk()
        except Exception as e:
            # Darf nie still sterben, sonst hängt die UI auf "läuft…"
            self.status_changed.emit(f"Massen-Download abgebrochen: {e}")
            self.bulk_finished.emit(0, 0, 0)
        finally:
            self._bulk_running = False

    def _first_poster(self, name: str) -> str | None:
        data = self._api_get(
            "/search/multi", query=name, language=self._LANGUAGE, include_adult="false"
        )
        for r in data.get("results", []):
            if r.get("media_type") not in ("movie", "tv"):
                continue
            if r.get("poster_path"):
                return r["poster_path"]
        return None

    def _run_bulk(self):
        if not self._settings_manager:
            self.status_changed.emit("Kein SettingsManager verfügbar.")
            self.bulk_finished.emit(0, 0, 0)
            return

        image_dir = self._image_dir()
        if not image_dir:
            self.status_changed.emit(
                "Kein Bilderverzeichnis konfiguriert (Einstellungen → Verzeichnisse)."
            )
            self.bulk_finished.emit(0, 0, 0)
            return

        # Vorab prüfen, damit ein falscher Key nicht als "nicht gefunden" erscheint
        try:
            self._api_get("/configuration")
        except TmdbError as e:
            self.status_changed.emit(str(e))
            self.bulk_finished.emit(0, 0, 0)
            return

        quality = self._quality()
        folders = self._collect_folders()
        total = len(folders)
        downloaded = skipped = errors = 0
        last_error = ""

        for i, folder in enumerate(folders):
            if self._cancel_bulk:
                self.bulk_cancelled.emit()
                return

            name = folder.name
            self.bulk_progress.emit(i + 1, total, name)

            if self._poster_exists(image_dir, name):
                skipped += 1
                continue

            try:
                poster_path = self._first_poster(name)
                if not poster_path:
                    errors += 1
                else:
                    self._download_image(poster_path, quality, Path(image_dir) / f"{name}.jpg")
                    downloaded += 1
            except Exception as e:
                errors += 1
                last_error = str(e)

            # Pause zwischen Anfragen, damit TMDB-Rate-Limit nicht überschritten wird
            time.sleep(0.3)

        if last_error:
            self.status_changed.emit(f"Letzter Fehler: {last_error}")
        self.bulk_finished.emit(downloaded, skipped, errors)

    # ── Poster-Analyse ───────────────────────────────────────────────────────

    @Slot()
    def analyze_missing_posters(self):
        threading.Thread(target=self._do_analyze, daemon=True).start()

    def _do_analyze(self):
        try:
            sm = self._settings_manager
            if not sm:
                self.analysis_ready.emit(0, 0, [])
                return

            image_dir = self._image_dir()
            folders = self._collect_folders()

            missing: list[dict] = []
            for folder in folders:
                if not image_dir or not self._poster_exists(image_dir, folder.name):
                    missing.append({
                        "name":   folder.name,
                        "parent": folder.parent.name,
                    })

            self.analysis_ready.emit(len(folders), len(folders) - len(missing), missing)
        except Exception as e:
            self.status_changed.emit(f"Analyse fehlgeschlagen: {e}")
            self.analysis_ready.emit(0, 0, [])
