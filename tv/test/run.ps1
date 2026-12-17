# Headless test of the remote's behaviour: no window, no sound, no network. Takes about a minute.
param([string]$Mpv = 'C:\Program Files\MPV Player\mpv.com')

$dir = Join-Path $env:TEMP 'zapping-tv-test'
New-Item -ItemType Directory -Force $dir | Out-Null
[IO.File]::WriteAllText("$dir\state.txt", 'Zwei')

# A programme in the format of the two real sources: over, running, next, later.
function Get-Programme([string]$Format, [scriptblock]$Entry) {
    foreach ($p in @(-120, -60, 'vorher'), @(-60, 60, 'jetzt'), @(60, 120, 'danach'), @(120, 180, 'spaeter')) {
        & $Entry (Get-Date).AddMinutes($p[0]).ToString($Format) (Get-Date).AddMinutes($p[1]).ToString($Format) $p[2]
    }
}
$iso = "yyyy-MM-dd'T'HH:mm':00+01:00'"
$ard = @(Get-Programme $iso { @{ broadcastedOn = $args[0]; broadcastEnd = $args[1]; title = "ARD $($args[2])"; synopsis = 'Text' } })
$zdf = @(Get-Programme "dd'.'MM'.'yyyy HH:mm" { @{ airtime = $args[0]; airtimeEnd = $args[1]; titel = "ZDF $($args[2])"
    headline = $(if ($args[2] -eq 'jetzt') { 'Reihe' } else { '' }) } })
[IO.File]::WriteAllText("$dir\ard.json",
    (@{ channels = @(@{ id = 'daserste'; timeSlots = @(, $ard) }) } | ConvertTo-Json -Depth 9))
[IO.File]::WriteAllText("$dir\zdf.json",
    (@{ epgCluster = @(@{ name = 'ZDF'; teaser = $zdf }) } | ConvertTo-Json -Depth 9))
$url = 'file:///' + $dir.Replace('\', '/')

& $Mpv "--config-dir=$PSScriptRoot\.." --title=ZappingTvTest --vo=null --ao=null --force-window=no `
    "--script=$PSScriptRoot\zap.lua" `
    "--script-opts=tv-channels=$PSScriptRoot\channels.m3u,tv-state=$dir\state.txt,tv-ard=$url/ard.json,tv-zdf=$url/zdf.json" `
    --msg-level=all=error,zap=info,tv=info
$code = $LASTEXITCODE
Remove-Item -Recurse $dir
exit $code
