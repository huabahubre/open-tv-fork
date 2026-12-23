# Test of the remote's behaviour: the window is outside the screen and never active, no sound, no network.
# Takes about two minutes.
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

# Photo channel: three pictures, one of them in a subfolder, and a file that is none.
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force "$dir\photos\Urlaub" | Out-Null
foreach ($photo in 'a.png', 'b.JPG', 'Urlaub\c.png') {
    $bitmap = New-Object Drawing.Bitmap 64, 36
    $bitmap.Save("$dir\photos\$photo")
    $bitmap.Dispose()
}
[IO.File]::WriteAllText("$dir\photos\notes.txt", 'x')

# Podcast: a feed with two episodes of 60 seconds, served by a small web server.
$wav = New-Object byte[] (44 + 8000 * 60)
[Text.Encoding]::ASCII.GetBytes('RIFF').CopyTo($wav, 0); [BitConverter]::GetBytes($wav.Length - 8).CopyTo($wav, 4)
[Text.Encoding]::ASCII.GetBytes('WAVEfmt ').CopyTo($wav, 8); [BitConverter]::GetBytes(16).CopyTo($wav, 16)
[BitConverter]::GetBytes([int16]1).CopyTo($wav, 20); [BitConverter]::GetBytes([int16]1).CopyTo($wav, 22)
[BitConverter]::GetBytes(8000).CopyTo($wav, 24); [BitConverter]::GetBytes(8000).CopyTo($wav, 28)
[BitConverter]::GetBytes([int16]1).CopyTo($wav, 32); [BitConverter]::GetBytes([int16]8).CopyTo($wav, 34)
[Text.Encoding]::ASCII.GetBytes('data').CopyTo($wav, 36); [BitConverter]::GetBytes($wav.Length - 44).CopyTo($wav, 40)
for ($i = 44; $i -lt $wav.Length; $i++) { $wav[$i] = 128 }
[IO.File]::WriteAllBytes("$dir\ep1.wav", $wav); [IO.File]::WriteAllBytes("$dir\ep2.wav", $wav)
$web = 'http://localhost:38417'
[IO.File]::WriteAllText("$dir\feed.xml", @"
<rss><channel><title>Sendung</title>
<item><title><![CDATA[Folge 2 &amp; mehr]]></title><enclosure type="audio/wav" url="$web/ep2.wav?a=1&amp;b=2"/></item>
<item><title>Folge 1</title><enclosure url='$web/ep1.wav' type="audio/wav"/></item>
</channel></rss>
"@)
$server = Start-Job -ArgumentList $dir, $web {
    param($dir, $web)
    $listener = New-Object Net.HttpListener
    $listener.Prefixes.Add("$web/")
    $listener.Start()
    while ($true) {
        $context = $listener.GetContext()
        try {
            $bytes = [IO.File]::ReadAllBytes((Join-Path $dir $context.Request.Url.LocalPath.TrimStart('/')))
            $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
            $context.Response.Close()
        } catch {}
    }
}

[IO.File]::WriteAllText("$dir\channels.m3u", [IO.File]::ReadAllText("$PSScriptRoot\channels.m3u").Replace(
    'MASTER', "$url/master.m3u8").Replace('FEED', "$web/feed.xml"))
$options = "channels=$dir\channels.m3u", "state=$dir\state.txt", "settings=$dir\settings.json", "temp=$dir",
    "photos=$dir\photos", "positions=$dir\podcasts.json", "splash=0", "audiofix=echo x>>$dir\audiofix.txt",
    "mixer=$PSScriptRoot\fake-volume.lua", "ard=$url/ard.json", "zdf=$url/zdf.json" | ForEach-Object { "tv-$_" }

& $Mpv "--config-dir=$PSScriptRoot\.." --title=ZappingTvTest --ao=null --input-ipc-server= --fullscreen=no --ontop=no --border=no `
    --geometry=1280x720+9000+9000 --focus-on=never --show-in-taskbar=no --image-display-duration=2 `
    "--script=$PSScriptRoot\zap.lua" `
    "--script-opts=$($options -join ','),dir=$dir,url=$url" `
    --msg-level=all=error,zap=info,tv=info
$code = $LASTEXITCODE
Stop-Job $server; Remove-Job $server
Remove-Item -Recurse $dir
exit $code
