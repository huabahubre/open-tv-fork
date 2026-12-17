# Plays 75 frames of every channel without opening a window and reports which ones have picture and sound.
param([string]$Mpv = 'C:\Program Files\MPV Player\mpv.com')

$failed = 0
$name = ''
foreach ($line in Get-Content "$PSScriptRoot\channels.m3u" -Encoding UTF8) {
    if ($line -like '#EXTINF*') { $name = $line.Substring($line.LastIndexOf(',') + 1); continue }
    if (-not $line -or $line[0] -eq '#') { continue }
    $out = & $Mpv --no-config --ytdl=no --vo=null --ao=null --frames=75 --network-timeout=15 `
        --term-status-msg= $line
    $video = $out | Select-String '^VO: \[null\] (\S+)'
    $ok = $LASTEXITCODE -eq 0 -and $video -and ($out -match '^AO: ')
    if (-not $ok) { $failed++ }
    '{0,-6} {1,-16} {2}' -f $(if ($ok) { 'OK' } else { 'FAILED' }), $name, $(if ($ok) { $video.Matches[0].Groups[1].Value })
}
"$failed failed"
exit $failed
