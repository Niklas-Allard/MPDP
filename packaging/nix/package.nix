{ lib
, stdenv
, python3
, qt6
, makeWrapper
, version ? "dev"
}:

let
  python = python3.withPackages (ps: [ ps.pyside6 ps.keyring ]);
  appId = "io.github.niklas_allard.MPDP";
in
stdenv.mkDerivation {
  pname = "mpdp";
  inherit version;

  # Nur die Projektdateien, keine lokalen venvs/Build-Ordner
  src = lib.cleanSourceWith {
    src = ../..;
    filter = path: type:
      !(builtins.elem (baseNameOf path) [
        ".git" ".venv" ".venv313" "dist" "build" "deployment" "result"
        "flatpak-build" ".flatpak-builder" "__pycache__"
      ]);
  };

  nativeBuildInputs = [ qt6.wrapQtAppsHook makeWrapper ];

  # Qt-Module, deren Plugins/QML-Importe zur Laufzeit gebraucht werden
  buildInputs = [
    qt6.qtbase
    qt6.qtdeclarative
    qt6.qtmultimedia
    qt6.qtspeech
    qt6.qtsvg
  ] ++ lib.optionals stdenv.hostPlatform.isLinux [ qt6.qtwayland ];

  dontBuild = true;
  # Python-Skript wird unten selbst mit den Qt-Pfaden umhüllt
  dontWrapQtApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/share/mpdp $out/bin
    cp -r *.py main.qml resources.rcc Settings StartPage FileBrowser MultiMediaPlayer \
      TMDB Screensaver icons $out/share/mpdp/
    ${python.interpreter} -m compileall -q $out/share/mpdp

    install -Dm644 packaging/linux/${appId}.desktop -t $out/share/applications/
    install -Dm644 packaging/linux/${appId}.metainfo.xml -t $out/share/metainfo/
    install -Dm644 packaging/icons/mpdp.svg $out/share/icons/hicolor/scalable/apps/${appId}.svg
    install -Dm644 packaging/icons/mpdp.png $out/share/icons/hicolor/256x256/apps/${appId}.png

    runHook postInstall
  '';

  # qtWrapperArgs (QT_PLUGIN_PATH, QML2_IMPORT_PATH, ...) stehen erst nach
  # dem Setup der Qt-Hooks fest -> Wrapper in postFixup erzeugen
  postFixup = ''
    makeWrapper ${python.interpreter} $out/bin/mpdp \
      --add-flags $out/share/mpdp/main.py \
      "''${qtWrapperArgs[@]}"
  '';

  meta = {
    description = "Accessible media player with speech output";
    homepage = "https://github.com/Niklas-Allard/MPDP";
    mainProgram = "mpdp";
    platforms = lib.platforms.linux;
  };
}
