import os
from pathlib import Path
from PySide6.QtCore import Slot, QObject, QUrl

class fileHandler(QObject):

    # Supported image formats in priority order
    SUPPORTED_IMAGE_FORMATS = ['.jpg', '.jpeg', '.png', '.webp', '.bmp', '.ico']

    def __init__(self, settings_manager=None):
        super().__init__()
        self._settings_manager = settings_manager

    def set_settings_manager(self, settings_manager):
        self._settings_manager = settings_manager

    # -- Hilfen ---------------------------------------------------------------
    def _is_hidden(self, path: Path) -> bool:
        if path.name.startswith("."):
            return True
        # Windows-Versteckt-Attribut
        try:
            attrs = getattr(path.stat(), "st_file_attributes", None)
            if attrs is not None:
                FILE_ATTRIBUTE_HIDDEN = 0x2
                FILE_ATTRIBUTE_SYSTEM = 0x4
                if attrs & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM):
                    return True
        except (FileNotFoundError, OSError):
            pass
        return False

    def _sort_children(self, items: list) -> list:
        order = "name_asc"
        if self._settings_manager is not None:
            order = self._settings_manager.sortOrder or "name_asc"

        def by_name(it):
            return it.name.lower()

        def by_mtime(it):
            try:
                return it.stat().st_mtime
            except (FileNotFoundError, OSError):
                return 0

        def by_size(it):
            try:
                return it.stat().st_size if it.is_file() else 0
            except (FileNotFoundError, OSError):
                return 0

        # Ordner vor Dateien anzeigen (sinnvoll für Browser)
        dirs = [p for p in items if p.is_dir()]
        files = [p for p in items if not p.is_dir()]

        if order == "name_desc":
            dirs.sort(key=by_name, reverse=True)
            files.sort(key=by_name, reverse=True)
        elif order == "date_desc":
            dirs.sort(key=by_mtime, reverse=True)
            files.sort(key=by_mtime, reverse=True)
        elif order == "size_desc":
            dirs.sort(key=by_name)
            files.sort(key=by_size, reverse=True)
        else:  # name_asc
            dirs.sort(key=by_name)
            files.sort(key=by_name)

        return dirs + files

    # -- Thumbnails ----------------------------------------------------------
    def _image_index(self, global_image_dir: str) -> dict:
        """Liest das Bildverzeichnis EINMAL ein: {dateiname_klein: voller_pfad}.

        Spart pro Datei/Ordner bis zu 6 Dateisystem-Abfragen (wichtig bei
        großen Ordnern und Netzlaufwerken).
        """
        index: dict = {}
        if not global_image_dir:
            return index
        try:
            with os.scandir(global_image_dir) as it:
                for entry in it:
                    index[entry.name.lower()] = entry.path
        except OSError:
            pass
        return index

    def _stop_paths(self) -> set:
        stop_paths: set = set()
        if self._settings_manager is not None:
            for d in self._settings_manager.get_main_directories():
                p = d.get("path", "")
                if p:
                    try:
                        stop_paths.add(Path(p).resolve())
                    except Exception:
                        pass
        return stop_paths

    def _lookup_image(self, name: str, image_index: dict) -> str:
        for ext in self.SUPPORTED_IMAGE_FORMATS:
            hit = image_index.get(f"{name}{ext}".lower())
            if hit:
                return QUrl.fromLocalFile(hit).toString()
        return ""

    def _find_thumbnail_for_file(self, path: Path, image_index: dict, stop_paths: set) -> str:
        found = self._lookup_image(path.stem, image_index)
        if found:
            return found

        # Sonst: Bild des nächsten übergeordneten Ordners (bis zum Hauptverzeichnis)
        current = path.parent
        while True:
            try:
                if current.resolve() in stop_paths:
                    break
            except Exception:
                pass
            found = self._lookup_image(current.name, image_index)
            if found:
                return found
            parent = current.parent
            if parent == current:
                break
            current = parent

        return ""

    def _global_image_dir(self) -> str:
        if self._settings_manager is not None:
            return self._settings_manager.get_global_image_directory()
        return ""

    @Slot(str, result=str)
    def get_file_thumbnail(self, path_str: str) -> str:
        if not path_str:
            return ""
        global_image_dir = self._global_image_dir()
        if not global_image_dir:
            return ""
        return self._find_thumbnail_for_file(
            Path(path_str), self._image_index(global_image_dir), self._stop_paths()
        )

    def get_thumbnail_for_dir(self, path_str: str) -> str:
        if not path_str:
            return ""
        global_image_dir = self._global_image_dir()
        if not global_image_dir:
            return ""
        return self._lookup_image(Path(path_str).name, self._image_index(global_image_dir))

    @Slot(str, result=dict)
    def path_to_dict(self, path) -> dict:
        """Liefert den Ordner mit seinen direkten Einträgen (eine Ebene).

        Unterordner enthalten keine 'children' – sie werden erst beim Öffnen
        geladen. Früher wurde der komplette Baum rekursiv eingelesen, was große
        Ordner wie "Filme" oder "Hörspiele" sehr langsam machte.
        """
        global_image_dir = self._global_image_dir()
        image_index = self._image_index(global_image_dir)
        stop_paths = self._stop_paths() if image_index else set()
        show_hidden = False
        if self._settings_manager is not None:
            show_hidden = self._settings_manager.showHiddenFiles
        return self._entry_dict(Path(path), image_index, stop_paths, show_hidden, depth=1)

    def _entry_dict(self, path: Path, image_index: dict, stop_paths: set,
                    show_hidden: bool, depth: int) -> dict:
        is_dir = path.is_dir()

        thumbnail_path = ""
        if image_index:
            if is_dir:
                thumbnail_path = self._lookup_image(path.name, image_index)
            else:
                thumbnail_path = self._find_thumbnail_for_file(path, image_index, stop_paths)

        d = {
            # Ordnernamen vollständig anzeigen ("Mrs. Brisby …", "… 8. Straße"),
            # nur bei Dateien die Endung entfernen
            'name': path.name if is_dir else path.stem,
            'type': 'directory' if is_dir else 'file',
            'path': str(path),
            'thumbnail': thumbnail_path
        }

        if is_dir:
            if depth > 0:
                d['children'] = []
                try:
                    items = list(path.iterdir())
                    if not show_hidden:
                        items = [it for it in items if not self._is_hidden(it)]
                    items = self._sort_children(items)
                    for item in items:
                        d['children'].append(
                            self._entry_dict(item, image_index, stop_paths, show_hidden, depth - 1)
                        )
                except PermissionError:
                    d['error'] = 'Zugriff verweigert'
                except OSError:
                    d['error'] = 'Ordner nicht lesbar'
        else:
            try:
                d['size'] = path.stat().st_size
            except OSError:
                d['size'] = 0

        return d
