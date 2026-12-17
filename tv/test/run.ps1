# Test of the remote's behaviour: the window is outside the screen and never active, no sound, no network.
# Takes about a minute.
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
# The broken channel: a list of qualities that lead nowhere.
[IO.File]::WriteAllText("$dir\master.m3u8", @'
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",DEFAULT=YES,URI="wrong.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",URI="second.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="b",DEFAULT=YES,URI="main.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="a"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=900,AVERAGE-BANDWIDTH=1,AUDIO="b",SUBTITLES="s"
https://example.invalid/high.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=500,AUDIO="a"
middle.m3u8
'@)
[IO.File]::WriteAllText("$dir\channels.m3u", [IO.File]::ReadAllText("$PSScriptRoot\channels.m3u").Replace('MASTER', "$url/master.m3u8"))
$options = "channels=$dir\channels.m3u", "state=$dir\state.txt", "settings=$dir\settings.json", "temp=$dir",
    "mixer=$PSScriptRoot\fake-volume.lua", "ard=$url/ard.json", "zdf=$url/zdf.json" | ForEach-Object { "tv-$_" }

& $Mpv "--config-dir=$PSScriptRoot\.." --title=ZappingTvTest --ao=null --fullscreen=no --ontop=no --border=no `
    --geometry=1280x720+9000+9000 --focus-on=never --show-in-taskbar=no `
    "--script=$PSScriptRoot\zap.lua" `
    "--script-opts=$($options -join ','),dir=$dir,url=$url" `
    --msg-level=all=error,zap=info,tv=info
$code = $LASTEXITCODE
Remove-Item -Recurse $dir
exit $code
