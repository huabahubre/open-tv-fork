# Runs Install.cmd against the files of this working copy and a temporary folder. Needs mpv and the network (logos).
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:TEMP 'zap-install-test'
Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$dir\repo\open-tv-fork-main", "$dir\links" | Out-Null
Copy-Item "$PSScriptRoot\.." "$dir\repo\open-tv-fork-main\tv" -Recurse
Remove-Item "$dir\repo\open-tv-fork-main\tv\script-opts", "$dir\repo\open-tv-fork-main\tv\logos" -Recurse -Force -ErrorAction SilentlyContinue
Compress-Archive "$dir\repo\*" "$dir\main.zip"
$env:ZAP_TEST = $dir; $env:ZAP_ZIP = "$dir\main.zip"

function Install { cmd /c "$PSScriptRoot\..\Install.cmd" | Out-Host; if ($LASTEXITCODE) { throw "Install.cmd: $LASTEXITCODE" } }
$failed = 0
function Check($what, $ok) { if (-not $ok) { $script:failed++ }; '{0,-5} {1}' -f $(if ($ok) { 'ok' } else { 'FAIL' }), $what }

Install
Check 'program copied' (Test-Path "$dir\app\scripts\tv.lua")
Check 'photo folder created' (Test-Path "$dir\pictures\Fernsehen")
Check 'photo folder saved' ((Get-Content "$dir\app\script-opts\tv.conf") -contains "photos=$dir\pictures\Fernsehen")
Check 'shortcut with the name of the program' (Test-Path "$dir\links\Fernsehen.lnk")
Check 'start button starts with Windows' (Test-Path "$dir\links\Fernsehen Taste.lnk")
Check 'logos prepared' ((Get-ChildItem "$dir\app\logos\*.bgra").Count -gt 5)

Add-Content "$dir\app\script-opts\tv.conf" 'name=Test'
Set-Content "$dir\app\channels.m3u" '#EXTM3U'
Install
Check 'update keeps the name' ((Get-Content "$dir\app\script-opts\tv.conf") -contains 'name=Test')
Check 'update keeps her channel list' ((Get-Content "$dir\app\channels.m3u" -Raw).Trim() -eq '#EXTM3U')
"$failed failed"
Remove-Item $dir -Recurse -Force
exit $failed
