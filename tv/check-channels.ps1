# Plays a few seconds of every channel without opening a window and reports which ones work:
# TV needs picture and sound, radio sound, a podcast a newest episode with sound.
param(
    [string]$Mpv = 'C:\Program Files\MPV Player\mpv.com',
    [string]$List = "$PSScriptRoot\channels.m3u"
)

$failed = 0
$name = ''; $group = ''
foreach ($line in Get-Content $List -Encoding UTF8) {
    if ($line -like '#EXTINF*') {
        $name = $line.Substring($line.LastIndexOf(',') + 1)
        $group = if ($line -match 'group-title="([^"]*)"') { $Matches[1] } else { '' }
        continue
    }
    if (-not $line -or $line[0] -eq '#' -or $group -eq 'Fotos') { continue }
    $url = $line
    if ($group -eq 'Podcast') {
        $url = ''
        try {
            $feed = (Invoke-WebRequest $line -UseBasicParsing -TimeoutSec 30).Content
            if ($feed -match '<enclosure[^>]*\surl=["'']([^"'']+)') { $url = $Matches[1] -replace '&amp;', '&' }
        } catch {}
    }
    $out = if ($url) {
        & $Mpv --no-config --ytdl=no --vo=null --ao=null --frames=75 --network-timeout=15 `
            --term-status-msg= $url
    }
    $video = $out | Select-String '^VO: \[null\] (\S+)'
    $ok = $url -and $LASTEXITCODE -eq 0 -and ($out -match '^AO: ') -and ($video -or $group)
    if (-not $ok) { $failed++ }
    '{0,-6} {1,-30} {2}' -f $(if ($ok) { 'OK' } else { 'FAILED' }), $name, $(if ($video) { $video.Matches[0].Groups[1].Value } else { $group })
}
"$failed failed"
exit $failed
