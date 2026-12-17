# Headless test of the remote's behaviour: no window, no sound, no network. Takes about 50 seconds.
param([string]$Mpv = 'C:\Program Files\MPV Player\mpv.com')

$state = Join-Path $env:TEMP 'zapping-tv-test.txt'
[IO.File]::WriteAllText($state, 'Zwei')
& $Mpv "--config-dir=$PSScriptRoot\.." --title=ZappingTvTest --vo=null --ao=null --force-window=no `
    "--script=$PSScriptRoot\zap.lua" "--script-opts=tv-channels=$PSScriptRoot\channels.m3u,tv-state=$state" `
    --msg-level=all=error,zap=info,tv=info
$code = $LASTEXITCODE
Remove-Item $state
exit $code
