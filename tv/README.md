# Zapping TV

A fullscreen TV for someone who does not want to use a computer: one button starts it, two buttons
change the channel, two change the volume. It is [mpv](https://mpv.io) with a small script, nothing to build.

## Set up the media PC (Windows)
1. `winget install --id shinchiro.mpv --version 0.42.0 --exact`
2. Copy this `tv` folder to a place where it can stay, e.g. `C:\tv`. The shortcuts point to it.
3. In PowerShell, in that folder: `powershell -ExecutionPolicy Bypass -File setup.ps1 -Name "Oma"`

Setup saves the name for the greeting, fetches the logos, starts the TV with Windows, and puts
`Ctrl+Alt+T` on a desktop shortcut. Pressing it while the TV runs restarts the TV, so it also fixes a stuck one.
To undo: delete `Fernsehen` from the desktop and from `shell:startup`.

## Remote (Flirc, "Full Keyboard" controller)
| Remote button | Key to click in Flirc | What happens |
|---|---|---|
| right | Right arrow | next channel, in the list: down |
| left | Left arrow | previous channel, in the list: up |
| + / - | media volume up / down | Windows volume |
| center | Enter | open the list, choose a channel |
| Menu | Backspace | close the list |
| Play/Pause | F9 | back to the last channel |
| long press (optional) | Ctrl+Alt+T | start or restart the TV |

Never map Esc: it exits the TV and is meant for the real keyboard.
Save the Flirc configuration as `flirc/apple-remote.fcfg`.

## Change things
| What | Where |
|---|---|
| Channels and their order | `channels.m3u`, then run `check-channels.ps1` and `setup.ps1` (new logos) |
| What a button does | `input.conf` |
| Zap with + / - instead | only in Flirc: map + / - to the arrow keys and left / right to the volume keys |
| The name | `setup.ps1 -Name "..."` |
| Colours, sizes, timings | top of `scripts/tv.lua` |

If a channel has no signal, the TV says so and keeps trying. If that lasts for days, the broadcaster
probably moved the stream: look up the new address in
[iptv-org](https://github.com/iptv-org/iptv/blob/master/streams/de.m3u) and use only the broadcaster's own servers.

## Test
`test/run.ps1` presses every button without a window or network. `check-channels.ps1` tries every real channel.
