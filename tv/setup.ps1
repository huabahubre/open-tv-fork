# Run once on the media PC (and again after changing channels.m3u, for new logos).
# Saves her name, prepares the channel logos, and creates two shortcuts:
# autostart with Windows, and Ctrl+Alt+T from anywhere.
#   .\setup.ps1 -Name "Oma"
param(
    [string]$Name,
    [string]$Mpv = 'C:\Program Files\MPV Player\mpv.exe',
    [string]$Startup = [Environment]::GetFolderPath('Startup'),
    [string]$Desktop = [Environment]::GetFolderPath('Desktop')
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not (Test-Path $Mpv)) { throw "mpv not found at $Mpv. Install it with: winget install shinchiro.mpv" }

if ($Name) {
    New-Item -ItemType Directory -Force "$PSScriptRoot\script-opts" | Out-Null
    # No BOM: mpv would read it as part of the first option.
    [IO.File]::WriteAllText("$PSScriptRoot\script-opts\tv.conf", "name=$Name`n")
}

# mpv draws raw premultiplied BGRA, so fit each logo into a transparent 320x180 canvas (size known to tv.lua).
function Convert-Logo([string]$Source, [string]$Target) {
    $w = 320; $h = 180
    $image = [Drawing.Image]::FromFile($Source)
    $canvas = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format32bppPArgb)
    $graphics = [Drawing.Graphics]::FromImage($canvas)
    try {
        $graphics.InterpolationMode = 'HighQualityBicubic'
        $scale = [Math]::Min($w / $image.Width, $h / $image.Height)
        $iw = $image.Width * $scale; $ih = $image.Height * $scale
        $graphics.DrawImage($image, [single](($w - $iw) / 2), [single](($h - $ih) / 2), [single]$iw, [single]$ih)
        $graphics.Flush()
        $data = $canvas.LockBits((New-Object Drawing.Rectangle 0, 0, $w, $h), 'ReadOnly', $canvas.PixelFormat)
        $bytes = New-Object byte[] ($w * $h * 4)
        [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
        $canvas.UnlockBits($data)
        [IO.File]::WriteAllBytes($Target, $bytes)
    } finally {
        $graphics.Dispose(); $canvas.Dispose(); $image.Dispose()
    }
}

New-Item -ItemType Directory -Force "$PSScriptRoot\logos" | Out-Null
$download = Join-Path $env:TEMP 'zapping-tv-logo'
foreach ($line in Get-Content "$PSScriptRoot\channels.m3u" -Encoding UTF8) {
    if ($line -notmatch 'tvg-id="([\w-]+)" tvg-logo="(https://[^"]+)"') { continue }
    $id = $Matches[1]; $url = $Matches[2]
    $target = "$PSScriptRoot\logos\$id.bgra"
    if (Test-Path $target) { continue }
    try {
        Invoke-WebRequest $url -OutFile $download -UseBasicParsing
        Convert-Logo $download $target
        "Logo $id"
    } catch {
        # The TV works without it and just shows the name.
        Write-Warning "No logo for $id, run setup again later. $($_.Exception.Message)"
    }
    Start-Sleep -Seconds 3 # Wikimedia blocks faster downloads
}
Remove-Item $download -ErrorAction SilentlyContinue

$shell = New-Object -ComObject WScript.Shell
foreach ($folder in $Startup, $Desktop) {
    $shortcut = $shell.CreateShortcut("$folder\Fernsehen.lnk")
    $shortcut.TargetPath = $Mpv
    $shortcut.Arguments = "`"--config-dir=$PSScriptRoot`""
    $shortcut.WorkingDirectory = $PSScriptRoot
    # Windows only honours shortcut keys on the desktop and in the start menu.
    if ($folder -eq $Desktop) { $shortcut.Hotkey = 'Ctrl+Alt+T' }
    $shortcut.Save()
    "Shortcut $folder\Fernsehen.lnk"
}
