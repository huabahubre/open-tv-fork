@echo off
rem Installs the TV on this PC: double-click this file. Run it again to update.
rem It installs mpv if it is missing, downloads the tv folder from GitHub, asks for the name and runs setup.ps1.
set "ZAP_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ((Get-Content -Raw -Encoding UTF8 $env:ZAP_SELF) -split ('#P'+'S#'), 2)[1]"
if not defined ZAP_TEST pause
exit /b %errorlevel%
#PS#
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # the progress bar makes downloads very slow
# For test\install.ps1: another zip, and a folder that takes the place of the real ones.
$test = $env:ZAP_TEST
$zip = if ($env:ZAP_ZIP) { $env:ZAP_ZIP } else { 'https://github.com/huabahubre/open-tv-fork/archive/refs/heads/main.zip' }
$target = if ($test) { "$test\app" } else { "$env:LOCALAPPDATA\Zap" }
$mpv = 'C:\Program Files\MPV Player\mpv.exe'

if (-not (Test-Path $mpv)) {
    'Installiere den Videoplayer mpv ...'
    winget install --id shinchiro.mpv --version 0.42.0 --exact --accept-source-agreements --accept-package-agreements
    if (-not (Test-Path $mpv)) { throw 'mpv konnte nicht installiert werden. Bitte von https://mpv.io installieren und noch einmal starten.' }
}

'Lade das Fernsehprogramm ...'
$temp = Join-Path $env:TEMP 'zap-install'
Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $temp, $target | Out-Null
if (Test-Path $zip) { Copy-Item $zip "$temp\tv.zip" } else { Invoke-WebRequest $zip -OutFile "$temp\tv.zip" -UseBasicParsing }
Expand-Archive "$temp\tv.zip" $temp
$source = (Get-ChildItem $temp -Directory | Select-Object -First 1).FullName + '\tv'
# An update keeps her own channel list. Name, settings and last channel are not in the download.
if (Test-Path "$target\channels.m3u") { Remove-Item "$source\channels.m3u" }
Copy-Item "$source\*" $target -Recurse -Force
Remove-Item $temp -Recurse -Force

$options = @{}
if ($test) { $options = @{ Pictures = "$test\pictures"; Startup = "$test\links"; Desktop = "$test\links"; NoStart = $true } }
elseif (-not (Test-Path "$target\script-opts\tv.conf")) {
    $name = Read-Host 'Wie heisst die Person, die begruesst wird? (leer lassen = keine Begruessung)'
    if ($name) { $options.Name = $name }
}
& "$target\setup.ps1" @options
''
"Fertig. Das Fernsehen startet ab jetzt mit Windows, mit Play/Pause auf der Fernbedienung, mit Strg+Alt+T oder dem Symbol auf dem Desktop."
