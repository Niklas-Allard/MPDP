# Baut MPDP für Windows x64: Ordner-Build (pyside6-deploy/Nuitka),
# portables ZIP und Inno-Setup-Installer.
#
# Lokal:  powershell -ExecutionPolicy Bypass -File packaging\windows\build.ps1 -Version 1.2.3
# CI:     .github/workflows/release.yml
#
# Ergebnis in dist\release\:
#   MPDP-<Version>-windows-x64-portable.zip
#   MPDP-Setup-<Version>-x64.exe

param(
    [string]$Version = "0.0.0-dev",
    [string]$Python = "",          # Python für das Build-venv (Standard: "python" im PATH)
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
Set-Location $Root

$Venv = Join-Path $Root ".venv313"
$Py = Join-Path $Venv "Scripts\python.exe"

# --- Build-venv -------------------------------------------------------------
if (-not (Test-Path $Py)) {
    Write-Host "=== Build-venv anlegen ==="
    if (-not $Python) { $Python = "python" }
    & $Python -m venv $Venv
    if ($LASTEXITCODE) { throw "venv konnte nicht angelegt werden" }
}
Write-Host "=== Abhängigkeiten installieren ==="
& $Py -m pip install --quiet --upgrade pip
& $Py -m pip install --quiet -r requirements.txt
if ($LASTEXITCODE) { throw "pip install fehlgeschlagen" }

$env:PATH = "$Venv\Scripts;$env:PATH"
$env:VIRTUAL_ENV = "$Venv"

# --- Qt-Ressourcen ------------------------------------------------------------
Write-Host "=== resources.rcc kompilieren ==="
$Rcc = & $Py -c "import PySide6, os; print(os.path.join(os.path.dirname(PySide6.__file__), 'rcc.exe'))"
& $Rcc -binary resources.qrc -o resources.rcc
if ($LASTEXITCODE) { throw "rcc fehlgeschlagen" }

# --- Spec mit den Pfaden dieses Rechners ------------------------------------
# pysidedeploy.spec enthält einen festen python_path; für den Build eine Kopie
# mit dem venv dieses Rechners und ohne Konsolenfenster erzeugen.
# --assume-yes-for-downloads: Nuitka lädt Dependency Walker ohne Rückfrage (CI).
# (Muss im Projektroot liegen: project_dir = . ist relativ zur Spec-Datei.)
$TmpSpec = Join-Path $Root "pysidedeploy_ci_tmp.spec"
$Lines = (Get-Content pysidedeploy.spec) | ForEach-Object {
    if ($_ -match '^python_path\s*=') { "python_path = $Py" }
    elseif ($_ -match '^extra_args\s*=') { "$_ --windows-console-mode=disable --assume-yes-for-downloads" }
    else { $_ }
}
# Ohne BOM schreiben (Windows PowerShell 5 würde sonst ein BOM voranstellen,
# das configparser in pyside6-deploy nicht versteht)
[System.IO.File]::WriteAllLines($TmpSpec, [string[]]$Lines, (New-Object System.Text.UTF8Encoding $false))

# --- Ordner-Build -------------------------------------------------------------
Write-Host "=== pyside6-deploy (standalone) ==="
if (Test-Path dist\MPDP.dist) { Remove-Item dist\MPDP.dist -Recurse -Force }
try {
    pyside6-deploy -c $TmpSpec main.py --extra-modules Multimedia,TextToSpeech --mode standalone --force
} finally {
    Remove-Item $TmpSpec -ErrorAction SilentlyContinue
}
# pyside6-deploy liefert teils Exitcode 0 trotz Nuitka-Fehler -> Ausgabe prüfen
if (-not (Test-Path dist\MPDP.dist\main.exe)) {
    throw "Build fehlgeschlagen - dist\MPDP.dist\main.exe fehlt."
}

# Versehentlich mitkopierte Entwicklungsordner entfernen
foreach ($d in ".venv313", ".venv", ".github", ".git", "__pycache__", "deployment", "build", "packaging", "dist") {
    $p = Join-Path dist\MPDP.dist $d
    if (Test-Path $p) { Remove-Item $p -Recurse -Force }
}

# --- Portables ZIP ------------------------------------------------------------
$Out = Join-Path $Root "dist\release"
New-Item -ItemType Directory -Force $Out | Out-Null
$Zip = Join-Path $Out "MPDP-$Version-windows-x64-portable.zip"
if (Test-Path $Zip) { Remove-Item $Zip }
Write-Host "=== ZIP: $Zip ==="
# Ordner im ZIP heißt "MPDP" statt "MPDP.dist"
$Stage = Join-Path $env:TEMP "mpdp-zip-stage"
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
New-Item -ItemType Directory $Stage | Out-Null
Copy-Item dist\MPDP.dist (Join-Path $Stage "MPDP") -Recurse
Compress-Archive -Path (Join-Path $Stage "MPDP") -DestinationPath $Zip -CompressionLevel Optimal
Remove-Item $Stage -Recurse -Force

# --- Installer ----------------------------------------------------------------
if (-not $SkipInstaller) {
    $Iscc = @(
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $Iscc) { throw "Inno Setup 6 (ISCC.exe) nicht gefunden." }
    Write-Host "=== Inno Setup: Installer bauen ==="
    & $Iscc /Q "/DMyAppVersion=$Version" inno-setup.iss
    if ($LASTEXITCODE) { throw "ISCC fehlgeschlagen" }
    Move-Item -Force "dist\installer\MPDP-Setup-$Version-x64.exe" $Out
}

Write-Host ""
Write-Host "Fertig. Dateien in $Out :"
Get-ChildItem $Out | ForEach-Object { "  {0}  ({1:N1} MB)" -f $_.Name, ($_.Length / 1MB) }
