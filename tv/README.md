# Zapping TV

A fullscreen TV for someone who does not want to use a computer: one button starts it, two buttons
change the channel, two change the volume, and an overview shows what is on now and next. It is [mpv](https://mpv.io) with a small script, nothing to build.

## Set up the media PC (Windows)
1. `winget install --id shinchiro.mpv --version 0.42.0 --exact`
2. Copy this `tv` folder to a place where it can stay, e.g. `C:\tv`. The shortcuts point to it.
3. In PowerShell, in that folder: `powershell -ExecutionPolicy Bypass -File setup.ps1 -Name "Oma"`

Setup saves the name for the greeting, fetches the logos, starts the TV with Windows, and puts
`Ctrl+Alt+T` on a desktop shortcut. Pressing it while the TV runs restarts the TV, so it also fixes a stuck one.
To undo: delete `Fernsehen` from the desktop and from `shell:startup`.

## Buttons
Flirc turns the Apple Remote into a keyboard, so these keys on a normal keyboard do exactly the same.

| Remote button | Key | While watching | In the overview | In the settings |
|---|---|---|---|---|
| right | Right arrow | next channel | later programme | more |
| left | Left arrow | previous channel | earlier programme | less |
| up (+) | Up arrow | louder | up | up |
| down (-) | Down arrow | quieter | down | down |
| center | Enter | open the overview | watch this channel | done |
| Menu | Backspace | open the overview | close it | done |
| Play/Pause | F9 | back to the last channel | back to the last channel | back to the last channel |
| long press (optional) | Ctrl+Alt+T | start or restart the TV | | |

In Flirc choose the "Full Keyboard" controller and click the key for each button.
The volume is the TV program's own. Pressing louder three times at its maximum raises the Windows volume too, shown
as "Über Maximum". Quieter takes that back first. Keeping the button pressed never goes beyond the maximum.
Never map Esc: it exits the TV and is meant for the real keyboard.
Save the Flirc configuration as `flirc/apple-remote.fcfg`.

## Settings on the TV
The last line of the overview (press up on channel 1) opens them: size, text size, distance to the edge, how long the
info stays after zapping, and a reset. The bottom of the screen shows the effect right away. Saved in `settings.json`.

## Change the channels
Open `channels.m3u` in Notepad. Every channel is two lines: `#EXTINF` with its name, then its address.
The order in the file is the order on TV.

- **Move:** cut both lines and paste them somewhere else.
- **Remove:** delete both lines.
- **Rename:** change the text after the last comma.
- **Add:** add two lines. `tvg-logo` is the address of a logo, `tvg-id` names the logo file and finds the programme.

Then run `check-channels.ps1`, run `setup.ps1` if there are new logos, and restart the TV.

## Change other things
| What | Where |
|---|---|
| What a button does | `input.conf` |
| Zap with up / down instead | `input.conf`: swap `next`/`prev` with `louder`/`quieter` |
| The name | `setup.ps1 -Name "..."` |
| Size, text size | on the TV, see above |
| Colours, timings | top of `scripts/tv.lua` |

## Programme
Title, times and description come from the public programme pages of ARD and ZDF, fetched every 30 minutes.
No account or key. They are not documented for other programs, so they can change without notice. The TV then
still works, only without programme text. The PC must run on German time.

If a channel has no signal, the TV says so and keeps trying. If that lasts for days, the broadcaster
probably moved the stream: look up the new address in
[iptv-org](https://github.com/iptv-org/iptv/blob/master/streams/de.m3u) and use only the broadcaster's own servers.

## Fast zapping
The TV picks the best quality of every channel in advance and opens only that one, which takes about 0.6 seconds
instead of 2.5. These small files are in `%TEMP%`. If one is outdated, the TV uses the normal address by itself.

## Test
`test/run.ps1` presses every button in a window outside the screen, without sound or network. `check-channels.ps1` tries every real channel.
